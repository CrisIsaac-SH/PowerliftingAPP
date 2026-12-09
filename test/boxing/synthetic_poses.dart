import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// Generador de poses sintéticas para probar el módulo de boxeo sin video.
///
/// Persona de frente a la cámara (su izquierda queda a la derecha de la
/// imagen). Coordenadas en píxeles; torso de 120 px.
class SyntheticBoxer {
  /// Guardia ortodoxa por defecto: brazo izquierdo adelantado.
  static const leftShoulder = Offset(230, 200);
  static const rightShoulder = Offset(170, 200);
  static const leftHip = Offset(220, 320);
  static const rightHip = Offset(180, 320);

  static const leftElbowGuard = Offset(255, 245);
  static const leftWristGuard = Offset(245, 185);
  static const rightElbowGuard = Offset(150, 245);
  static const rightWristGuard = Offset(160, 180);

  static PoseLandmark _lm(PoseLandmarkType t, Offset p, double likelihood) =>
      PoseLandmark(type: t, x: p.dx, y: p.dy, z: 0, likelihood: likelihood);

  static Offset _rotate(Offset p, Offset c, double deg) {
    final r = deg * math.pi / 180;
    final d = p - c;
    return c + Offset(d.dx * math.cos(r) - d.dy * math.sin(r), d.dx * math.sin(r) + d.dy * math.cos(r));
  }

  /// Construye una pose. Las posiciones no indicadas quedan en guardia.
  ///
  /// [shoulderRotationDeg] gira la línea de hombros alrededor de su centro.
  /// [lowConfidence] baja la confianza de esas articulaciones a 0.2.
  /// [missing] las elimina.
  static Pose pose({
    Offset? leftElbow,
    Offset? leftWrist,
    Offset? rightElbow,
    Offset? rightWrist,
    double shoulderRotationDeg = 0,
    double scale = 1,
    Offset shift = Offset.zero,
    Set<PoseLandmarkType> lowConfidence = const {},
    Set<PoseLandmarkType> missing = const {},
  }) {
    const midSh = Offset(200, 200);
    final points = <PoseLandmarkType, Offset>{
      PoseLandmarkType.nose: const Offset(200, 150),
      PoseLandmarkType.leftShoulder: _rotate(leftShoulder, midSh, shoulderRotationDeg),
      PoseLandmarkType.rightShoulder: _rotate(rightShoulder, midSh, shoulderRotationDeg),
      PoseLandmarkType.leftElbow: leftElbow ?? leftElbowGuard,
      PoseLandmarkType.leftWrist: leftWrist ?? leftWristGuard,
      PoseLandmarkType.rightElbow: rightElbow ?? rightElbowGuard,
      PoseLandmarkType.rightWrist: rightWrist ?? rightWristGuard,
      PoseLandmarkType.leftHip: leftHip,
      PoseLandmarkType.rightHip: rightHip,
      PoseLandmarkType.leftKnee: const Offset(225, 400),
      PoseLandmarkType.rightKnee: const Offset(175, 400),
      PoseLandmarkType.leftAnkle: const Offset(230, 480),
      PoseLandmarkType.rightAnkle: const Offset(170, 480),
    };
    final landmarks = <PoseLandmarkType, PoseLandmark>{};
    points.forEach((t, p) {
      if (missing.contains(t)) return;
      final scaled = Offset(p.dx * scale, p.dy * scale) + shift;
      landmarks[t] = _lm(t, scaled, lowConfidence.contains(t) ? 0.2 : 0.95);
    });
    return Pose(landmarks: landmarks);
  }

  static Offset lerp(Offset a, Offset b, double t) => Offset.lerp(a, b, t)!;

  /// Curva de Bézier cuadrática (para trayectorias de gancho).
  static Offset bezier(Offset a, Offset c, Offset b, double t) {
    final u = 1 - t;
    return a * (u * u) + c * (2 * u * t) + b * (t * t);
  }
}

/// Alimenta un detector con frames a ~30 fps y lleva el reloj.
class FrameClock {
  int timeMs;
  final int stepMs;
  FrameClock({this.timeMs = 0, this.stepMs = 33});

  int tick() {
    timeMs += stepMs;
    return timeMs;
  }
}
