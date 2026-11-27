import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:powerliftingapp/widgets/training_block_table.dart';

void main() {
  testWidgets(
    'ficha auxiliar se puede consultar en un móvil estrecho sin overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: TrainingBlockTable(
                block: {
                  'kind': 'accessory',
                  'lift': 'squat',
                  'items': List.generate(
                    5,
                    (i) => {
                      'name': 'Ejercicio auxiliar de nombre largo número $i',
                      'sets': 3,
                      'reps': 8,
                      'reps_max': 12,
                      'duration_seconds': null,
                      'rest_seconds': 90,
                      'muscles': 'Cuádriceps y glúteos',
                      'instructions': 'Controla el descenso.',
                    },
                  ),
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('Auxiliares · SQUAT'), findsOneWidget);
      expect(find.text('8–12'), findsNWidgets(5));
      expect(find.text('90 s'), findsNWidgets(5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('un bloque antiguo sin músculos ni descanso sigue visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: TrainingBlockTable(
              block: {
                'kind': 'warmup',
                'items': [
                  {
                    'name': 'Movilidad',
                    'sets': 2,
                    'reps': null,
                    'duration_seconds': 30,
                    'instructions': 'Movimiento lento.',
                  },
                ],
              },
            ),
          ),
        ),
      ),
    );
    expect(find.text('30 s'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
