import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../utils/pose_math_utils.dart';
import 'boxing_config.dart';

/// Utilidades geométricas propias del boxeo que no existen en [PoseMathUtils].
///
/// Los ángulos articulares y la inclinación del torso se calculan con
/// [PoseMathUtils]; aquí solo está lo nuevo: lateralidad según guardia,
/// normalización por torso, rotación aparente y forma de la trayectoria.
class BoxingPoseUtils {
  const BoxingPoseUtils._();

  /// Lado anatómico del brazo [arm] para la guardia [stance].
  ///
  /// ML Kit etiqueta las articulaciones por lado anatómico (left = izquierda
  /// del deportista). El espejo de la vista previa frontal es solo visual: los
  /// bytes que recibe ML Kit no van espejados, así que por defecto no se
  /// invierte nada. Si alguna vez se procesara una imagen ya espejada, pasar
  /// [mirroredInput] en verdadero.
  static PoseSide anatomicalSide(
    BoxingArm arm,
    Stance stance, {
    bool mirroredInput = false,
  }) {
    final leadIsLeft = stance == Stance.orthodox;
    var isLeft = arm == BoxingArm.lead ? leadIsLeft : !leadIsLeft;
    if (mirroredInput) isLeft = !isLeft;
    return isLeft ? PoseSide.left : PoseSide.right;
  }

  static PoseLandmarkType shoulderOf(PoseSide side) =>
      side == PoseSide.left ? PoseLandmarkType.leftShoulder : PoseLandmarkType.rightShoulder;
  static PoseLandmarkType elbowOf(PoseSide side) =>
      side == PoseSide.left ? PoseLandmarkType.leftElbow : PoseLandmarkType.rightElbow;
  static PoseLandmarkType wristOf(PoseSide side) =>
      side == PoseSide.left ? PoseLandmarkType.leftWrist : PoseLandmarkType.rightWrist;

  static bool isVisible(PoseLandmark? point, double minConfidence) =>
      point != null && point.likelihood >= minConfidence;

  static double distance(PoseLandmark a, PoseLandmark b) {
    final dx = a.x - b.x;
    final dy = a.y - b.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  static PoseLandmark midpoint(PoseLandmark a, PoseLandmark b) {
    return PoseLandmark(
      type: a.type,
      x: (a.x + b.x) / 2,
      y: (a.y + b.y) / 2,
      z: (a.z + b.z) / 2,
      likelihood: math.min(a.likelihood, b.likelihood),
    );
  }

  /// Orientación de la línea entre dos puntos, en grados (-180, 180].
  static double lineAngleDeg(PoseLandmark a, PoseLandmark b) {
    return math.atan2(b.y - a.y, b.x - a.x) * 180 / math.pi;
  }

  /// Diferencia absoluta entre dos orientaciones de línea, en [0, 90].
  ///
  /// Una línea no tiene sentido: 10° y 190° son la misma línea.
  static double lineAngleDelta(double a, double b) {
    var d = (a - b).abs() % 180;
    if (d > 90) d = 180 - d;
    return d;
  }

  /// Desviación máxima de una trayectoria respecto a la recta que une su
  /// primer y último punto, como fracción de esa recta.
  ///
  /// Devuelve nulo si no hay puntos suficientes o el recorrido es menor que
  /// [minLength] (en las mismas unidades que los puntos).
  static double? deviationRatio(List<Offset> path, {required double minLength}) {
    if (path.length < 3) return null;
    final a = path.first;
    final b = path.last;
    final chord = (b - a).distance;
    if (chord < minLength || chord == 0) return null;
    var maxDev = 0.0;
    for (final p in path) {
      // Distancia punto-recta: |cross(b - a, p - a)| / |b - a|
      final cross = (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);
      final dev = cross.abs() / chord;
      if (dev > maxDev) maxDev = dev;
    }
    return maxDev / chord;
  }
}

/// Medidas derivadas de un frame, ya en términos de guardia (brazo adelantado
/// y atrasado). Cualquier valor puede ser nulo si sus articulaciones no
/// alcanzan la confianza mínima: eso es lo que luego se marca "No evaluable".
class BoxingBodySnapshot {
  /// Longitud del torso en píxeles de la imagen. Es la escala de normalización.
  final double? torsoLength;

