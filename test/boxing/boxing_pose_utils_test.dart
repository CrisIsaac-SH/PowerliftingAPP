import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:powerliftingapp/boxing/boxing_config.dart';
import 'package:powerliftingapp/boxing/boxing_pose_utils.dart';
import 'package:powerliftingapp/utils/pose_math_utils.dart';

import 'synthetic_poses.dart';

void main() {
  group('correspondencia de brazos según la guardia', () {
    test('ortodoxa: adelantado izquierdo, atrasado derecho', () {
      expect(BoxingPoseUtils.anatomicalSide(BoxingArm.lead, Stance.orthodox), PoseSide.left);
      expect(BoxingPoseUtils.anatomicalSide(BoxingArm.rear, Stance.orthodox), PoseSide.right);
    });

    test('zurda: adelantado derecho, atrasado izquierdo', () {
      expect(BoxingPoseUtils.anatomicalSide(BoxingArm.lead, Stance.southpaw), PoseSide.right);
      expect(BoxingPoseUtils.anatomicalSide(BoxingArm.rear, Stance.southpaw), PoseSide.left);
    });

    test('una imagen espejada invierte el lado anatómico', () {
      expect(
        BoxingPoseUtils.anatomicalSide(BoxingArm.lead, Stance.orthodox, mirroredInput: true),
        PoseSide.right,
      );
    });

    test('cada golpe usa el brazo esperado', () {
      expect(PunchType.jab.arm, BoxingArm.lead);
      expect(PunchType.leadHook.arm, BoxingArm.lead);
      expect(PunchType.cross.arm, BoxingArm.rear);
      expect(PunchType.rearHook.arm, BoxingArm.rear);
    });
  });

  group('geometría', () {
    test('diferencia entre líneas ignora el sentido', () {
      expect(BoxingPoseUtils.lineAngleDelta(10, 190), closeTo(0, 1e-9));
      expect(BoxingPoseUtils.lineAngleDelta(170, -170), closeTo(20, 1e-9));
      expect(BoxingPoseUtils.lineAngleDelta(0, 90), closeTo(90, 1e-9));
    });

    test('desviación de trayectoria: recta, curva y demasiado corta', () {
      final recta = [for (var i = 0; i <= 5; i++) Offset(i * 0.2, 0)];
      expect(BoxingPoseUtils.deviationRatio(recta, minLength: 0.25), closeTo(0, 1e-9));

      final curva = [const Offset(0, 0), const Offset(0.5, -0.3), const Offset(1, 0)];
      expect(BoxingPoseUtils.deviationRatio(curva, minLength: 0.25), closeTo(0.3, 1e-9));

      final corta = [const Offset(0, 0), const Offset(0.05, 0), const Offset(0.1, 0)];
      expect(BoxingPoseUtils.deviationRatio(corta, minLength: 0.25), isNull);
    });
  });

  group('medidas normalizadas', () {
    BoxingBodySnapshot snap(Pose p) => BoxingBodySnapshot.fromLandmarks(
          p.landmarks,
          stance: Stance.orthodox,
          thresholds: BoxingThresholds.defaults,
        );

    test('no dependen de la distancia a la cámara ni de la posición', () {
      final cerca = snap(SyntheticBoxer.pose());
      final lejos = snap(SyntheticBoxer.pose(scale: 0.5, shift: const Offset(40, 10)));
      expect(cerca.torsoLength, closeTo(120, 0.5));
      expect(lejos.torsoLength, closeTo(60, 0.5));
      expect(lejos.leadWrist!.dx, closeTo(cerca.leadWrist!.dx, 1e-6));
      expect(lejos.leadWrist!.dy, closeTo(cerca.leadWrist!.dy, 1e-6));
      expect(lejos.leadElbowAngle, closeTo(cerca.leadElbowAngle!, 1e-6));
      expect(lejos.shoulderWidth, closeTo(cerca.shoulderWidth!, 1e-6));
    });

    test('ángulo del codo coincide con PoseMathUtils', () {
      final p = SyntheticBoxer.pose(
        leftElbow: const Offset(285, 197),
        leftWrist: const Offset(340, 193),
      );
      final s = snap(p);
      final esperado = PoseMathUtils.calcularAngulo(
        p.landmarks[PoseLandmarkType.leftShoulder]!,
        p.landmarks[PoseLandmarkType.leftElbow]!,
        p.landmarks[PoseLandmarkType.leftWrist]!,
      );
      expect(s.leadElbowAngle, closeTo(esperado, 1e-9));
      expect(s.leadElbowAngle, greaterThan(170));
    });

    test('una articulación con baja confianza deja la medida en nulo', () {
      final s = snap(SyntheticBoxer.pose(lowConfidence: {PoseLandmarkType.leftElbow}));
      expect(s.leadElbowAngle, isNull);
      expect(s.leadWrist, isNotNull);
      expect(s.rearElbowAngle, isNotNull);
    });

    test('sin caderas no hay torso y se usa la referencia calibrada', () {
      final sinCaderas = SyntheticBoxer.pose(
        missing: {PoseLandmarkType.leftHip, PoseLandmarkType.rightHip},
      );
      expect(snap(sinCaderas).leadWrist, isNull);
      final conRespaldo = BoxingBodySnapshot.fromLandmarks(
        sinCaderas.landmarks,
        stance: Stance.orthodox,
        thresholds: BoxingThresholds.defaults,
        fallbackTorso: 120,
      );
      expect(conRespaldo.leadWrist, isNotNull);
      expect(conRespaldo.torsoLean, isNull);
    });
  });

  group('calidad de captura', () {
    test('cuerpo completo y confiable es buena', () {
      final q = CaptureQuality.assess(SyntheticBoxer.pose().landmarks, BoxingThresholds.defaults);
      expect(q.level, CaptureLevel.good);
      expect(q.warning, isNull);
    });

    test('sin tobillos pide alejarse', () {
      final q = CaptureQuality.assess(
        SyntheticBoxer.pose(missing: {PoseLandmarkType.leftAnkle, PoseLandmarkType.rightAnkle})
            .landmarks,
        BoxingThresholds.defaults,
      );
      expect(q.level, CaptureLevel.fair);
      expect(q.fullBodyVisible, isFalse);
      expect(q.warning, contains('Aléjate'));
    });

    test('brazo oculto es captura pobre', () {
      final q = CaptureQuality.assess(
        SyntheticBoxer.pose(lowConfidence: {PoseLandmarkType.rightWrist}).landmarks,
        BoxingThresholds.defaults,
      );
      expect(q.level, CaptureLevel.poor);
      expect(q.upperBodyVisible, isFalse);
    });

    test('sin pose no hay cuerpo', () {
      expect(CaptureQuality.assess(null, BoxingThresholds.defaults).level, CaptureLevel.none);
    });
  });
}
