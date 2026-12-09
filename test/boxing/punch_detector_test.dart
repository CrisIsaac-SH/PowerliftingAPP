import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:powerliftingapp/boxing/boxing_config.dart';
import 'package:powerliftingapp/boxing/boxing_session_summary.dart';
import 'package:powerliftingapp/boxing/punch_detector.dart';
import 'package:powerliftingapp/boxing/punch_evaluation.dart';

import 'synthetic_poses.dart';

typedef PoseAt = Pose Function(double t);

void main() {
  late FrameClock clock;

  setUp(() => clock = FrameClock());

  /// Calibra con la guardia quieta durante ~2 s.
  void calibrate(PunchDetector d, {Pose? guard}) {
    for (var i = 0; i < 60; i++) {
      d.update(guard ?? SyntheticBoxer.pose(), clock.tick());
    }
    expect(d.isCalibrated, isTrue, reason: 'debió calibrar');
  }

  /// Ejecuta un gesto: [out] frames de ida (t 0→1), [back] de vuelta (1→0)
  /// y [rest] en guardia. Devuelve las evaluaciones cerradas y las fases vistas.
  (List<PunchEvaluation>, List<PunchPhase>) run(
    PunchDetector d,
    PoseAt at, {
    int out = 6,
    int hold = 0,
    int back = 6,
    int rest = 10,
    Pose? restPose,
  }) {
    final closed = <PunchEvaluation>[];
    final phases = <PunchPhase>[];
    void feed(Pose p) {
      final e = d.update(p, clock.tick());
      if (e != null) closed.add(e);
      phases.add(d.phase);
    }

    for (var i = 1; i <= out; i++) {
      feed(at(i / out));
    }
    for (var i = 0; i < hold; i++) {
      feed(at(1));
    }
    for (var i = back - 1; i >= 0; i--) {
      feed(at(i / back));
    }
    for (var i = 0; i < rest; i++) {
      feed(restPose ?? SyntheticBoxer.pose());
    }
    return (closed, phases);
  }

  // Golpes sintéticos -------------------------------------------------------

  Pose jab(double t, {Set<PoseLandmarkType> low = const {}, Offset? rearWrist}) =>
      SyntheticBoxer.pose(
        leftElbow: SyntheticBoxer.lerp(SyntheticBoxer.leftElbowGuard, const Offset(285, 197), t),
        leftWrist: SyntheticBoxer.lerp(SyntheticBoxer.leftWristGuard, const Offset(340, 193), t),
        rightWrist: rearWrist,
        lowConfidence: low,
      );

  /// Jab que se queda corto: el codo no se extiende.
  Pose shortJab(double t) => SyntheticBoxer.pose(
        leftElbow: SyntheticBoxer.lerp(SyntheticBoxer.leftElbowGuard, const Offset(275, 230), t),
        leftWrist: SyntheticBoxer.lerp(SyntheticBoxer.leftWristGuard, const Offset(310, 175), t),
      );

  Pose cross(double t, {double rotation = 15}) => SyntheticBoxer.pose(
        rightElbow: SyntheticBoxer.lerp(SyntheticBoxer.rightElbowGuard, const Offset(215, 197), t),
        rightWrist: SyntheticBoxer.lerp(SyntheticBoxer.rightWristGuard, const Offset(265, 193), t),
        shoulderRotationDeg: rotation * t,
      );

  Pose leadHook(double t) => SyntheticBoxer.pose(
        leftElbow: SyntheticBoxer.lerp(SyntheticBoxer.leftElbowGuard, const Offset(290, 205), t),
        leftWrist: SyntheticBoxer.bezier(
          SyntheticBoxer.leftWristGuard,
          const Offset(265, 120),
          const Offset(320, 150),
          t,
        ),
        shoulderRotationDeg: -12 * t,
      );

  PunchDetector detector(PunchType p, [Stance s = Stance.orthodox]) =>
      PunchDetector(punchType: p, stance: s);

  group('calibración', () {
    test('no cuenta golpes antes de calibrar', () {
      final d = detector(PunchType.jab);
      final (closed, _) = run(d, jab, rest: 0);
      expect(closed, isEmpty);
      expect(d.phase, PunchPhase.calibrating);
    });

    test('se reinicia si las muñecas se mueven durante la calibración', () {
      final d = detector(PunchType.jab);
      for (var i = 0; i < 30; i++) {
        d.update(SyntheticBoxer.pose(), clock.tick());
      }
      d.update(jab(1), clock.tick());
      expect(d.isCalibrated, isFalse);
      expect(d.calibrationProgress, lessThan(0.1));
    });

    test('calibra tras sostener la guardia', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      expect(d.phase, PunchPhase.guard);
      expect(d.calibration!.torsoLength, closeTo(120, 0.5));
    });
  });

  group('máquina de estados', () {
    test('un jab pasa por todas las fases y se cuenta una vez', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      // Gesto lento para ver cada fase en al menos un frame.
      final (closed, phases) = run(d, jab, out: 16, back: 16);
      expect(closed, hasLength(1));
      expect(phases, containsAllInOrder([
        PunchPhase.start,
        PunchPhase.development,
        PunchPhase.peak,
        PunchPhase.returning,
        PunchPhase.guard,
      ]));
      expect(d.phase, PunchPhase.guard);
    });

    test('dos jabs seguidos cuentan dos', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, jab);
      run(d, jab);
      expect(d.punches, hasLength(2));
      expect(d.punches.map((p) => p.number), [1, 2]);
    });

    test('no volver a la guardia cuenta una vez con observación de retorno', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      // Sale, recoge solo un poco y se queda fuera de la guardia.
      final (closed, _) = run(
        d,
        jab,
        out: 6,
        back: 0,
        rest: 80,
        restPose: jab(0.6),
      );
      expect(closed, hasLength(1));
      expect(closed.single.resultOf(PunchCriterion.returnToGuard)!.status,
          CriterionStatus.observation);
      expect(d.phase, isNot(PunchPhase.guard));
      // Al volver a la guardia no se genera otro golpe.
      final (after, _) = run(d, (t) => SyntheticBoxer.pose(), out: 1, back: 0, rest: 10);
      expect(after, isEmpty);
      expect(d.punches, hasLength(1));
    });

    test('sostener el brazo en el pico cuenta una vez, sin retorno', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      final (closed, _) = run(d, jab, out: 6, back: 0, rest: 120, restPose: jab(1));
      expect(closed, hasLength(1));
      expect(closed.single.resultOf(PunchCriterion.returnToGuard)!.status,
          CriterionStatus.observation);
    });

    test('oscilación cerca del umbral de inicio no cuenta (histéresis)', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      for (var i = 0; i < 40; i++) {
        // ~0.15–0.25 torsos: abre, pero nunca llega al recorrido mínimo.
        final t = i.isEven ? 0.18 : 0.30;
        d.update(jab(t), clock.tick());
      }
      run(d, (t) => SyntheticBoxer.pose(), out: 1, back: 0);
      expect(d.punches, isEmpty);
    });

    test('perder la muñeca a mitad del golpe lo cancela sin contarlo', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      for (var i = 1; i <= 4; i++) {
        d.update(jab(i / 6), clock.tick());
      }
      expect(d.phase, isIn([PunchPhase.start, PunchPhase.development]));
      for (var i = 0; i < 20; i++) {
        d.update(
          SyntheticBoxer.pose(missing: {PoseLandmarkType.leftWrist}),
          clock.tick(),
        );
      }
      expect(d.punches, isEmpty);
      expect(d.phase, PunchPhase.recovering);
    });

    test('frames sin cuerpo durante el golpe también lo cancelan', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      for (var i = 1; i <= 4; i++) {
        d.update(jab(i / 6), clock.tick());
      }
      for (var i = 0; i < 20; i++) {
        d.markMissing(clock.tick());
      }
      expect(d.punches, isEmpty);
      run(d, (t) => SyntheticBoxer.pose(), out: 1, back: 0);
      expect(d.phase, PunchPhase.guard);
    });

    test('la guardia zurda detecta el jab con el brazo derecho', () {
      final d = detector(PunchType.jab, Stance.southpaw);
      calibrate(d);
      // Para un zurdo el brazo adelantado es el derecho: este gesto es su jab.
      run(d, cross);
      expect(d.punches, hasLength(1));
      expect(d.punches.single.armUsed, BoxingArm.lead);
      expect(d.punches.single.resultOf(PunchCriterion.armMatch)!.status, CriterionStatus.met);
    });
  });

  group('criterios', () {
    test('jab limpio cumple todos los criterios', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, jab);
      final p = d.punches.single;
      expect(p.outcome, PunchOutcome.meetsCriteria, reason: _describe(p));
    });

    test('jab corto genera observación de extensión', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, shortJab);
      final p = d.punches.single;
      expect(p.resultOf(PunchCriterion.elbowExtension)!.status, CriterionStatus.observation);
      expect(p.outcome, PunchOutcome.withObservations);
      expect(p.feedback(), contains('Se detectó una extensión limitada del brazo.'));
    });

    test('bajar la mano contraria genera observación de guardia', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, (t) => jab(t, rearWrist: SyntheticBoxer.lerp(
            SyntheticBoxer.rightWristGuard, const Offset(160, 260), t)));
      final p = d.punches.single;
      expect(p.resultOf(PunchCriterion.guardHand)!.status, CriterionStatus.observation);
      expect(p.feedback().first, 'Mantén la mano contraria en guardia.');
    });

    test('lanzar con el otro brazo se marca como brazo no correspondiente', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, cross);
      final p = d.punches.single;
      expect(p.armUsed, BoxingArm.rear);
      expect(p.resultOf(PunchCriterion.armMatch)!.status, CriterionStatus.observation);
    });

    test('codo oculto: extensión No evaluable, no incorrecta', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, (t) => jab(t, low: t > 0 ? {PoseLandmarkType.leftElbow} : const {}));
      final p = d.punches.single;
      expect(p.resultOf(PunchCriterion.elbowExtension)!.status, CriterionStatus.notEvaluable);
      expect(p.outcome, PunchOutcome.notEvaluable);
      expect(p.observations, isNot(contains(PunchCriterion.elbowExtension)));
      expect(p.feedback(), contains('Ajusta tu posición respecto a la cámara.'));
    });

    test('recto con rotación cumple; sin rotación tiene observación', () {
      final con = detector(PunchType.cross);
      calibrate(con);
      run(con, cross);
      expect(con.punches.single.resultOf(PunchCriterion.rotation)!.status,
          CriterionStatus.met);

      clock = FrameClock();
      final sin = detector(PunchType.cross);
      calibrate(sin);
      run(sin, (t) => cross(t, rotation: 0));
      expect(sin.punches.single.resultOf(PunchCriterion.rotation)!.status,
          CriterionStatus.observation);
    });

    test('gancho con codo flexionado y trayectoria curva cumple', () {
      final d = detector(PunchType.leadHook);
      calibrate(d);
      run(d, leadHook);
      final p = d.punches.single;
      expect(p.resultOf(PunchCriterion.elbowFlexion)!.status, CriterionStatus.met,
          reason: _describe(p));
      expect(p.resultOf(PunchCriterion.curvedTrajectory)!.status, CriterionStatus.met,
          reason: _describe(p));
      expect(p.outcome, PunchOutcome.meetsCriteria, reason: _describe(p));
    });

    test('gancho con brazo recto: observación de flexión y de trayectoria', () {
      final d = detector(PunchType.leadHook);
      calibrate(d);
      run(d, jab);
      final p = d.punches.single;
      expect(p.resultOf(PunchCriterion.elbowFlexion)!.status, CriterionStatus.observation);
      expect(p.resultOf(PunchCriterion.curvedTrajectory)!.status, CriterionStatus.observation);
    });
  });

  group('resumen de sesión', () {
    test('el porcentaje excluye los criterios no evaluables', () {
      final d = detector(PunchType.jab);
      calibrate(d);
      run(d, jab); // 5/5 cumplidos
      run(d, (t) => jab(t, low: t > 0 ? {PoseLandmarkType.leftElbow} : const {}));
      run(d, shortJab); // extensión con observación
      final s = BoxingSessionSummary(
        punchType: PunchType.jab,
        stance: Stance.orthodox,
        duration: const Duration(seconds: 30),
        punches: d.punches,
      );
      expect(s.totalDetected, 3);
      expect(s.meetsCriteria, 1);
      expect(s.withObservations, 1);
      expect(s.notEvaluable, 1);
      // La extensión del segundo golpe no se pudo medir y no entra al cálculo.
      expect(s.criteriaEvaluated, lessThan(15));
      expect(s.compliancePercent, closeTo(s.criteriaMet * 100 / s.criteriaEvaluated, 1e-9));
      expect(s.frequentObservations.first.key, PunchCriterion.elbowExtension);
    });

    test('sin golpes el porcentaje es nulo', () {
      const s = BoxingSessionSummary(
        punchType: PunchType.cross,
        stance: Stance.southpaw,
        duration: Duration.zero,
        punches: [],
      );
      expect(s.compliancePercent, isNull);
      expect(s.frequentObservations, isEmpty);
    });
  });
}

String _describe(PunchEvaluation p) => p.criteria
    .map((c) => '${c.criterion.name}=${c.status.name}(${c.measured?.toStringAsFixed(2)})')
    .join(', ');
