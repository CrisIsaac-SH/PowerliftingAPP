import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/coach_program_ai_service.dart';
import '../services/weight_unit_controller.dart';

class CoachPlanWorkoutScreen extends StatefulWidget {
  final String athleteId;
  final String athleteName;
  const CoachPlanWorkoutScreen({
    super.key,
    required this.athleteId,
    required this.athleteName,
  });
  @override
  State<CoachPlanWorkoutScreen> createState() => _CoachPlanWorkoutScreenState();
}

class _CoachPlanWorkoutScreenState extends State<CoachPlanWorkoutScreen> {
  final _promptController = TextEditingController();
  final _service = CoachProgramAiService();
  Map<String, dynamic>? _proposal;
  bool _busy = false;

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _generate() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_promptController.text.trim().length < 3 ||
        _promptController.text.trim().length > 500) {
      _notice('Describe el objetivo en 3 a 500 caracteres.');
      return;
    }
    setState(() {
      _busy = true;
      _proposal = null;
    });
    try {
      final result = await _service.suggest(
        widget.athleteId,
        _promptController.text,
      );
      if (mounted) setState(() => _proposal = result);
    } catch (error) {
      debugPrint('Plan coach IA: $error');
      _notice('No pudimos generar el bloque. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _assign() async {
    final proposal = _proposal;
    if (proposal == null) return;
    setState(() => _busy = true);
    try {
      await _service.assign(
        athleteId: widget.athleteId,
        instruction: _promptController.text,
        proposal: proposal,
      );
      if (!mounted) return;
      _notice('Bloque asignado al atleta');
      Navigator.pop(context, true);
    } catch (error) {
      debugPrint('Asignación coach: $error');
      _notice(
        'No pudimos asignar el bloque. Revisa tus permisos e inténtalo de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final units = context.watch<WeightUnitController>();
    return Scaffold(
      backgroundColor: const Color(0xFF333333),
      appBar: AppBar(
        title: Text('Plan para ${widget.athleteName}'),
        backgroundColor: const Color(0xFF180A0A),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Asistente de Planificación IA',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Describe el objetivo. Se propondrán tres días semanales durante cuatro semanas. Revisa el plan antes de asignarlo.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _promptController,
            maxLines: 4,
            maxLength: 500,
            onChanged: (_) {
              if (_proposal != null) setState(() => _proposal = null);
            },
            decoration: const InputDecoration(
              hintText: 'Ejemplo: mejorar press banca',
              filled: true,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _generate,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Generar propuesta'),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_proposal != null) ...[
            const SizedBox(height: 20),
            Text(
              '${_proposal!['title']}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Text(
              'Lunes, miércoles y viernes · 4 semanas · pesos en blanco si no hay marcas realizadas',
            ),
            for (final raw in _proposal!['days'] as List)
              if (raw is Map)
                Card(
                  color: const Color(0xFF252525),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          switch (raw['weekday']) {
                            1 => 'Lunes',
                            3 => 'Miércoles',
                            _ => 'Viernes',
                          },
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text('${raw['focus']}'),
                        const SizedBox(height: 8),
                        for (final lift in raw['lifts'] as List)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${lift['exercise']}'.toUpperCase()),
                            subtitle: Text(
                              '${lift['sets']} × ${lift['reps']} · RPE ${lift['rpe']}',
                            ),
                            trailing: Text(
                              lift['target_weight_kg'] is num
                                  ? units.format(
                                      (lift['target_weight_kg'] as num)
                                          .toDouble(),
                                    )
                                  : 'A definir',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy ? null : _assign,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              child: const Text('Asignar al atleta'),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _proposal = null),
              child: const Text('Descartar propuesta'),
            ),
          ],
        ],
      ),
    );
  }
}
