import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/weight_unit_controller.dart';
import 'app_shell.dart';

class AthleteOnboardingScreen extends StatefulWidget {
  const AthleteOnboardingScreen({super.key});
  @override
  State<AthleteOnboardingScreen> createState() =>
      _AthleteOnboardingScreenState();
}

class _AthleteOnboardingScreenState extends State<AthleteOnboardingScreen> {
  bool? _experienced;
  double _sedentary = 3;
  bool? _exercised;
  bool? _weights;
  int _days = 3;
  bool? _equipment;
  final _sq = TextEditingController();
  final _bp = TextEditingController();
  final _dl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _sq.dispose();
    _bp.dispose();
    _dl.dispose();
    super.dispose();
  }

  Widget _yesNo(String question, bool? value, ValueChanged<bool> change) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(question, style: const TextStyle(fontSize: 16)),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Sí'),
                selected: value == true,
                onSelected: (_) => setState(() => change(true)),
              ),
              ChoiceChip(
                label: const Text('No'),
                selected: value == false,
                onSelected: (_) => setState(() => change(false)),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      );

  Future<void> _save() async {
    if (_experienced == null ||
        (_experienced == false &&
            (_exercised == null || _weights == null || _equipment == null))) {
      _notice('Responde todas las preguntas para continuar.');
      return;
    }
    final units = context.read<WeightUnitController>();
    final values = [
      _sq,
      _bp,
      _dl,
    ].map((c) => double.tryParse(c.text.trim())).toList();
    if (_experienced == true &&
        values.any((v) => v == null || v <= 0 || !v.isFinite)) {
      _notice('Registra tus tres marcas con valores mayores que cero.');
      return;
    }
    setState(() => _saving = true);
    try {
      final client = Supabase.instance.client;
      final userId = client.auth.currentUser!.id;
      await client.from('athlete_assessments').upsert({
        'athlete_id': userId,
        'has_powerlifting_experience': _experienced,
        if (_experienced == true) ...{
          'declared_sq_kg': units.toKg(values[0]!),
          'declared_bp_kg': units.toKg(values[1]!),
          'declared_dl_kg': units.toKg(values[2]!),
        } else ...{
          'sedentary_level': _sedentary.round(),
          'exercised_before': _exercised,
          'familiar_with_weights': _weights,
          'days_per_week': _days,
          'has_equipment': _equipment,
        },
      });
      await client
          .from('profiles')
          .update({'onboarding_required': false})
          .eq('id', userId);
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const AppShell(isCoach: false)),
        (_) => false,
      );
    } catch (error) {
      debugPrint('Onboarding: $error');
      _notice('No pudimos guardar tus respuestas. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _notice(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final units = context.watch<WeightUnitController>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tu punto de partida'),
        backgroundColor: const Color(0xFF180A0A),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Estas respuestas nos ayudan a adaptar tus primeras sugerencias. Podrás ajustar cualquier carga antes de entrenar.',
          ),
          const SizedBox(height: 24),
          _yesNo(
            '¿Has practicado powerlifting?',
            _experienced,
            (v) => _experienced = v,
          ),
          if (_experienced == true) ...[
            Text(
              'Indica tus 1RM conocidos (${units.suffix}). Quedarán como marcas declaradas, no como entrenamientos realizados.',
            ),
            for (final entry in [
              ('Squat', _sq),
              ('Bench', _bp),
              ('Deadlift', _dl),
            ])
              TextField(
                controller: entry.$2,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: '${entry.$1} 1RM (${units.suffix})',
                ),
              ),
          ],
          if (_experienced == false) ...[
            Text(
              '¿Qué tan sedentario es tu día a día? ${_sedentary.round()} de 5',
            ),
            Slider(
              value: _sedentary,
              min: 1,
              max: 5,
              divisions: 4,
              label: '${_sedentary.round()}',
              onChanged: (v) => setState(() => _sedentary = v),
            ),
            _yesNo(
              '¿Has realizado ejercicio con regularidad antes?',
              _exercised,
              (v) => _exercised = v,
            ),
            _yesNo(
              '¿Estás familiarizado con el uso de pesas?',
              _weights,
              (v) => _weights = v,
            ),
            Text('¿Cuántos días a la semana puedes entrenar? $_days'),
            Slider(
              value: _days.toDouble(),
              min: 1,
              max: 7,
              divisions: 6,
              label: '$_days',
              onChanged: (v) => setState(() => _days = v.round()),
            ),
            _yesNo(
              '¿Tienes acceso a equipo de pesas?',
              _equipment,
              (v) => _equipment = v,
            ),
            const Text(
              'Si aún no conoces tus marcas, empezarás sin peso obligatorio. Registra una serie cómoda para obtener una sugerencia basada en tus resultados.',
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Guardando...' : 'Continuar'),
          ),
        ],
      ),
    );
  }
}
