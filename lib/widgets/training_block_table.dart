import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Ficha legible y ampliable: la IA aporta datos; Flutter dibuja la tabla.
/// Compatible con los bloques antiguos que no tenían descanso ni músculos.
class TrainingBlockTable extends StatelessWidget {
  final Map<String, dynamic> block;
  const TrainingBlockTable({super.key, required this.block});

  @override
  Widget build(BuildContext context) {
    final items = (block['items'] as List).whereType<Map>().toList();
    final lift = block['lift']?.toString().toUpperCase();
    final kind = switch (block['kind']) {
      'accessory' => 'Auxiliares',
      'warmup' => 'Calentamiento',
      'stretching' => 'Estiramiento',
      _ => 'Ejercicios',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.redAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lift == null ? kind : '$kind · $lift',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text('${items.length} ejercicios · Propuesta con IA'),
              if (block['soreness'] is num)
                Text('Dolor muscular informado: ${block['soreness']}/5'),
              if (block['kind'] == 'accessory')
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Elige una carga que te permita completar el intervalo con buena técnica. Las marcas del movimiento principal no determinan el peso de sus auxiliares.',
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              if (constraints.maxWidth < 560)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Desliza la tabla para ver todos los datos →',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: math.max(560, constraints.maxWidth),
                  child: Table(
                    columnWidths: const {
                      0: FlexColumnWidth(3.4),
                      1: FlexColumnWidth(1),
                      2: FlexColumnWidth(1.5),
                      3: FlexColumnWidth(1.4),
                    },
                    border: TableBorder.all(
                      color: Theme.of(context).dividerColor,
                    ),
                    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                    children: [
                      TableRow(
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.18),
                        ),
                        children: [
                          for (final title in [
                            'Ejercicio / músculos',
                            'Series',
                            'Reps / tiempo',
                            'Descanso',
                          ])
                            _cell(title, bold: true),
                        ],
                      ),
                      for (var i = 0; i < items.length; i++)
                        TableRow(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${i + 1}. ${items[i]['name']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  if (items[i]['muscles'] != null)
                                    Text(
                                      '${items[i]['muscles']}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                ],
                              ),
                            ),
                            _cell('${items[i]['sets']}'),
                            _cell(_dose(items[i])),
                            _cell(
                              items[i]['rest_seconds'] == null
                                  ? '—'
                                  : '${items[i]['rest_seconds']} s',
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Cómo realizar los ejercicios',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        for (var i = 0; i < items.length; i++)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            iconColor: Colors.redAccent,
            collapsedIconColor: Colors.redAccent,
            leading: CircleAvatar(
              radius: 14,
              backgroundColor: Colors.redAccent.withValues(alpha: 0.18),
              foregroundColor: Colors.redAccent,
              child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
            ),
            title: Text('${items[i]['name']}'),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('${items[i]['instructions']}'),
                ),
              ),
            ],
          ),
      ],
    );
  }

  static Widget _cell(String value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.all(10),
    child: Text(
      value,
      style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal),
    ),
  );

  static String _dose(Map item) {
    if (item['duration_seconds'] != null) {
      return '${item['duration_seconds']} s';
    }
    final min = item['reps'];
    final max = item['reps_max'];
    return max != null && max != min ? '$min–$max' : '${min ?? '—'}';
  }
}
