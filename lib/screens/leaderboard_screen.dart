import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/weight_unit_controller.dart';
import '../widgets/athlete_avatar.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});
  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  List<Map<String, dynamic>> _athletes = [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    try {
      final response = await Supabase.instance.client.rpc(
        'athlete_leaderboard',
      );
      if (mounted) {
        setState(
          () => _athletes = List<Map<String, dynamic>>.from(response as List),
        );
      }
    } catch (error) {
      debugPrint('Ranking: $error');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double _number(Map<String, dynamic> row, String key) =>
      (row[key] as num?)?.toDouble() ?? 0;

  @override
  Widget build(BuildContext context) {
    final units = context.watch<WeightUnitController>();
    return Scaffold(
      backgroundColor: const Color(0xFF333333),
      appBar: AppBar(
        title: const Text('Ranking de atletas'),
        backgroundColor: const Color(0xFF180A0A),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.redAccent),
            )
          : RefreshIndicator(
              color: Colors.redAccent,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const Text(
                    'Solo se cuentan marcas de series completadas. Las marcas declaradas no puntúan.',
                    style: TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 12),
                  if (_failed)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No pudimos cargar el ranking. Desliza hacia abajo para reintentar.',
                        ),
                      ),
                    ),
                  if (!_failed && _athletes.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'Aún no hay levantamientos registrados para el ranking.',
                        ),
                      ),
                    ),
                  if (!_failed)
                    for (var i = 0; i < _athletes.length; i++)
                      _card(i, _athletes[i], units),
                ],
              ),
            ),
    );
  }

  Widget _card(
    int index,
    Map<String, dynamic> row,
    WeightUnitController units,
  ) {
    String mark(String key) {
      final value = _number(row, key);
      return value > 0 ? units.format(value) : '—';
    }

    return Card(
      color: const Color(0xFF252525),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Text(
                '${index + 1}.',
                style: const TextStyle(
                  color: Colors.redAccent,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            AthleteAvatar(path: row['avatar_path']?.toString(), radius: 25),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row['full_name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text('SQ ${mark('squat_kg')}'),
                      Text('BP ${mark('bench_kg')}'),
                      Text('DL ${mark('deadlift_kg')}'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'TOTAL ${units.format(_number(row, 'total_kg'))}',
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
