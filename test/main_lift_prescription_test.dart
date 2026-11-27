import 'package:flutter_test/flutter_test.dart';
import 'package:powerliftingapp/utils/main_lift_prescription.dart';

void main() {
  test(
    'la carga depende de series realizadas, no de prescripciones futuras',
    () {
      final result = MainLiftPrescription.fromHistory([
        {'status': 'planned', 'weight': 300, 'reps': 5},
        {'status': 'completed', 'weight': 150, 'reps': 4},
        {'status': 'completed', 'weight': 80, 'reps': 5},
      ])!;
      expect(result.estimatedMaxKg, closeTo(170, 0.01));
      expect(result.weightKg, 127.5);
      expect(result.minWeightKg, 117.5);
      expect(result.maxWeightKg, 135);
      expect(result.sets, 3);
      expect(result.reps, 5);
    },
  );
  test('sin evidencia válida no se inventa un peso inicial', () {
    expect(
      MainLiftPrescription.fromHistory([
        {'status': 'completed', 'weight': double.nan, 'reps': 3},
        {'status': 'completed', 'weight': 0, 'reps': 5},
        {'status': 'completed', 'weight': 100, 'reps': 30},
      ]),
      isNull,
    );
  });
  test('marca declarada y principiante no inventan entrenamientos', () {
    final declared = MainLiftPrescription.fromDeclared(200);
    expect(declared.source, 'declared');
    expect(declared.minWeightKg, 120);
    expect(declared.weightKg, 130);
    expect(declared.maxWeightKg, 140);
    final beginner = MainLiftPrescription.beginner();
    expect(beginner.source, 'beginner');
    expect(beginner.weightKg, 0);
    expect(beginner.sets, 2);
  });
  test(
    'principiante avanza solo con dos días y esfuerzo cómodo registrado',
    () {
      final once = MainLiftPrescription.beginnerProgress([
        {'status': 'completed', 'weight': 40, 'date': '2026-11-20', 'rpe': 6},
      ]);
      expect(once.weightKg, 40);
      final twice = MainLiftPrescription.beginnerProgress([
        {'status': 'completed', 'weight': 40, 'date': '2026-11-21', 'rpe': 7},
        {'status': 'completed', 'weight': 37.5, 'date': '2026-11-20', 'rpe': 6},
      ]);
      expect(twice.weightKg, 42.5);
      final tired = MainLiftPrescription.beginnerProgress([
        {'status': 'completed', 'weight': 40, 'date': '2026-11-21', 'rpe': 9},
        {'status': 'completed', 'weight': 37.5, 'date': '2026-11-20', 'rpe': 6},
      ]);
      expect(tired.weightKg, 40);
    },
  );
  test('un single no se infla y los discos se redondean hacia abajo', () {
    final result = MainLiftPrescription.fromHistory([
      {'status': 'completed', 'weight': 161, 'reps': 1},
    ])!;
    expect(result.estimatedMaxKg, 161);
    expect(result.weightKg, 120);
  });
}
