import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'boxing_config.dart';
import 'boxing_pose_utils.dart';
import 'punch_evaluation.dart';

/// Referencias individuales tomadas en la calibración en guardia.
class GuardCalibration {
  Offset leadWrist;
  Offset rearWrist;
  Offset? midHip;
  final double torsoLength;
  final double? leadElbowAngle;
  final double? rearElbowAngle;
  final double? shoulderLineAngle;
  final double? shoulderWidth;
  final double? hipLineAngle;
  final double? hipWidth;
  final double? torsoLean;

  GuardCalibration({
    required this.leadWrist,
    required this.rearWrist,
    required this.torsoLength,
    this.midHip,
    this.leadElbowAngle,
    this.rearElbowAngle,
    this.shoulderLineAngle,
    this.shoulderWidth,
    this.hipLineAngle,
    this.hipWidth,
    this.torsoLean,
  });

  Offset wristOf(BoxingArm arm) => arm == BoxingArm.lead ? leadWrist : rearWrist;
  double? elbowAngleOf(BoxingArm arm) => arm == BoxingArm.lead ? leadElbowAngle : rearElbowAngle;
}

/// Un frame dentro de un golpe abierto.
class PunchSample {
  final int timeMs;
  final BoxingBodySnapshot body;

  /// Desplazamiento de la muñeca que golpea respecto a su guardia (torsos).
  final double displacement;

  const PunchSample(this.timeMs, this.body, this.displacement);
}

/// Reglas heurísticas de evaluación por tipo de golpe.
///
/// Cada criterio devuelve Cumple, Observación o No evaluable. Un criterio sin
/// datos suficientes (articulaciones ocultas o de baja confianza) es
/// No evaluable, nunca incorrecto.
class BoxingRules {
  const BoxingRules._();

  static List<PunchCriterion> criteriaFor(PunchType punch) {
    switch (punch) {
      case PunchType.jab:
        return const [
          PunchCriterion.armMatch,
          PunchCriterion.elbowExtension,
          PunchCriterion.straightTrajectory,
          PunchCriterion.guardHand,
          PunchCriterion.returnToGuard,
        ];
      case PunchType.cross:
        return const [
          PunchCriterion.armMatch,
          PunchCriterion.elbowExtension,
          PunchCriterion.rotation,
          PunchCriterion.torsoStability,
          PunchCriterion.guardHand,
          PunchCriterion.returnToGuard,
        ];
      case PunchType.leadHook:
      case PunchType.rearHook:
        return const [
          PunchCriterion.armMatch,
          PunchCriterion.elbowFlexion,
          PunchCriterion.curvedTrajectory,
          PunchCriterion.rotation,
          PunchCriterion.torsoStability,
          PunchCriterion.returnToGuard,
        ];
    }
  }

  static PunchEvaluation evaluate({
    required int number,
    required PunchType expected,
    required BoxingArm armUsed,
    required GuardCalibration guard,
    required List<PunchSample> samples,
    required int peakIndex,
    required bool returnedToGuard,
    required int startMs,
    required int durationMs,
    BoxingThresholds thresholds = BoxingThresholds.defaults,
  }) {
    final ctx = _Ctx(expected, armUsed, guard, samples, peakIndex, returnedToGuard, thresholds);
    final results = criteriaFor(expected).map(ctx.evaluate).toList();
    final peak = samples.isEmpty ? 0.0 : samples[peakIndex.clamp(0, samples.length - 1)].displacement;
    return PunchEvaluation(
      number: number,
      expected: expected,
      armUsed: armUsed,
      startMs: startMs,
      durationMs: durationMs,
      peakDisplacement: peak,
      criteria: results,
    );
  }
}

class _Ctx {
  final PunchType expected;
  final BoxingArm arm;
  final GuardCalibration guard;
  final List<PunchSample> samples;
  final int peakIndex;
  final bool returned;
  final BoxingThresholds t;