  /// Centro de caderas en píxeles (para medir desplazamientos del cuerpo).
  final Offset? midHip;

  /// Muñecas relativas al centro de hombros, en torsos.
  final Offset? leadWrist;
  final Offset? rearWrist;

  /// Ángulo del codo (hombro–codo–muñeca) de cada brazo.
  final double? leadElbowAngle;
  final double? rearElbowAngle;

  /// Orientación de la línea de hombros y ancho aparente en torsos.
  final double? shoulderLineAngle;
  final double? shoulderWidth;

  /// Orientación de la línea de caderas y ancho aparente en torsos.
  final double? hipLineAngle;
  final double? hipWidth;

  /// Inclinación del torso respecto a la vertical (grados).
  final double? torsoLean;

  const BoxingBodySnapshot({
    this.torsoLength,
    this.midHip,
    this.leadWrist,
    this.rearWrist,
    this.leadElbowAngle,
    this.rearElbowAngle,
    this.shoulderLineAngle,
    this.shoulderWidth,
    this.hipLineAngle,
    this.hipWidth,
    this.torsoLean,
  });

  Offset? wristOf(BoxingArm arm) => arm == BoxingArm.lead ? leadWrist : rearWrist;
  double? elbowAngleOf(BoxingArm arm) => arm == BoxingArm.lead ? leadElbowAngle : rearElbowAngle;

  /// [fallbackTorso] se usa si en este frame no se ven hombros y caderas
  /// (por ejemplo, la longitud calibrada).
  factory BoxingBodySnapshot.fromLandmarks(
    Map<PoseLandmarkType, PoseLandmark> lm, {
    required Stance stance,
    required BoxingThresholds thresholds,
    double? fallbackTorso,
    bool mirroredInput = false,
  }) {
    final minConf = thresholds.minLandmarkConfidence;
    PoseLandmark? get(PoseLandmarkType t) {
      final p = lm[t];
      return BoxingPoseUtils.isVisible(p, minConf) ? p : null;
    }

    final lSh = get(PoseLandmarkType.leftShoulder);
    final rSh = get(PoseLandmarkType.rightShoulder);
    final lHip = get(PoseLandmarkType.leftHip);
    final rHip = get(PoseLandmarkType.rightHip);

    PoseLandmark? midSh;
    PoseLandmark? midHip;
    if (lSh != null && rSh != null) midSh = BoxingPoseUtils.midpoint(lSh, rSh);
    if (lHip != null && rHip != null) midHip = BoxingPoseUtils.midpoint(lHip, rHip);

    double? torso;
    if (midSh != null && midHip != null) {
      final t = BoxingPoseUtils.distance(midSh, midHip);
      if (t > 1) torso = t;
    }
    torso ??= fallbackTorso;

    Offset? wristRel(BoxingArm arm) {
      if (midSh == null || torso == null) return null;
      final side = BoxingPoseUtils.anatomicalSide(arm, stance, mirroredInput: mirroredInput);
      final w = get(BoxingPoseUtils.wristOf(side));
      if (w == null) return null;
      return Offset((w.x - midSh.x) / torso, (w.y - midSh.y) / torso);
    }

    double? elbow(BoxingArm arm) {
      final side = BoxingPoseUtils.anatomicalSide(arm, stance, mirroredInput: mirroredInput);
      final s = get(BoxingPoseUtils.shoulderOf(side));
      final e = get(BoxingPoseUtils.elbowOf(side));
      final w = get(BoxingPoseUtils.wristOf(side));
      if (s == null || e == null || w == null) return null;
      return PoseMathUtils.calcularAngulo(s, e, w);
    }

    return BoxingBodySnapshot(
      torsoLength: torso,
      midHip: midHip == null ? null : Offset(midHip.x, midHip.y),
      leadWrist: wristRel(BoxingArm.lead),
      rearWrist: wristRel(BoxingArm.rear),
      leadElbowAngle: elbow(BoxingArm.lead),
      rearElbowAngle: elbow(BoxingArm.rear),
      shoulderLineAngle:
          (lSh != null && rSh != null) ? BoxingPoseUtils.lineAngleDeg(lSh, rSh) : null,
      shoulderWidth: (lSh != null && rSh != null && torso != null)
          ? BoxingPoseUtils.distance(lSh, rSh) / torso
          : null,
      hipLineAngle:
          (lHip != null && rHip != null) ? BoxingPoseUtils.lineAngleDeg(lHip, rHip) : null,
      hipWidth: (lHip != null && rHip != null && torso != null)
          ? BoxingPoseUtils.distance(lHip, rHip) / torso
          : null,
      torsoLean: (midSh != null && midHip != null)
          ? PoseMathUtils.inclinacionTorso(midSh, midHip)
          : null,
    );
  }
}

/// Calidad de la captura en un frame: es independiente de la técnica.
enum CaptureLevel { none, poor, fair, good }

class CaptureQuality {
  final CaptureLevel level;

