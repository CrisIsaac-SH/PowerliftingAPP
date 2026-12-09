import 'package:flutter/material.dart';

import '../boxing_config.dart';
import 'boxing_session_screen.dart';

/// Configuración previa: golpe, guardia e instrucciones de cámara.
class BoxingSetupScreen extends StatefulWidget {
  const BoxingSetupScreen({super.key});

  @override
  State<BoxingSetupScreen> createState() => _BoxingSetupScreenState();
}

class _BoxingSetupScreenState extends State<BoxingSetupScreen> {
  PunchType _punch = PunchType.jab;
  Stance _stance = Stance.orthodox;

  static const _instructions = <(IconData, String)>[
    (Icons.rotate_90_degrees_ccw, 'Coloca la cámara en diagonal, a unos 45° de tu frente.'),
    (Icons.height, 'Cámara fija a la altura aproximada del pecho.'),
    (Icons.accessibility_new, 'Aléjate lo suficiente para que se vea tu cuerpo completo.'),
    (Icons.wb_sunny_outlined, 'Busca buena iluminación, sin contraluz.'),
    (Icons.visibility_outlined, 'Evita objetos que tapen hombros, codos o muñecas.'),
    (Icons.front_hand_outlined, 'Al empezar, sostén la guardia quieta ~2 s para calibrar.'),
  ];

  void _start() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BoxingSessionScreen(punchType: _punch, stance: _stance),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(
          title,
          style: const TextStyle(
            color: Colors.white38,
            fontSize: 12,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _choice<T>({
    required T value,
    required T selected,
    required String label,
    String? subtitle,
    required ValueChanged<T> onSelected,
  }) {
    final isSelected = value == selected;
    return Card(
      color: isSelected ? const Color(0xFF3A1414) : const Color(0xFF2C2C2C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected ? Colors.redAccent : Colors.white12,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        onTap: () => onSelected(value),
        title: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, style: const TextStyle(color: Colors.white60, fontSize: 12)),
        trailing: Icon(
          isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
          color: isSelected ? Colors.redAccent : Colors.white38,
        ),
      ),
    );
  }

  String _punchHint(PunchType p) {
    switch (p) {
      case PunchType.jab:
        return 'Golpe recto con la mano adelantada';
      case PunchType.cross:
        return 'Golpe recto con la mano atrasada y rotación';
      case PunchType.leadHook:
        return 'Golpe curvo con la mano adelantada';
      case PunchType.rearHook:
        return 'Golpe curvo con la mano atrasada';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF333333),
      appBar: AppBar(
        title: const Text('Boxeo — Beta'),
        backgroundColor: const Color(0xFF180A0A),
        foregroundColor: Colors.white,
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ElevatedButton.icon(
            onPressed: _start,
            icon: const Icon(Icons.videocam),
            label: const Text('Abrir cámara'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withAlpha(25),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.amberAccent.withAlpha(120)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.science_outlined, color: Colors.amberAccent),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Módulo experimental de boxeo de sombra. Evalúa aspectos observables '
                    'con reglas heurísticas y una sola cámara. No sustituye a un entrenador.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          _section('TIPO DE GOLPE'),
          for (final p in PunchType.values)
            _choice<PunchType>(
              value: p,
              selected: _punch,
              label: p.label,
              subtitle: _punchHint(p),
              onSelected: (v) => setState(() => _punch = v),
            ),
          _section('GUARDIA'),
          for (final s in Stance.values)
            _choice<Stance>(
              value: s,
              selected: _stance,
              label: s.label,
              subtitle: s.description,
              onSelected: (v) => setState(() => _stance = v),
            ),
          _section('POSICIÓN DE LA CÁMARA'),
          Card(
            color: const Color(0xFF2C2C2C),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                children: [
                  for (final (icon, text) in _instructions)
                    ListTile(
                      dense: true,
                      leading: Icon(icon, color: Colors.redAccent),
                      title: Text(text, style: const TextStyle(color: Colors.white70)),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
