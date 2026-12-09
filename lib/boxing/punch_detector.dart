import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../utils/pose_math_utils.dart';
import 'boxing_config.dart';
import 'boxing_pose_utils.dart';
import 'boxing_rules.dart';
import 'punch_evaluation.dart';

/// Fases de la máquina de estados.
enum PunchPhase {
  /// Tomando referencias en guardia. Aún no se cuentan golpes.
  calibrating,

  /// Posición inicial: listo para detectar.
  guard,

  /// La muñeca empezó a salir de la guardia.
  start,

  /// El golpe avanza hacia su mayor recorrido.
  development,

  /// Se acaba de pasar el punto de mayor recorrido.
  peak,

  /// La muñeca vuelve hacia la guardia.
  returning,

  /// Golpe ya contado (o cancelado) esperando volver a la guardia.
  recovering,
}

extension PunchPhaseInfo on PunchPhase {
  String get label {
    switch (this) {
      case PunchPhase.calibrating:
        return 'Calibrando guardia';
      case PunchPhase.guard:
        return 'En guardia';
      case PunchPhase.start:
        return 'Inicio del golpe';
      case PunchPhase.development:
        return 'Desarrollo';
      case PunchPhase.peak:
        return 'Máxima extensión';
      case PunchPhase.returning:
        return 'Retorno';
      case PunchPhase.recovering:
        return 'Vuelve a la guardia';
    }
  }
}

/// Detecta golpes a partir de poses sucesivas y los evalúa con [BoxingRules].
///
/// No conoce la cámara: recibe la pose y el tiempo en milisegundos, igual que
/// [RepCounter] en powerlifting. Así se prueba con secuencias sintéticas.
///
/// La señal principal es el desplazamiento de cada muñeca respecto a su
/// posición de guardia calibrada, relativo al centro de hombros y normalizado
/// por el torso. Usa histéresis (abre en [BoxingThresholds.startDisplacement],
/// cierra en [BoxingThresholds.returnDisplacement]), varios frames seguidos
/// para abrir, un periodo refractario y un solo golpe abierto a la vez para no
/// contar dos veces el mismo gesto.
class PunchDetector {
  final PunchType punchType;
  final Stance stance;
  final BoxingThresholds thresholds;
  final bool mirroredInput;

  PunchDetector({
    required this.punchType,
    required this.stance,
    this.thresholds = BoxingThresholds.defaults,
    this.mirroredInput = false,
  });

  PunchPhase _phase = PunchPhase.calibrating;
  PunchPhase get phase => _phase;

  final List<PunchEvaluation> _punches = [];
  List<PunchEvaluation> get punches => List.unmodifiable(_punches);
  PunchEvaluation? get lastPunch => _punches.isEmpty ? null : _punches.last;

  GuardCalibration? _guard;
  GuardCalibration? get calibration => _guard;
  bool get isCalibrated => _guard != null;

  CaptureQuality _quality = CaptureQuality.noBody;
  CaptureQuality get quality => _quality;

  BoxingBodySnapshot? _lastBody;
  BoxingBodySnapshot? get lastBody => _lastBody;

  /// Brazo del golpe abierto, si lo hay.
  BoxingArm? get activeArm => _activeArm;

  /// Landmarks suavizados del último frame (solo los visibles).
  Map<PoseLandmarkType, PoseLandmark> get smoothedLandmarks => Map.unmodifiable(_smoothed);

  // Suavizado
  final Map<PoseLandmarkType, PoseLandmark> _smoothed = {};
  int? _lastFrameMs;

  // Calibración
  int? _calibSinceMs;
  Offset? _calibAnchorLead;
  Offset? _calibAnchorRear;
  final List<BoxingBodySnapshot> _calibSamples = [];
  double _calibProgress = 0;
  double get calibrationProgress => _guard != null ? 1 : _calibProgress;

  // Golpe en curso
  BoxingArm? _pendingArm;
  final List<PunchSample> _pending = [];
  BoxingArm? _activeArm;
  final List<PunchSample> _samples = [];
  int _peakIndex = 0;
  double _peak = 0;
  int? _startMs;
  int? _peakMs;
  int? _missingSinceMs;
  int _refractoryUntilMs = 0;
  BoxingArm? _recoveringArm;
  int? _recoveringSinceMs;

  /// Reinicia todo, incluida la calibración.
  void reset() {
    _phase = PunchPhase.calibrating;
    _punches.clear();
    _guard = null;
    _quality = CaptureQuality.noBody;
    _lastBody = null;
    _smoothed.clear();
    _lastFrameMs = null;
    _resetCalibration();
    _clearActive();
    _refractoryUntilMs = 0;
    _recoveringArm = null;
    _recoveringSinceMs = null;
  }