  _Ctx(this.expected, this.arm, this.guard, this.samples, this.peakIndex, this.returned, this.t);

  /// Muestras desde el inicio hasta el pico (incluye uno posterior para no
  /// perder la extensión máxima si cae entre frames).
  List<PunchSample> get outward {
    if (samples.isEmpty) return const [];
    final end = math.min(samples.length, peakIndex + 2);
    return samples.sublist(0, end);
  }

  CriterionResult evaluate(PunchCriterion c) {
    switch (c) {
      case PunchCriterion.armMatch:
        return CriterionResult(
          c,
          arm == expected.arm ? CriterionStatus.met : CriterionStatus.observation,
        );
      case PunchCriterion.returnToGuard:
        return CriterionResult(c, returned ? CriterionStatus.met : CriterionStatus.observation);
      case PunchCriterion.elbowExtension:
        return _elbowExtension();
      case PunchCriterion.elbowFlexion:
        return _elbowFlexion();
      case PunchCriterion.straightTrajectory:
        return _trajectory(c, straight: true);
      case PunchCriterion.curvedTrajectory:
        return _trajectory(c, straight: false);
      case PunchCriterion.guardHand:
        return _guardHand();
      case PunchCriterion.rotation:
        return _rotation();
      case PunchCriterion.torsoStability:
        return _stability();
    }
  }

  CriterionResult _notEvaluable(PunchCriterion c) =>
      CriterionResult(c, CriterionStatus.notEvaluable);

  CriterionResult _elbowExtension() {
    const c = PunchCriterion.elbowExtension;
    final angles = outward.map((s) => s.body.elbowAngleOf(arm)).whereType<double>().toList();
    if (angles.length < t.minSamplesForCriterion) return _notEvaluable(c);
    final maxAngle = angles.reduce(math.max);
    final guardAngle = guard.elbowAngleOf(arm);
    final extended = maxAngle >= t.straightMinElbowAngle;
    final gained = guardAngle == null || maxAngle - guardAngle >= t.straightMinElbowGain;
    return CriterionResult(
      c,
      extended && gained ? CriterionStatus.met : CriterionStatus.observation,
      measured: maxAngle,
    );
  }

  CriterionResult _elbowFlexion() {
    const c = PunchCriterion.elbowFlexion;
    final angles = outward.map((s) => s.body.elbowAngleOf(arm)).whereType<double>().toList();
    if (angles.length < t.minSamplesForCriterion) return _notEvaluable(c);

    // Ángulo en el pico; si ese frame no lo tiene, el más cercano válido.
    double? atPeak;
    for (var offset = 0; offset < samples.length && atPeak == null; offset++) {
      for (final i in [peakIndex - offset, peakIndex + offset]) {
        if (i >= 0 && i < samples.length) {
          atPeak ??= samples[i].body.elbowAngleOf(arm);
        }
      }
    }
    if (atPeak == null) return _notEvaluable(c);
    final maxAngle = angles.reduce(math.max);
    final ok = atPeak >= t.hookMinElbowAngle &&
        atPeak <= t.hookMaxElbowAngle &&
        maxAngle <= t.hookMaxElbowAngle + 10;
    return CriterionResult(
      c,
      ok ? CriterionStatus.met : CriterionStatus.observation,
      measured: atPeak,
    );
  }

  CriterionResult _trajectory(PunchCriterion c, {required bool straight}) {
    final path = outward.map((s) => s.body.wristOf(arm)).whereType<Offset>().toList();
    final ratio = BoxingPoseUtils.deviationRatio(path, minLength: t.minTrajectoryLength);
    if (ratio == null) return _notEvaluable(c);
    final ok = straight ? ratio <= t.straightMaxDeviation : ratio >= t.hookMinDeviation;
    return CriterionResult(
      c,
      ok ? CriterionStatus.met : CriterionStatus.observation,
      measured: ratio,
    );
  }

