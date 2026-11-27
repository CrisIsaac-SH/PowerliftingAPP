import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/foundation.dart';
import '../utils/main_lift_prescription.dart';
import 'training_service.dart';

class TrainingAgendaService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<MainLiftPrescription?> suggestion(String lift, DateTime date) async {
    final user = _client.auth.currentUser!;
    final rows = <Map<String, dynamic>>[];
    // Paginar evita que el límite de PostgREST oculte las mejores marcas.
    for (var offset = 0; ; offset += 500) {
      final page = await _client
          .from('sets')
          .select(
            'id, weight, reps, rpe, status, exercises!inner(name), workouts!inner(user_id, date)',
          )
          .eq('workouts.user_id', user.id)
          .lte('workouts.date', TrainingService.ymd(date))
          .eq('status', 'completed')
          .order('id')
          .range(offset, offset + 499);
      rows.addAll(
        List<Map<String, dynamic>>.from(page).where(
          (row) =>
              TrainingService.liftKey('${row['exercises']?['name']}') == lift,
        ),
      );
      if (page.length < 500) break;
    }
    final recent = rows.where((row) {
      final dateText = row['workouts']?['date']?.toString();
      final performed = dateText == null ? null : DateTime.tryParse(dateText);
      return performed != null &&
          !performed.isBefore(date.subtract(const Duration(days: 90)));
    }).toList();
    final result =
        MainLiftPrescription.fromHistory(recent) ??
        MainLiftPrescription.fromHistory(rows);
    final assessment = await _client
        .from('athlete_assessments')
        .select()
        .eq('athlete_id', user.id)
        .maybeSingle();
    if (assessment == null) {
      return result; // Usuarios existentes: comportamiento conservado.
    }
    if (assessment['has_powerlifting_experience'] != true) {
      return MainLiftPrescription.beginnerProgress(
        rows.map((row) => {...row, 'date': row['workouts']?['date']}).toList(),
      );
    }
    if (result != null) return result;
    final key = switch (lift) {
      'bench' => 'declared_bp_kg',
      'deadlift' => 'declared_dl_kg',
      _ => 'declared_sq_kg',
    };
    final max = (assessment[key] as num?)?.toDouble() ?? 0;
    return max > 0 ? MainLiftPrescription.fromDeclared(max) : null;
  }

  Future<String> addMainLift(
    String lift,
    MainLiftPrescription proposal,
    DateTime date,
  ) async {
    final service = TrainingService();
    final exercises = await service.fetchExercises();
    final id = service.exerciseIdFor(exercises, lift);
    if (id == null) throw Exception('El movimiento no existe en exercises');
    final workout = await service.createWorkout(
      userId: _client.auth.currentUser!.id,
      date: date,
      origin: 'manual',
      status: 'planned',
    );
    final workoutId = workout['id'].toString();
    try {
      await _client.from('sets').insert([
        for (var n = 0; n < proposal.sets; n++)
          {
            'workout_id': workoutId,
            'exercise_id': id,
            'status': 'planned',
            'target_weight': proposal.weightKg,
            'target_reps': proposal.reps,
            'target_rpe': 7,
            'weight': proposal.weightKg,
            'reps': proposal.reps,
            'rpe': 7,
          },
      ]);
    } catch (_) {
      await _client.from('workouts').delete().eq('id', workoutId);
      rethrow;
    }
    return workoutId;
  }

  Future<List<Map<String, dynamic>>> mobilityOn(DateTime date) async {
    final rows = await _client
        .from('mobility_blocks')
        .select()
        .eq('athlete_id', _client.auth.currentUser!.id)
        .eq('date', TrainingService.ymd(date))
        .order('created_at');
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<Map<String, dynamic>> generateMobility(
    String kind,
    String lift, {
    List<String> equipment = const ['bodyweight'],
    required int soreness,
  }) async {
    late final FunctionResponse result;
    try {
      result = await _client.functions.invoke(
        'generate-mobility-block',
        body: {
          'kind': kind,
          'lift': lift,
          'equipment': equipment,
          'soreness': soreness,
        },
      );
    } on FunctionException catch (error) {
      // Incluye request_id en consola, nunca en el mensaje para el atleta.
      debugPrint(
        'generate-mobility-block: status=${error.status}, details=${error.details}',
      );
      rethrow;
    }
    final data = result.data;
    if (data is Map) {
      debugPrint(
        'generate-mobility-block: request_id=${data['request_id']}, version=${data['version']}',
      );
    }
    if (data is! Map ||
        data['items'] is! List ||
        data['title'] is! String ||
        (kind == 'accessory' &&
            (data['kind'] != kind ||
                data['lift'] != lift ||
                (data['items'] as List).length < 5))) {
      throw Exception('Respuesta de movilidad inválida');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<void> saveMobility(
    String kind,
    Map<String, dynamic> proposal,
    DateTime date,
  ) async {
    await _client.from('mobility_blocks').insert({
      'athlete_id': _client.auth.currentUser!.id,
      'date': TrainingService.ymd(date),
      'kind': kind,
      if (proposal['lift'] != null) 'lift': proposal['lift'],
      if (proposal['soreness'] is int) 'soreness': proposal['soreness'],
      'title': proposal['title'],
      'items': proposal['items'],
    });
  }

  Future<void> completeMobility(String id) async {
    await _client
        .from('mobility_blocks')
        .update({'completed': true})
        .eq('id', id);
  }
}
