import 'boxing_config.dart';

/// Resultado de un criterio observable.
///
/// [notEvaluable] NO es un error técnico: significa que la captura (oclusión,
/// baja confianza o perspectiva) no permitió medirlo.
enum CriterionStatus { met, observation, notEvaluable }

/// Criterios observables. El orden de [priority] decide qué mensajes se
/// muestran primero (menor = más importante).
enum PunchCriterion {
  armMatch,
  guardHand,
  elbowExtension,
  elbowFlexion,
  returnToGuard,
  rotation,
  straightTrajectory,
  curvedTrajectory,
  torsoStability,
}

extension PunchCriterionInfo on PunchCriterion {
  String get label {
    switch (this) {
      case PunchCriterion.armMatch:
        return 'Brazo utilizado';
      case PunchCriterion.guardHand:
        return 'Mano contraria en guardia';
      case PunchCriterion.elbowExtension:
        return 'Extensión del codo';
      case PunchCriterion.elbowFlexion:
        return 'Flexión del codo';
      case PunchCriterion.returnToGuard:
        return 'Retorno a la guardia';
      case PunchCriterion.rotation:
        return 'Rotación del torso';
      case PunchCriterion.straightTrajectory:
        return 'Trayectoria recta';
      case PunchCriterion.curvedTrajectory:
        return 'Trayectoria curva';
      case PunchCriterion.torsoStability:
        return 'Estabilidad del torso';
    }
  }

  int get priority => index;

  /// Mensaje breve cuando el criterio tiene una observación técnica.
  String observationMessage(PunchType punch) {
    switch (this) {
      case PunchCriterion.armMatch:
        return 'Se detectó el otro brazo: este golpe se lanza con la mano ${punch.arm.label}.';
      case PunchCriterion.guardHand:
        return 'Mantén la mano contraria en guardia.';
      case PunchCriterion.elbowExtension:
        return 'Se detectó una extensión limitada del brazo.';
      case PunchCriterion.elbowFlexion:
        return 'El codo se abrió demasiado para un gancho: mantenlo flexionado.';
      case PunchCriterion.returnToGuard:
        return 'Procura regresar a la posición inicial.';
      case PunchCriterion.rotation:
        return 'Se detectó una rotación reducida del torso.';
      case PunchCriterion.straightTrajectory:
        return 'La muñeca se desvió: busca una trayectoria más recta.';
      case PunchCriterion.curvedTrajectory:
        return 'Se detectó una trayectoria poco curva para un gancho.';
      case PunchCriterion.torsoStability:
        return 'Mantén el torso estable: se detectó inclinación o desplazamiento marcado.';
    }
  }

  /// Mensaje cuando la captura no permitió evaluar el criterio.
  String get notEvaluableMessage {
    switch (this) {
      case PunchCriterion.straightTrajectory:
      case PunchCriterion.curvedTrajectory:
        return 'No fue posible evaluar la trayectoria del golpe.';
      default:
        return 'No fue posible evaluar: ${label.toLowerCase()}.';
    }
  }
}

class CriterionResult {
  final PunchCriterion criterion;
  final CriterionStatus status;

  /// Valor medido, solo informativo (grados, ratio, etc.). Nulo si no se midió.
  final double? measured;

  const CriterionResult(this.criterion, this.status, {this.measured});

  bool get isEvaluable => status != CriterionStatus.notEvaluable;
}

/// Clasificación global de un golpe.
enum PunchOutcome {
  /// Todos los criterios evaluados se cumplen.
  meetsCriteria,

  /// Al menos un criterio evaluado tiene una observación técnica.
  withObservations,

  /// La captura no permitió evaluar lo esencial del golpe.
  notEvaluable,
}

/// Resultado individual de un golpe detectado.
class PunchEvaluation {
  final int number;
  final PunchType expected;

  /// Brazo (según guardia) con el que se detectó el golpe.
  final BoxingArm armUsed;
  final int startMs;
  final int durationMs;
  final double peakDisplacement;
  final List<CriterionResult> criteria;

  const PunchEvaluation({
    required this.number,
    required this.expected,
    required this.armUsed,
    required this.startMs,
    required this.durationMs,
    required this.peakDisplacement,
    required this.criteria,
  });

  CriterionResult? resultOf(PunchCriterion c) {
    for (final r in criteria) {
      if (r.criterion == c) return r;
    }
    return null;
  }

  /// Criterio principal: la extensión (rectos) o la flexión (ganchos).
  PunchCriterion get primaryCriterion =>
      expected.isHook ? PunchCriterion.elbowFlexion : PunchCriterion.elbowExtension;

  PunchOutcome get outcome {
    final primary = resultOf(primaryCriterion);
    final evaluable = criteria.where((c) => c.isEvaluable).length;
    if (primary == null || !primary.isEvaluable || evaluable * 2 < criteria.length) {
      return PunchOutcome.notEvaluable;
    }
    if (criteria.any((c) => c.status == CriterionStatus.observation)) {
      return PunchOutcome.withObservations;
    }
    return PunchOutcome.meetsCriteria;
  }

  /// Observaciones técnicas ordenadas por prioridad.
  List<PunchCriterion> get observations {
    final list = criteria
        .where((c) => c.status == CriterionStatus.observation)
        .map((c) => c.criterion)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    return list;
  }

  /// Uno o dos mensajes como máximo. Primero los técnicos; si el golpe no
  /// tiene observaciones pero algo no se pudo evaluar, un aviso de captura.
  List<String> feedback({int max = 2}) {
    final messages = observations.take(max).map((c) => c.observationMessage(expected)).toList();
    if (messages.length < max && outcome == PunchOutcome.notEvaluable) {
      messages.add('Ajusta tu posición respecto a la cámara.');
    } else if (messages.length < max) {
      final missing = criteria.where((c) => !c.isEvaluable).toList()
        ..sort((a, b) => a.criterion.priority.compareTo(b.criterion.priority));
      if (missing.isNotEmpty) messages.add(missing.first.criterion.notEvaluableMessage);
    }
    if (messages.isEmpty) messages.add('Golpe dentro de los criterios observables.');
    return messages;
  }
}
