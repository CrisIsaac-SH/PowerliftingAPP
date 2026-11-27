import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:powerliftingapp/utils/training_error_message.dart';

void main() {
  test(
    'tabla faltante y función no desplegada dan el mismo aviso no técnico',
    () {
      final db = trainingErrorMessage(
        const PostgrestException(
          message: 'public.mobility_blocks schema cache',
          code: 'PGRST205',
        ),
        TrainingOperation.load,
      );
      final function = trainingErrorMessage(
        FunctionException(status: 404, details: {'code': 'NOT_FOUND'}),
        TrainingOperation.generate,
      );
      expect(db, function);
      expect(db, contains('ejercicios principales'));
      expect(db, isNot(contains('mobility_blocks')));
      expect(db, isNot(contains('PGRST205')));
    },
  );
  test('sesión, red y espera tienen instrucciones específicas', () {
    expect(
      trainingErrorMessage(
        FunctionException(status: 401),
        TrainingOperation.generate,
      ),
      contains('sesión'),
    );
    expect(
      trainingErrorMessage(
        Exception('ClientException with SocketException: Failed host lookup'),
        TrainingOperation.load,
      ),
      contains('Revisa tu conexión'),
    );
    expect(
      trainingErrorMessage(
        TimeoutException('host secreto'),
        TrainingOperation.generate,
      ),
      contains('tardando'),
    );
  });
  test(
    'error inesperado nunca filtra el detalle y distingue guardar de generar',
    () {
      final error = Exception('SQL SELECT secret debug info');
      expect(
        trainingErrorMessage(error, TrainingOperation.save),
        contains('guardar'),
      );
      expect(
        trainingErrorMessage(error, TrainingOperation.generate),
        contains('preparar'),
      );
      expect(
        trainingErrorMessage(error, TrainingOperation.save),
        isNot(contains('SQL')),
      );
    },
  );
}
