import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/training_service.dart';
import '../services/weight_unit_controller.dart';
import 'workout_composer_screen.dart';
import 'workout_detail_screen.dart';

class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({super.key});
  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  final _service = TrainingService();
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _workouts = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    if (mounted) setState(() => _loading = true);
    try {
      final programs = await _service.programsFor(userId);
      final workouts = await Supabase.instance.client
          .from('workouts')
          .select(
            'id, date, status, origin, program_id, day_label, sets(id, status, target_weight, target_reps, target_rpe, weight, reps, exercises(name))',
          )
          .eq('user_id', userId)
          .order('date', ascending: false);
      if (mounted) {
        setState(() {
          _programs = programs;
          _workouts = List<Map<String, dynamic>>.from(workouts);
          _error = null;
        });
      }
    } catch (error) {
      debugPrint('Mis entrenamientos: $error');
      if (mounted) {
        setState(
          () => _error =
              'No pudimos cargar tus entrenamientos. Desliza para reintentar.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(
    String id, {
    bool completed = false,
    String date = '',
  }) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => completed
            ? WorkoutDetailScreen(workoutId: id, date: date)
            : WorkoutComposerScreen(workoutId: id),
      ),
    );
    await _load();
  }

  Widget _session(Map<String, dynamic> workout, WeightUnitController units) {
    final sets = List<Map<String, dynamic>>.from(workout['sets'] ?? []);
    final date = workout['date']?.toString() ?? 'Sin fecha';
    final completed = workout['status'] == 'completed';
    return Card(
      color: const Color(0xFF252525),
      child: ListTile(
        title: Text(
          '${workout['day_label'] ?? date} · $date',
          style: const TextStyle(color: Colors.white),
        ),
        subtitle: Text(
          sets.isEmpty
              ? 'Aún no hay series'
              : sets
                    .map(
                      (set) =>
                          '${set['exercises']?['name'] ?? 'Ejercicio'} · ${set['target_weight'] == null ? 'Peso a definir' : units.formatStored(set['target_weight'])} × ${set['target_reps'] ?? set['reps'] ?? '—'} ${set['status'] == 'completed' ? '✓' : ''}',
                    )
                    .join('\n'),
          style: const TextStyle(color: Colors.white70),
        ),
        trailing: Icon(
          completed ? Icons.check_circle : Icons.chevron_right,
          color: Colors.redAccent,
        ),
        onTap: () =>
            _open('${workout['id']}', completed: completed, date: date),
      ),
    );
  }

  Widget _coachPlans(WeightUnitController units) {
    final legacy = _workouts
        .where((w) => w['origin'] == 'coach' && w['program_id'] == null)
        .toList();
    if (_programs.isEmpty && legacy.isEmpty) {
      return const Center(child: Text('Tu coach aún no ha asignado un plan.'));
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: Colors.redAccent,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          for (final program in _programs)
            Card(
              color: const Color(0xFF252525),
              child: ExpansionTile(
                title: Text(
                  '${program['name']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${program['start_date']} – ${program['end_date']} · ${program['status']}',
                ),
                children: [
                  if ((program['coach_notes']?.toString() ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text('Objetivo: ${program['coach_notes']}'),
                    ),
                  for (final workout in _workouts.where(
                    (w) => '${w['program_id']}' == '${program['id']}',
                  ))
                    _session(workout, units),
                ],
              ),
            ),
          for (final workout in legacy) _session(workout, units),
        ],
      ),
    );
  }

  Widget _history(WeightUnitController units) {
    final done = _workouts.where((w) => w['status'] == 'completed').toList();
    if (done.isEmpty) {
      return const Center(
        child: Text('Todavía no hay entrenamientos completados.'),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      color: Colors.redAccent,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [for (final workout in done) _session(workout, units)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<WeightUnitController>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFF333333),
        appBar: AppBar(
          title: const Text('Entrenamientos'),
          backgroundColor: const Color(0xFF180A0A),
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.assignment), text: 'Plan del Coach'),
              Tab(icon: Icon(Icons.history), text: 'Historial'),
            ],
          ),
        ),
        body: _loading
            ? const Center(
                child: CircularProgressIndicator(color: Colors.redAccent),
              )
            : _error != null
            ? Center(child: Text(_error!))
            : TabBarView(children: [_coachPlans(units), _history(units)]),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: Colors.redAccent,
          foregroundColor: Colors.white,
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const WorkoutComposerScreen()),
            );
            await _load();
          },
          icon: const Icon(Icons.add),
          label: const Text('Entrenamiento Libre'),
        ),
      ),
    );
  }
}