  /// Confianza media (0–1) de las articulaciones clave.
  final double confidence;

  /// Hombros, codos, muñecas y caderas visibles.
  final bool upperBodyVisible;

  /// Además rodillas y tobillos visibles (cuerpo completo).
  final bool fullBodyVisible;

  /// Aviso breve para el usuario, o nulo si la captura es buena.
  final String? warning;

  const CaptureQuality({
    required this.level,
    required this.confidence,
    required this.upperBodyVisible,
    required this.fullBodyVisible,
    this.warning,
  });

  static const CaptureQuality noBody = CaptureQuality(
    level: CaptureLevel.none,
    confidence: 0,
    upperBodyVisible: false,
    fullBodyVisible: false,
    warning: 'No se detecta el cuerpo. Colócate frente a la cámara.',
  );

  static const _upper = <PoseLandmarkType>[
    PoseLandmarkType.leftShoulder,
    PoseLandmarkType.rightShoulder,
    PoseLandmarkType.leftElbow,
    PoseLandmarkType.rightElbow,
    PoseLandmarkType.leftWrist,
    PoseLandmarkType.rightWrist,
    PoseLandmarkType.leftHip,
    PoseLandmarkType.rightHip,
  ];

  static const _lower = <PoseLandmarkType>[
    PoseLandmarkType.leftKnee,
    PoseLandmarkType.rightKnee,
    PoseLandmarkType.leftAnkle,
    PoseLandmarkType.rightAnkle,
  ];

  static CaptureQuality assess(
    Map<PoseLandmarkType, PoseLandmark>? lm,
    BoxingThresholds thresholds,
  ) {
    if (lm == null || lm.isEmpty) return noBody;
    final minConf = thresholds.minLandmarkConfidence;

    double sum = 0;
    for (final t in [..._upper, ..._lower]) {
      sum += lm[t]?.likelihood ?? 0;
    }
    final confidence = sum / (_upper.length + _lower.length);
    final upper = _upper.every((t) => BoxingPoseUtils.isVisible(lm[t], minConf));
    final lower = _lower.every((t) => BoxingPoseUtils.isVisible(lm[t], minConf));

    if (!upper) {
      return CaptureQuality(
        level: CaptureLevel.poor,
        confidence: confidence,
        upperBodyVisible: false,
        fullBodyVisible: false,
        warning: 'Brazos o cadera no visibles. Ajusta tu posición respecto a la cámara.',
      );
    }
    if (!lower) {
      return CaptureQuality(
        level: CaptureLevel.fair,
        confidence: confidence,
        upperBodyVisible: true,
        fullBodyVisible: false,
        warning: 'Aléjate un poco: no se ve el cuerpo completo.',
      );
    }
    if (confidence < thresholds.goodQualityConfidence) {
      return CaptureQuality(
        level: CaptureLevel.fair,
        confidence: confidence,
        upperBodyVisible: true,
        fullBodyVisible: true,
        warning: 'Detección inestable. Mejora la iluminación.',
      );
    }
    return CaptureQuality(
      level: CaptureLevel.good,
      confidence: confidence,
      upperBodyVisible: true,
      fullBodyVisible: true,
    );
  }
}
