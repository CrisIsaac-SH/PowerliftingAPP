import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../boxing_config.dart';
import '../boxing_session_summary.dart';
import '../punch_evaluation.dart';

/// Resumen local de la sesión. Nada se sube a Supabase ni a S3.
class BoxingResultsScreen extends StatefulWidget {
  final BoxingSessionSummary summary;
  final String? videoPath;

  const BoxingResultsScreen({super.key, required this.summary, this.videoPath});

  @override
  State<BoxingResultsScreen> createState() => _BoxingResultsScreenState();
}

class _BoxingResultsScreenState extends State<BoxingResultsScreen> {
  VideoPlayerController? _video;
  bool _videoFailed = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    final path = widget.videoPath;
    if (path == null || !File(path).existsSync()) return;
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize();
      await controller.setLooping(true);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _video = controller);
    } catch (e) {
      debugPrint('Boxeo: no se pudo abrir el video: $e');
      await controller.dispose();
      if (mounted) setState(() => _videoFailed = true);
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Widget _card({required Widget child}) => Card(
        color: const Color(0xFF2C2C2C),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );

  Widget _stat(String label, String value, {Color color = Colors.white}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white70))),
            Text(value, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
      );

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
      );

  Widget _videoCard() {
    final video = _video;
    if (video == null) {
      if (widget.videoPath == null || _videoFailed) {
        return _card(
          child: const Text(
            'El video de la sesión no está disponible.',
            style: TextStyle(color: Colors.white54),
          ),
        );
      }
      return _card(
        child: const Center(child: CircularProgressIndicator(color: Colors.redAccent)),
      );
    }
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title('Video de la sesión'),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: AspectRatio(
              aspectRatio: video.value.aspectRatio == 0 ? 9 / 16 : video.value.aspectRatio,
              child: VideoPlayer(video),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(
                  video.value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                  color: Colors.redAccent,
                  size: 40,
                ),
                onPressed: () => setState(() {
                  video.value.isPlaying ? video.pause() : video.play();
                }),
              ),
            ],
          ),
          const Text(
            'El video se guarda solo en este teléfono (carpeta temporal de la app).',
            style: TextStyle(color: Colors.white38, fontSize: 11),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final percent = s.compliancePercent;
    final observations = s.frequentObservations.take(4).toList();
    final missing = s.frequentNotEvaluable.take(2).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF333333),
      appBar: AppBar(
        title: const Text('Resultados — Boxeo Beta'),
        backgroundColor: const Color(0xFF180A0A),
        foregroundColor: Colors.white,
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ElevatedButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.replay),
            label: const Text('Practicar de nuevo'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(50),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title('${s.punchType.label} · Guardia ${s.stance.label.toLowerCase()}'),
                _stat('Duración', _formatDuration(s.duration)),
                _stat('Golpes detectados', '${s.totalDetected}'),
                _stat('Cumplen los criterios evaluados', '${s.meetsCriteria}',
                    color: Colors.greenAccent),
                _stat('Con observaciones técnicas', '${s.withObservations}',
                    color: Colors.amberAccent),
                _stat('No evaluables', '${s.notEvaluable}', color: Colors.white54),
              ],
            ),
          ),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title('Cumplimiento de criterios observables'),
                Text(
                  percent == null ? '—' : '${percent.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    color: Colors.redAccent,
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  percent == null
                      ? 'No se pudo evaluar ningún criterio en esta sesión.'
                      : '${s.criteriaMet} de ${s.criteriaEvaluated} criterios evaluados. '
                          'Los criterios no evaluables no cuentan.',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Indicador experimental basado en reglas heurísticas y una sola cámara. '
                  'No es una medida definitiva de tu técnica ni sustituye a un entrenador.',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
          ),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _title('Observaciones más frecuentes'),
                if (observations.isEmpty)
                  const Text(
                    'Sin observaciones técnicas en los golpes evaluados.',
                    style: TextStyle(color: Colors.white70),
                  ),
                for (final e in observations)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: Colors.amberAccent.withAlpha(40),
                      child: Text(
                        '${e.value}',
                        style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
                      ),
                    ),
                    title: Text(
                      e.key.observationMessage(s.punchType),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                if (missing.isNotEmpty) ...[
                  const Divider(color: Colors.white12),
                  const Text(
                    'Calidad de captura',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  for (final e in missing)
                    Text(
                      '• ${e.key.notEvaluableMessage} (${e.value})',
                      style: const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                ],
              ],
            ),
          ),
          if (s.punches.isNotEmpty)
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _title('Detalle por golpe'),
                  for (final p in s.punches)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      iconColor: Colors.white54,
                      collapsedIconColor: Colors.white54,
                      title: Text(
                        'Golpe ${p.number} · ${_outcomeLabel(p.outcome)}',
                        style: TextStyle(color: _outcomeColor(p.outcome)),
                      ),
                      children: [
                        for (final c in p.criteria)
                          Row(
                            children: [
                              Icon(_statusIcon(c.status), size: 16, color: _statusColor(c.status)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  c.criterion.label,
                                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                                ),
                              ),
                              Text(
                                _statusLabel(c.status),
                                style: TextStyle(color: _statusColor(c.status), fontSize: 12),
                              ),
                            ],
                          ),
                        const SizedBox(height: 8),
                      ],
                    ),
                ],
              ),
            ),
          _videoCard(),
        ],
      ),
    );
  }

  static String _outcomeLabel(PunchOutcome o) {
    switch (o) {
      case PunchOutcome.meetsCriteria:
        return 'Cumple';
      case PunchOutcome.withObservations:
        return 'Con observaciones';
      case PunchOutcome.notEvaluable:
        return 'No evaluable';
    }
  }

  static Color _outcomeColor(PunchOutcome o) {
    switch (o) {
      case PunchOutcome.meetsCriteria:
        return Colors.greenAccent;
      case PunchOutcome.withObservations:
        return Colors.amberAccent;
      case PunchOutcome.notEvaluable:
        return Colors.white54;
    }
  }

  static String _statusLabel(CriterionStatus s) {
    switch (s) {
      case CriterionStatus.met:
        return 'Cumple';
      case CriterionStatus.observation:
        return 'Observación';
      case CriterionStatus.notEvaluable:
        return 'No evaluable';
    }
  }

  static IconData _statusIcon(CriterionStatus s) {
    switch (s) {
      case CriterionStatus.met:
        return Icons.check_circle;
      case CriterionStatus.observation:
        return Icons.error_outline;
      case CriterionStatus.notEvaluable:
        return Icons.help_outline;
    }
  }

  static Color _statusColor(CriterionStatus s) {
    switch (s) {
      case CriterionStatus.met:
        return Colors.greenAccent;
      case CriterionStatus.observation:
        return Colors.amberAccent;
      case CriterionStatus.notEvaluable:
        return Colors.white54;
    }
  }
}
