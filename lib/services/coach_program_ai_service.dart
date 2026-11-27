import 'package:supabase_flutter/supabase_flutter.dart';
import 'training_service.dart';

class CoachProgramAiService {
  CoachProgramAiService({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;

  Future<Map<String, dynamic>> suggest(
    String athleteId,
    String instruction,
  ) async {
    final result = await _client.functions.invoke(
      'generate-coach-program',
      body: {'athlete_id': athleteId, 'instruction': instruction.trim()},
    );
    final data = result.data;
    if (data is! Map ||
        data['title'] is! String ||
        data['days'] is! List ||
        (data['days'] as List).length != 3) {
      throw const FormatException('La propuesta no contiene tres días válidos');
    }
    return Map<String, dynamic>.from(data);
  }

  Future<void> assign({
    required String athleteId,
    required String instruction,
    required Map<String, dynamic> proposal,
  }) async {
    final coachId = _client.auth.currentUser?.id;
    if (coachId == null) throw Exception('Inicia sesión nuevamente');
    final service = TrainingService(client: _client);
    final exercises = await service.fetchExercises();
    final days = draftsFromProposal(proposal, exercises);
    final today = TrainingService.dateOnly(DateTime.now());
    final start = today.add(
      Duration(days: (DateTime.monday - today.weekday + 7) % 7),
    );
    final end = start.add(const Duration(days: 27));
    await service.createProgram(
      coachId: coachId,
      athleteId: athleteId,
      name: proposal['title'].toString(),
      start: start,
      end: end,
      days: days,
      coachNotes: instruction.trim(),
    );
  }

  static Map<int, List<PlannedSetDraft>> draftsFromProposal(
    Map<String, dynamic> proposal,
    List<Map<String, dynamic>> exercises,
  ) {
    if (proposal['days'] is! List ||
        proposal['title'] is! String ||
        (proposal['title'] as String).trim().isEmpty) {
      throw const FormatException('Propuesta incompleta');
    }
    final days = <int, List<PlannedSetDraft>>{};
    for (final raw in proposal['days'] as List) {
      if (raw is! Map ||
          raw['weekday'] is! int ||
          raw['lifts'] is! List ||
          ![1, 3, 5].contains(raw['weekday']) ||
          days.containsKey(raw['weekday'])) {
        throw const FormatException('Día propuesto inválido');
      }
      final drafts = <PlannedSetDraft>[];
      for (final lift in raw['lifts'] as List) {
        if (lift is! Map ||
            !['squat', 'bench', 'deadlift'].contains(lift['exercise']) ||
            lift['sets'] is! int ||
            lift['sets'] < 2 ||
            lift['sets'] > 4 ||
            lift['reps'] is! int ||
            lift['reps'] < 2 ||
            lift['reps'] > 8 ||
            lift['rpe'] is! num ||
            lift['rpe'] < 6 ||
            lift['rpe'] > 8) {
          throw const FormatException('Prescripción inválida');
        }
        String? id;
        for (final exercise in exercises) {
          if (TrainingService.liftKey('${exercise['name']}') ==
              lift['exercise']) {
            id = exercise['id'].toString();
            break;
          }
        }
        if (id == null) {
          throw FormatException('Falta ${lift['exercise']} en exercises');
        }
        final weight = (lift['target_weight_kg'] as num?)?.toDouble();
        if (weight != null && (weight <= 0 || !weight.isFinite)) {
          throw const FormatException('Peso inválido');
        }
        for (var n = 0; n < lift['sets']; n++) {
          drafts.add(
            PlannedSetDraft(
              exerciseId: id,
              targetWeightKg: weight,
              targetReps: lift['reps'],
              targetRpe: (lift['rpe'] as num).toDouble(),
            ),
          );
        }
      }
      days[raw['weekday'] as int] = drafts;
    }
    if (days.length != 3) {
      throw const FormatException('La propuesta necesita tres días');
    }
    return days;
  }
}
