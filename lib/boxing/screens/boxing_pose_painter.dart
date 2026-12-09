import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../../utils/pose_math_utils.dart';

/// Esqueleto para el módulo de boxeo. Recibe los puntos ya convertidos a
/// coordenadas de pantalla (con la misma conversión que la cámara de
/// powerlifting), y resalta el brazo que debe golpear.
class BoxingPosePainter extends CustomPainter {
  final Map<PoseLandmarkType, Offset> points;
  final PoseSide punchingSide;
  final Color highlight;
  final List<Offset> wristTrail;

  BoxingPosePainter({
    required this.points,
    required this.punchingSide,
    required this.highlight,
    this.wristTrail = const [],
  });

  static const _links = <(PoseLandmarkType, PoseLandmarkType)>[
    (PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder),
    (PoseLandmarkType.leftHip, PoseLandmarkType.rightHip),
    (PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip),
    (PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip),
    (PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow),
    (PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist),
    (PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow),
    (PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist),
    (PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee),
    (PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle),
    (PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee),
    (PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white.withAlpha(110);
    for (final (a, b) in _links) {
      final pa = points[a];
      final pb = points[b];
      if (pa != null && pb != null) canvas.drawLine(pa, pb, base);
    }

    final isLeft = punchingSide == PoseSide.left;
    final arm = [
      isLeft ? PoseLandmarkType.leftShoulder : PoseLandmarkType.rightShoulder,
      isLeft ? PoseLandmarkType.leftElbow : PoseLandmarkType.rightElbow,
      isLeft ? PoseLandmarkType.leftWrist : PoseLandmarkType.rightWrist,
    ];
    final active = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.5
      ..strokeCap = StrokeCap.round
      ..color = highlight;
    for (var i = 0; i < arm.length - 1; i++) {
      final pa = points[arm[i]];
      final pb = points[arm[i + 1]];
      if (pa != null && pb != null) canvas.drawLine(pa, pb, active);
    }

    if (wristTrail.length >= 2) {
      final trail = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3.5;
      for (var i = 0; i < wristTrail.length - 1; i++) {
        final alpha = ((i + 1) / wristTrail.length * 230).toInt().clamp(40, 255);
        trail.color = Colors.tealAccent.withAlpha(alpha);
        canvas.drawLine(wristTrail[i], wristTrail[i + 1], trail);
      }
    }

    final fill = Paint()..color = Colors.redAccent;
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white;
    for (final p in points.values) {
      canvas.drawCircle(p, 4.5, fill);
      canvas.drawCircle(p, 4.5, border);
    }
  }

  @override
  bool shouldRepaint(covariant BoxingPosePainter old) => true;
}