  /// Vuelve a calibrar sin borrar los golpes ya contados.
  void recalibrate() {
    _guard = null;
    _phase = PunchPhase.calibrating;
    _resetCalibration();
    _clearActive();
  }

  /// Frame sin cuerpo detectado.
  PunchEvaluation? markMissing(int timeMs) {
    _quality = CaptureQuality.noBody;
    _lastBody = null;
    _handleMissing(timeMs);
    _lastFrameMs = timeMs;
    return null;
  }

  /// Procesa una pose. Devuelve la evaluación si en este frame se cerró un golpe.
  PunchEvaluation? update(Pose pose, int timeMs) {
    _quality = CaptureQuality.assess(pose.landmarks, thresholds);
    _smooth(pose, timeMs);
    final body = BoxingBodySnapshot.fromLandmarks(
      _smoothed,
      stance: stance,
      thresholds: thresholds,
      fallbackTorso: _guard?.torsoLength,
      mirroredInput: mirroredInput,
    );
    _lastBody = body;

    switch (_phase) {
      case PunchPhase.calibrating:
        _calibrate(body, timeMs);
        return null;
      case PunchPhase.guard:
        _inGuard(body, timeMs);
        return null;
      case PunchPhase.start:
      case PunchPhase.development:
      case PunchPhase.peak:
      case PunchPhase.returning:
        return _inPunch(body, timeMs);
      case PunchPhase.recovering:
        _inRecovery(body, timeMs);
        return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Suavizado temporal (EMA reutilizando PoseMathUtils.suavizarValor)
  // ---------------------------------------------------------------------------

  void _smooth(Pose pose, int timeMs) {
    final last = _lastFrameMs;
    if (last != null && timeMs - last > thresholds.lostTrackingMs) {
      _smoothed.clear();
    }
    _lastFrameMs = timeMs;
    final f = thresholds.smoothingFactor;
    pose.landmarks.forEach((type, lm) {
      if (lm.likelihood < thresholds.minLandmarkConfidence) {
        _smoothed.remove(type);
        return;
      }
      final prev = _smoothed[type];
      if (prev == null) {
        _smoothed[type] = lm;
      } else {
        _smoothed[type] = PoseLandmark(
          type: type,
          x: PoseMathUtils.suavizarValor(lm.x, prev.x, f),
          y: PoseMathUtils.suavizarValor(lm.y, prev.y, f),
          z: lm.z,
          likelihood: lm.likelihood,
        );
      }
    });
    _smoothed.removeWhere((type, _) => !pose.landmarks.containsKey(type));
  }

  // ---------------------------------------------------------------------------
  // Calibración
  // ---------------------------------------------------------------------------

  void _resetCalibration() {
    _calibSinceMs = null;
    _calibAnchorLead = null;
    _calibAnchorRear = null;
    _calibSamples.clear();
    _calibProgress = 0;
  }

  void _calibrate(BoxingBodySnapshot body, int timeMs) {
    final lead = body.leadWrist;
    final rear = body.rearWrist;
    final hasTorso = body.shoulderLineAngle != null && body.midHip != null;
    if (lead == null || rear == null || !hasTorso || body.torsoLength == null) {
      _resetCalibration();
      return;
    }

    final anchorLead = _calibAnchorLead;
    final anchorRear = _calibAnchorRear;
    final moved = anchorLead == null ||
        anchorRear == null ||
        (lead - anchorLead).distance > thresholds.calibrationJitter ||
        (rear - anchorRear).distance > thresholds.calibrationJitter;
    if (moved) {
      _resetCalibration();
      _calibSinceMs = timeMs;
      _calibAnchorLead = lead;
      _calibAnchorRear = rear;
    }
    _calibSamples.add(body);

    final elapsed = timeMs - _calibSinceMs!;
    _calibProgress = (elapsed / thresholds.calibrationMs).clamp(0.0, 1.0);
    if (elapsed < thresholds.calibrationMs) return;

    _guard = _buildCalibration(_calibSamples);
    _phase = PunchPhase.guard;
    _calibProgress = 1;
  }

  static GuardCalibration _buildCalibration(List<BoxingBodySnapshot> s) {
    double? avg(Iterable<double?> values) {
      final v = values.whereType<double>().toList();
      if (v.isEmpty) return null;
      return v.reduce((a, b) => a + b) / v.length;
    }

    Offset? avgOffset(Iterable<Offset?> values) {
      final v = values.whereType<Offset>().toList();
      if (v.isEmpty) return null;
      final sum = v.reduce((a, b) => a + b);
      return sum / v.length.toDouble();
    }

    return GuardCalibration(
      leadWrist: avgOffset(s.map((e) => e.leadWrist))!,
      rearWrist: avgOffset(s.map((e) => e.rearWrist))!,
      midHip: avgOffset(s.map((e) => e.midHip)),
      torsoLength: avg(s.map((e) => e.torsoLength))!,
      leadElbowAngle: avg(s.map((e) => e.leadElbowAngle)),
      rearElbowAngle: avg(s.map((e) => e.rearElbowAngle)),
      // La línea de hombros no cruza ±180° en guardia a 45°: el promedio es seguro.
      shoulderLineAngle: avg(s.map((e) => e.shoulderLineAngle)),
      shoulderWidth: avg(s.map((e) => e.shoulderWidth)),
      hipLineAngle: avg(s.map((e) => e.hipLineAngle)),
      hipWidth: avg(s.map((e) => e.hipWidth)),
      torsoLean: avg(s.map((e) => e.torsoLean)),
    );
  }

  // ---------------------------------------------------------------------------
  // Guardia
  // ---------------------------------------------------------------------------

  double? _displacement(BoxingBodySnapshot body, BoxingArm arm) {
    final g = _guard;
    final w = body.wristOf(arm);
    if (g == null || w == null) return null;
    return (w - g.wristOf(arm)).distance;
  }

  void _inGuard(BoxingBodySnapshot body, int timeMs) {
    final dLead = _displacement(body, BoxingArm.lead);
    final dRear = _displacement(body, BoxingArm.rear);

    BoxingArm? candidate;
    double best = thresholds.startDisplacement;
    if (dLead != null && dLead > best) {
      candidate = BoxingArm.lead;
      best = dLead;
    }
    if (dRear != null && dRear > best) {
      candidate = BoxingArm.rear;
      best = dRear;
    }

    if (candidate == null || timeMs < _refractoryUntilMs) {
      _pendingArm = null;
      _pending.clear();
      _adaptGuard(body, dLead, dRear);
      return;
    }

    if (candidate != _pendingArm) {
      _pendingArm = candidate;
      _pending.clear();
    }
    _pending.add(PunchSample(timeMs, body, best));
    if (_pending.length < thresholds.startFrames) return;

    _activeArm = candidate;
    _samples
      ..clear()
      ..addAll(_pending);
    _startMs = _pending.first.timeMs;
    _peak = 0;
    _peakIndex = 0;
    for (var i = 0; i < _samples.length; i++) {
      if (_samples[i].displacement >= _peak) {
        _peak = _samples[i].displacement;
        _peakIndex = i;
      }
    }
    _pending.clear();
    _pendingArm = null;
    _missingSinceMs = null;
    _phase = best >= thresholds.developmentDisplacement ? PunchPhase.development : PunchPhase.start;
  }

  /// Deriva lenta de la referencia mientras ambas manos están quietas en guardia.
  void _adaptGuard(BoxingBodySnapshot body, double? dLead, double? dRear) {
    final g = _guard;
    if (g == null) return;
    final a = thresholds.guardAdaptFactor;
    final lead = body.leadWrist;
    final rear = body.rearWrist;
    if (lead == null || rear == null || dLead == null || dRear == null) return;
    if (dLead > thresholds.returnDisplacement || dRear > thresholds.returnDisplacement) return;
    g.leadWrist = Offset.lerp(g.leadWrist, lead, a)!;
    g.rearWrist = Offset.lerp(g.rearWrist, rear, a)!;
    final hip = body.midHip;
    if (hip != null && g.midHip != null) g.midHip = Offset.lerp(g.midHip, hip, a);
  }

  // ---------------------------------------------------------------------------
  // Golpe en curso
  // ---------------------------------------------------------------------------

  PunchEvaluation? _inPunch(BoxingBodySnapshot body, int timeMs) {
    final arm = _activeArm!;
    final d = _displacement(body, arm);
    if (d == null) {
      _handleMissing(timeMs);
      return null;
    }
    _missingSinceMs = null;
    _samples.add(PunchSample(timeMs, body, d));

    final outwardPhase = _phase == PunchPhase.start || _phase == PunchPhase.development;
    if (outwardPhase) {
      if (d >= _peak) {
        _peak = d;
        _peakIndex = _samples.length - 1;
        _peakMs = timeMs;
      }
      if (_phase == PunchPhase.start && d >= thresholds.developmentDisplacement) {
        _phase = PunchPhase.development;
      }
      final reachedPeak = _peak >= thresholds.minPeakDisplacement &&
          d < _peak * (1 - thresholds.peakDropRatio);
      if (reachedPeak) {
        _peakMs ??= _samples[_peakIndex].timeMs;
        _phase = PunchPhase.peak;
        if (d <= thresholds.returnDisplacement) return _complete(timeMs, returned: true);
        return null;
      }
      if (d <= thresholds.returnDisplacement) {
        // Gesto que no llegó a recorrido de golpe: se descarta.
        _clearActive();
        _phase = PunchPhase.guard;
        return null;
      }
      if (timeMs - _startMs! > thresholds.maxOutwardMs) {
        // Llegó a recorrido de golpe pero se quedó fuera: cuenta sin retorno.
        if (_peak >= thresholds.minPeakDisplacement) {
          _peakMs ??= _samples[_peakIndex].timeMs;
          return _complete(timeMs, returned: false);
        }
        _abortToRecovery(arm, timeMs);
      }
      return null;
    }

    // Pico o retorno.
    _phase = PunchPhase.returning;
    if (d <= thresholds.returnDisplacement) return _complete(timeMs, returned: true);
    if (timeMs - _peakMs! > thresholds.returnTimeoutMs) {
      return _complete(timeMs, returned: false);
    }
    return null;
  }

  PunchEvaluation _complete(int timeMs, {required bool returned}) {
    final arm = _activeArm!;
    final evaluation = BoxingRules.evaluate(
      number: _punches.length + 1,
      expected: punchType,
      armUsed: arm,
      guard: _guard!,
      samples: List.of(_samples),
      peakIndex: _peakIndex,
      returnedToGuard: returned,
      startMs: _startMs!,
      durationMs: timeMs - _startMs!,
      thresholds: thresholds,
    );
    _punches.add(evaluation);
    _clearActive();
    if (returned) {
      _phase = PunchPhase.guard;
      _refractoryUntilMs = timeMs + thresholds.refractoryMs;
    } else {
      _recoveringArm = arm;
      _recoveringSinceMs = timeMs;
      _phase = PunchPhase.recovering;
    }
    return evaluation;
  }

  void _abortToRecovery(BoxingArm arm, int timeMs) {
    _clearActive();
    _recoveringArm = arm;
    _recoveringSinceMs = timeMs;
    _phase = PunchPhase.recovering;
  }

  void _handleMissing(int timeMs) {
    switch (_phase) {
      case PunchPhase.calibrating:
        _resetCalibration();
      case PunchPhase.guard:
        _pending.clear();
        _pendingArm = null;
      case PunchPhase.start:
      case PunchPhase.development:
      case PunchPhase.peak:
      case PunchPhase.returning:
        _missingSinceMs ??= timeMs;
        if (timeMs - _missingSinceMs! >= thresholds.lostTrackingMs) {
          // Golpe abierto sin datos suficientes: se cancela, no se cuenta.
          _abortToRecovery(_activeArm!, timeMs);
        }
      case PunchPhase.recovering:
        break;
    }
  }

  void _inRecovery(BoxingBodySnapshot body, int timeMs) {
    final arm = _recoveringArm ?? punchType.arm;
    final d = _displacement(body, arm);
    if (d != null && d <= thresholds.returnDisplacement) {
      _recoveringArm = null;
      _recoveringSinceMs = null;
      _phase = PunchPhase.guard;
      _refractoryUntilMs = timeMs + thresholds.refractoryMs;
      return;
    }
    final since = _recoveringSinceMs ?? timeMs;
    _recoveringSinceMs = since;
    if (timeMs - since >= thresholds.recoverTimeoutMs) {
      // No volvió a la guardia calibrada: se recalibra con la postura actual.
      recalibrate();
      _recoveringArm = null;
      _recoveringSinceMs = null;
    }
  }

  void _clearActive() {
    _activeArm = null;
    _samples.clear();
    _pending.clear();
    _pendingArm = null;
    _peak = 0;
    _peakIndex = 0;
    _startMs = null;
    _peakMs = null;
    _missingSinceMs = null;
  }

  /// Desplazamiento actual de cada muñeca (para depuración en pantalla).
  double get currentLeadDisplacement =>
      _lastBody == null ? 0 : (_displacement(_lastBody!, BoxingArm.lead) ?? 0);
  double get currentRearDisplacement =>
      _lastBody == null ? 0 : (_displacement(_lastBody!, BoxingArm.rear) ?? 0);

  /// Extensión máxima normalizada observada en la sesión (informativo).
  double get maxPeakDisplacement =>
      _punches.fold(0.0, (m, p) => math.max(m, p.peakDisplacement));
}
