import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/training_agenda_service.dart';
import '../services/training_service.dart';
import '../services/weight_unit_controller.dart';
import '../utils/training_error_message.dart';
import '../widgets/training_block_table.dart';
import 'record_set_screen.dart';
import 'workout_composer_screen.dart';

class TrainHubScreen extends StatefulWidget {
  final bool isActive;
  const TrainHubScreen({super.key, this.isActive = true});

  @override
  State<TrainHubScreen> createState() => _TrainHubScreenState();
}

class _TrainHubScreenState extends State<TrainHubScreen> {
  final _service = TrainingService();
  final _agenda = TrainingAgendaService();
  bool _busy = false;
  bool _loading = true;
  String? _error;
  String? _mobilityError;
  List<Map<String, dynamic>> _today = [];
  List<Map<String, dynamic>> _mobility = [];

  @override
  void initState() {
    super.initState();
    _loadToday();
  }

  @override
  void didUpdateWidget(covariant TrainHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) _loadToday();
  }

  void _showError(Object error, TrainingOperation operation) {
    debugPrint('TrainHub [$operation]: $error');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(trainingErrorMessage(error, operation)),
        backgroundColor: Colors.redAccent,
      ),
    );
  }

  Future<void> _loadToday() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      if (mounted) {
        setState(() {
          _error = 'Inicia sesión para ver tu agenda';
          _loading = false;
        });
      }
      return;
    }
    try {
      final date = DateTime.now();
      final rows = await _service.findWorkoutsOn(userId, date);
      for (final row in rows) {
        row['agenda_sets'] = await _service.setsOf(row['id'].toString());
      }
      rows.sort(
        (a, b) => (a['origin'] == 'coach' ? 0 : 1).compareTo(
          b['origin'] == 'coach' ? 0 : 1,
        ),
      );
      List<Map<String, dynamic>> mobility = [];
      String? mobilityError;
      try {
        mobility = await _agenda.mobilityOn(date);
      } catch (e) {
        debugPrint('TrainHub [load mobility]: $e');
        mobilityError = trainingErrorMessage(e, TrainingOperation.load);
      }
      if (mounted) {
        setState(() {
          _today = rows;
          _mobility = mobility;
          _mobilityError = mobilityError;
          _error = null;
        });
      }
    } catch (e) {
      debugPrint('TrainHub [load agenda]: $e');
      if (mounted) {
        setState(
          () => _error = trainingErrorMessage(e, TrainingOperation.load),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openComposer(String id) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => WorkoutComposerScreen(workoutId: id)),
    );
    await _loadToday();
  }

  Future<String?> _chooseLift() => showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Elige el movimiento')),
          for (final lift in ['squat', 'bench', 'deadlift'])
            ListTile(
              leading: const Icon(Icons.fitness_center),
              title: Text(TrainingService.labelForLift(lift)),
              onTap: () => Navigator.pop(ctx, lift),
            ),
        ],
      ),
    ),
  );

  Future<void> _record() async {
    final lift = await _chooseLift();
    if (lift == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecordSetScreen(
          initialExercise: TrainingService.labelForLift(lift),
          returnAfterSave: true,
        ),
      ),
    );
    await _loadToday();
  }

  Future<void> _add() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Agregar a tu entrenamiento')),
            for (final option in const [
              ('warmup', 'Calentamiento con IA', Icons.wb_sunny_outlined),
              ('main', 'Ejercicio principal', Icons.fitness_center),
              (
                'accessory',
                'Auxiliares con IA · 5–6 ejercicios',
                Icons.view_list_outlined,
              ),
              ('stretching', 'Estiramiento con IA', Icons.accessibility_new),
            ])
              ListTile(
                leading: Icon(option.$3),
                title: Text(option.$2),
                onTap: () => Navigator.pop(ctx, option.$1),
              ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    final lift = await _chooseLift();
    if (lift == null || !mounted) return;
    final equipment = kind == 'accessory'
        ? await _chooseEquipment()
        : <String>['bodyweight'];
    if (equipment == null || !mounted) return;
    final soreness = kind == 'main' ? null : await _askSoreness();
    if (kind != 'main' && (soreness == null || !mounted)) return;
    setState(() => _busy = true);
    final date = DateTime.now();
    var operation = TrainingOperation.generate;
    try {
      if (kind == 'main') {
        final proposal = await _agenda.suggestion(lift, date);
        if (!mounted) return;
        if (proposal == null) {
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Sin marcas suficientes'),
              content: const Text(
                'Registra una serie completada de 1 a 10 repeticiones de este movimiento. No inventaremos una carga sin historial.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Entendido'),
                ),
              ],
            ),
          );
          return;
        }
        final units = context.read<WeightUnitController>();
        final accepted = await _confirm(
          'Propuesta ${TrainingService.labelForLift(lift)}',
          Text(
            '${proposal.estimatedMaxKg > 0 ? 'Referencia 1RM: ${units.format(proposal.estimatedMaxKg)}\n' : ''}'
            '${proposal.sets} series × ${proposal.reps} repeticiones\n'
            '${proposal.weightKg > 0 ? 'Rango: ${units.format(proposal.minWeightKg)} – ${units.format(proposal.maxWeightKg)}\nCarga inicial sugerida: ${units.format(proposal.weightKg)}\n' : 'Carga: a elegir al registrar tu primera serie.\n'}'
            '${proposal.explanation}\nPuedes ajustar la carga al registrar cada serie.',
          ),
        );
        if (accepted && mounted) {
          operation = TrainingOperation.save;
          await _agenda.addMainLift(lift, proposal, date);
          await _loadToday();
        }
      } else {
        final proposal = await _agenda.generateMobility(
          kind,
          lift,
          equipment: equipment,
          soreness: soreness!,
        );
        if (!mounted) return;
        final accepted = await _reviewBlock(proposal, 'Agregar a hoy');
        if (accepted && mounted) {
          operation = TrainingOperation.save;
          await _agenda.saveMobility(kind, proposal, date);
          await _loadToday();
        }
      }
    } catch (e) {
      _showError(e, operation);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, Widget content) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: content),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Agregar a hoy'),
            ),
          ],
        ),
      ) ??
      false;

  Future<int?> _askSoreness() async {
    var value = 2;
    return showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Antes de preparar tus ejercicios',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text('¿Cuánto dolor muscular sientes hoy? $value de 5'),
                Slider(
                  value: value.toDouble(),
                  min: 1,
                  max: 5,
                  divisions: 4,
                  label: '$value',
                  onChanged: (v) => update(() => value = v.round()),
                ),
                const Text(
                  '1: poco o nada · 5: mucho. Si el dolor es intenso o agudo, detén el ejercicio y consulta a un profesional.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, value),
                  child: const Text('Continuar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<List<String>?> _chooseEquipment() {
    final selected = <String>{'bodyweight'};
    return showModalBottomSheet<List<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '¿Qué equipo tienes disponible?',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in const [
                      ('bodyweight', 'Sin material'),
                      ('dumbbells', 'Mancuernas'),
                      ('barbell', 'Barra'),
                      ('bench', 'Banco'),
                      ('band', 'Bandas'),
                      ('cable', 'Polea'),
                      ('machine', 'Máquinas'),
                    ])
                      FilterChip(
                        label: Text(option.$2),
                        selected: selected.contains(option.$1),
                        onSelected: option.$1 == 'bodyweight'
                            ? null
                            : (value) => update(() {
                                if (value) {
                                  selected.add(option.$1);
                                } else {
                                  selected.remove(option.$1);
                                }
                              }),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, selected.toList()),
                  child: const Text('Generar auxiliares'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _reviewBlock(Map<String, dynamic> block, String? action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(
            width: 720,
            height: MediaQuery.sizeOf(ctx).height * 0.85,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    '${block['title']}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: TrainingBlockTable(block: block),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cerrar'),
                      ),
                      if (action != null)
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(action),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ) ??
      false;

  Future<void> _openMobility(Map<String, dynamic> block) async {
    final done = block['completed'] == true;
    final complete = await _reviewBlock(
      block,
      done ? null : 'Marcar completado',
    );
    if (complete == true) {
      try {
        await _agenda.completeMobility('${block['id']}');
        await _loadToday();
      } catch (e) {
        _showError(e, TrainingOperation.complete);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<WeightUnitController>();
    return Scaffold(
      backgroundColor: const Color(0xFF333333),
      appBar: AppBar(
        title: const Text('Entrenamiento de hoy'),
        backgroundColor: const Color(0xFF180A0A),
        foregroundColor: Colors.white,
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _record,
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Grabar levantamiento'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FloatingActionButton(
                heroTag: 'agenda_add',
                onPressed: _busy ? null : _add,
                tooltip: 'Agregar entrenamiento',
                backgroundColor: const Color(0xFF180A0A),
                foregroundColor: Colors.red,
                child: const Icon(Icons.add, color: Colors.red),
              ),
            ],
          ),
        ),
      ),
      body: _loading || _busy
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              color: Colors.redAccent,
              onRefresh: _loadToday,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'HOY',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  if (_error != null) _availabilityNotice(_error!),
                  if (_error == null && _today.isEmpty && _mobility.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No tienes entrenamientos programados para hoy.\nPulsa + para agregar un movimiento principal, auxiliares, calentamiento o estiramiento.',
                        ),
                      ),
                    ),
                  for (final workout in _today)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          workout['origin'] == 'coach'
                              ? Icons.assignment_ind
                              : Icons.fitness_center,
                        ),
                        title: Text(
                          workout['origin'] == 'coach'
                              ? 'Programado por tu coach'
                              : 'Tu entrenamiento',
                        ),
                        subtitle: Text(
                          [
                            switch (workout['status']) {
                              'completed' => 'Completado',
                              'skipped' => 'Omitido',
                              'planned' => 'Programado',
                              _ => 'En curso',
                            },
                            for (final set in workout['agenda_sets'] as List)
                              '${set['exercises']?['name']} · ${units.formatStored(set['target_weight'] ?? set['weight'])} × ${set['target_reps'] ?? set['reps'] ?? '-'}${set['status'] == 'completed' ? ' ✓' : ''}',
                          ].join('\n'),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _openComposer('${workout['id']}'),
                      ),
                    ),
                  for (final block in _mobility)
                    Card(
                      child: ListTile(
                        leading: Icon(switch (block['kind']) {
                          'warmup' => Icons.wb_sunny_outlined,
                          'accessory' => Icons.view_list_outlined,
                          _ => Icons.accessibility_new,
                        }),
                        title: Text('${block['title']}'),
                        subtitle: Text(
                          block['completed'] == true
                              ? 'Completado'
                              : 'Generado con IA · Ver ejercicios',
                        ),
                        trailing: Icon(
                          block['completed'] == true
                              ? Icons.check_circle
                              : Icons.chevron_right,
                        ),
                        onTap: () => _openMobility(block),
                      ),
                    ),
                  if (_mobilityError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: _availabilityNotice(_mobilityError!),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _availabilityNotice(String message) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.info_outline, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tus ejercicios',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(message),
          TextButton.icon(
            onPressed: _busy ? null : _loadToday,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}