  CriterionResult _guardHand() {
    const c = PunchCriterion.guardHand;
    final other = arm.opposite;
    final ref = guard.wristOf(other);
    final points = samples.map((s) => s.body.wristOf(other)).whereType<Offset>().toList();
    if (points.length < t.minSamplesForCriterion) return _notEvaluable(c);
    var maxDisp = 0.0;
    var maxDrop = 0.0;
    for (final p in points) {
      maxDisp = math.max(maxDisp, (p - ref).distance);
      // En la imagen la y crece hacia abajo: positivo = la mano bajó.
      maxDrop = math.max(maxDrop, p.dy - ref.dy);
    }
    final ok = maxDisp <= t.guardHandMaxDisplacement && maxDrop <= t.guardHandMaxDrop;
    return CriterionResult(
      c,
      ok ? CriterionStatus.met : CriterionStatus.observation,
      measured: maxDisp,
    );
  }

  CriterionResult _rotation() {
    const c = PunchCriterion.rotation;
    final shAngle0 = guard.shoulderLineAngle;
    if (shAngle0 == null) return _notEvaluable(c);
    final shAngles = samples.map((s) => s.body.shoulderLineAngle).whereType<double>().toList();
    if (shAngles.length < t.minSamplesForCriterion) return _notEvaluable(c);

    double maxDelta(List<double> values, double ref) =>
        values.map((v) => BoxingPoseUtils.lineAngleDelta(v, ref)).reduce(math.max);
    double? maxRelChange(List<double> values, double? ref) {
      if (ref == null || ref <= 0 || values.isEmpty) return null;
      return values.map((v) => (v - ref).abs() / ref).reduce(math.max);
    }

    final shoulderRot = maxDelta(shAngles, shAngle0);
    final shoulderWidth = maxRelChange(
      samples.map((s) => s.body.shoulderWidth).whereType<double>().toList(),
      guard.shoulderWidth,
    );
    final hipAngles = samples.map((s) => s.body.hipLineAngle).whereType<double>().toList();
    final hipRot = (guard.hipLineAngle != null && hipAngles.isNotEmpty)
        ? maxDelta(hipAngles, guard.hipLineAngle!)
        : null;
    final hipWidth = maxRelChange(
      samples.map((s) => s.body.hipWidth).whereType<double>().toList(),
      guard.hipWidth,
    );

    final ok = shoulderRot >= t.minShoulderRotationDeg ||
        (shoulderWidth ?? 0) >= t.minShoulderWidthChange ||
        (hipRot ?? 0) >= t.minHipRotationDeg ||
        (hipWidth ?? 0) >= t.minHipWidthChange;
    return CriterionResult(
      c,
      ok ? CriterionStatus.met : CriterionStatus.observation,
      measured: shoulderRot,
    );
  }

  CriterionResult _stability() {
    const c = PunchCriterion.torsoStability;
    final lean0 = guard.torsoLean;
    if (lean0 == null) return _notEvaluable(c);
    final leans = samples.map((s) => s.body.torsoLean).whereType<double>().toList();
    if (leans.length < t.minSamplesForCriterion) return _notEvaluable(c);
    final leanChange = leans.map((v) => (v - lean0).abs()).reduce(math.max);

    double? hipShift;
    final hip0 = guard.midHip;
    if (hip0 != null) {
      for (final s in samples) {
        final hip = s.body.midHip;
        final torso = s.body.torsoLength ?? guard.torsoLength;
        if (hip == null || torso <= 0) continue;
        final shift = (hip - hip0).distance / torso;
        hipShift = math.max(hipShift ?? 0, shift);
      }
    }
    final ok = leanChange <= t.maxTorsoLeanChangeDeg && (hipShift ?? 0) <= t.maxHipShift;
    return CriterionResult(
      c,
      ok ? CriterionStatus.met : CriterionStatus.observation,
      measured: leanChange,
    );
  }
}
