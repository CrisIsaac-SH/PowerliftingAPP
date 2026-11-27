import 'one_rep_max.dart';

/// Propuesta de trabajo, no un intento de récord. Solo consume series realizadas.
class MainLiftPrescription {
  final double estimatedMaxKg;
  final double weightKg;
  final int sets;
  final int reps;
  final double minWeightKg;
  final double maxWeightKg;
  final String source;
  final String explanation;

  const MainLiftPrescription({
    required this.estimatedMaxKg,
    required this.weightKg,
    this.sets = 3,
    this.reps = 5,
    double? minWeightKg,
    double? maxWeightKg,
    this.source = 'history',
    this.explanation = 'Basado en una serie completada.',
  }) : minWeightKg = minWeightKg ?? weightKg,
       maxWeightKg = maxWeightKg ?? weightKg;

  static double _plate(double kg) => (kg / 2.5).floor() * 2.5;

  static MainLiftPrescription fromDeclared(double kg) => MainLiftPrescription(
    estimatedMaxKg: kg,
    minWeightKg: _plate(kg * 0.60),
    maxWeightKg: _plate(kg * 0.70),
    weightKg: _plate(kg * 0.65),
    source: 'declared',
    explanation:
        'Tu 1RM declarado sirve como referencia inicial. Se usa un rango conservador hasta registrar series reales.',
  );

  static MainLiftPrescription beginner() => const MainLiftPrescription(
    estimatedMaxKg: 0,
    minWeightKg: 0,
    maxWeightKg: 0,
    weightKg: 0,
    sets: 2,
    reps: 5,
    source: 'beginner',
    explanation:
        'Empieza con técnica sin carga obligatoria; registra una serie cómoda antes de recomendar peso.',
  );

  static MainLiftPrescription beginnerProgress(
    List<Map<String, dynamic>> rows,
  ) {
    final completed = rows
        .where(
          (row) =>
              row['status'] == 'completed' &&
              (double.tryParse('${row['weight']}') ?? 0) > 0,
        )
        .toList();
    if (completed.isEmpty) return beginner();
    completed.sort(
      (a, b) => '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}'),
    );
    final latest = completed.first;
    final lastWeight = double.tryParse('${latest['weight']}') ?? 0;
    final days = completed.map((row) => '${row['date'] ?? ''}').toSet();
    final rpe = double.tryParse('${latest['rpe']}');
    final increase = days.length >= 2 && rpe != null && rpe <= 7;
    final suggestion = _plate(lastWeight + (increase ? 2.5 : 0));
    return MainLiftPrescription(
      estimatedMaxKg: 0,
      weightKg: suggestion,
      minWeightKg: _plate(lastWeight),
      maxWeightKg: suggestion,
      sets: 2,
      reps: 5,
      source: 'beginner',
      explanation: increase
          ? 'Tu última sesión fue cómoda y ya entrenaste este movimiento en dos días. Prueba subir solo 2.5 kg; reduce la carga si la técnica cambia.'
          : 'Partimos de tu última carga realizada. Registra el RPE; tras dos días cómodos podrás probar una subida gradual.',
    );
  }

  static MainLiftPrescription? fromHistory(List<Map<String, dynamic>> rows) {
    var best = 0.0;
    for (final row in rows) {
      if (row['status'] != 'completed') continue;
      final weight = double.tryParse('${row['weight']}') ?? 0;
      final reps = int.tryParse('${row['reps']}') ?? 0;
      if (!weight.isFinite || weight <= 0 || reps < 1 || reps > 10) continue;
      final rm = PowerliftingUtils.calcular1RM(weight, reps);
      if (rm > best) best = rm;
    }
    if (best <= 0) return null;
    return MainLiftPrescription(
      estimatedMaxKg: best,
      minWeightKg: _plate(best * 0.70),
      maxWeightKg: _plate(best * 0.80),
      weightKg: _plate(best * 0.75),
      explanation:
          'Se tomó tu mejor serie completada (1 a 10 repeticiones), se estimó el 1RM y se propuso un rango de trabajo de 70–80%.',
    );
  }
}
