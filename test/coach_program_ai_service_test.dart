import 'package:flutter_test/flutter_test.dart';
import 'package:powerliftingapp/services/coach_program_ai_service.dart';

void main() {
  final exercises = [
    {'id': 'sq', 'name': 'Squat'},
    {'id': 'bp', 'name': 'Bench Press'},
    {'id': 'dl', 'name': 'Deadlift'},
  ];
  Map<String, dynamic> proposal() => {
    'title': 'Enfoque banca',
    'days': [
      {
        'weekday': 1,
        'lifts': [
          {
            'exercise': 'bench',
            'sets': 3,
            'reps': 5,
            'rpe': 7,
            'target_weight_kg': 80,
          },
        ],
      },
      {
        'weekday': 3,
        'lifts': [
          {
            'exercise': 'deadlift',
            'sets': 2,
            'reps': 3,
            'rpe': 7,
            'target_weight_kg': null,
          },
        ],
      },
      {
        'weekday': 5,
        'lifts': [
          {
            'exercise': 'squat',
            'sets': 2,
            'reps': 5,
            'rpe': 7,
            'target_weight_kg': 100,
          },
        ],
      },
    ],
  };

  test(
    'materializa series para tres días conservando peso sin marca como nulo',
    () {
      final days = CoachProgramAiService.draftsFromProposal(
        proposal(),
        exercises,
      );
      expect(days.keys, containsAll([1, 3, 5]));
      expect(days[1], hasLength(3));
      expect(days[1]!.first.targetWeightKg, 80);
      expect(days[3]!.first.targetWeightKg, isNull);
    },
  );
  test('rechaza días repetidos o un movimiento ausente del catálogo', () {
    final repeated = proposal();
    (repeated['days'] as List)[1]['weekday'] = 1;
    expect(
      () => CoachProgramAiService.draftsFromProposal(repeated, exercises),
      throwsFormatException,
    );
    expect(
      () => CoachProgramAiService.draftsFromProposal(
        proposal(),
        exercises.sublist(1),
      ),
      throwsFormatException,
    );
  });
}
