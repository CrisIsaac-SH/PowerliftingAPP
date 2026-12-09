import 'boxing_config.dart';
import 'punch_evaluation.dart';

/// Resumen local de una sesión de boxeo de sombra.
///
/// El porcentaje de cumplimiento es experimental: cuenta criterios cumplidos
/// sobre criterios evaluados (excluye los No evaluables). No es una medida
/// definitiva de la calidad técnica del deportista.
class BoxingSessionSummary {
  final PunchType punchType;
  final Stance stance;
  final Duration duration;
  final List<PunchEvaluation> punches;

  const BoxingSessionSummary({
    required this.punchType,
    required this.stance,
    required this.duration,
    required this.punches,
  });

  int get totalDetected => punches.length;

  int _count(PunchOutcome o) => punches.where((p) => p.outcome == o).length;
  int get meetsCriteria => _count(PunchOutcome.meetsCriteria);
  int get withObservations => _count(PunchOutcome.withObservations);
  int get notEvaluable => _count(PunchOutcome.notEvaluable);

  int get criteriaMet => punches
      .expand((p) => p.criteria)
      .where((c) => c.status == CriterionStatus.met)
      .length;

  int get criteriaEvaluated =>
      punches.expand((p) => p.criteria).where((c) => c.isEvaluable).length;

  /// Porcentaje 0–100, o nulo si no se pudo evaluar ningún criterio.
  double? get compliancePercent {
    final evaluated = criteriaEvaluated;
    if (evaluated == 0) return null;
    return criteriaMet * 100 / evaluated;
  }

  /// Observaciones técnicas más frecuentes, de mayor a menor.
  List<MapEntry<PunchCriterion, int>> get frequentObservations {
    final counts = <PunchCriterion, int>{};
    for (final p in punches) {
      for (final c in p.observations) {
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }
    final list = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.priority.compareTo(b.key.priority);
      });
    return list;
  }

  /// Criterios que con más frecuencia no se pudieron evaluar (captura).
  List<MapEntry<PunchCriterion, int>> get frequentNotEvaluable {
    final counts = <PunchCriterion, int>{};
    for (final p in punches) {
      for (final c in p.criteria.where((c) => !c.isEvaluable)) {
        counts[c.criterion] = (counts[c.criterion] ?? 0) + 1;
      }
    }
    return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}
