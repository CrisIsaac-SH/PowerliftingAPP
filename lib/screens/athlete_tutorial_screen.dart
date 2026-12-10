import 'package:flutter/material.dart';

class AthleteTutorialScreen extends StatefulWidget {
  final Future<void> Function() onComplete;

  const AthleteTutorialScreen({super.key, required this.onComplete});

  @override
  State<AthleteTutorialScreen> createState() => _AthleteTutorialScreenState();
}

class _AthleteTutorialScreenState extends State<AthleteTutorialScreen> {
  final _controller = PageController();
  int _page = 0;
  bool _saving = false;

  static const _steps = <_TutorialStep>[
    _TutorialStep(
      icon: Icons.home_rounded,
      eyebrow: 'TU PUNTO DE PARTIDA',
      title: 'Todo tu progreso en Inicio',
      description:
          'Consulta tu total SBD, evolución, sesiones recientes y resumen semanal desde un solo lugar.',
      features: [
        'El botón Entrenar abre tu agenda del día',
        'El historial conserva tus series y marcas',
        'Los gráficos muestran cómo avanzan tus levantamientos',
      ],
    ),
    _TutorialStep(
      icon: Icons.fitness_center_rounded,
      eyebrow: 'ENTRENA CON ORDEN',
      title: 'Registra cada sesión',
      description:
          'En Entrenar encontrarás rutinas propias y planes asignados por tu coach.',
      features: [
        'Abre el entrenamiento programado',
        'Registra peso, repeticiones y esfuerzo',
        'Usa la cámara IA cuando quieras revisar técnica',
      ],
    ),
    _TutorialStep(
      icon: Icons.videocam_rounded,
      eyebrow: 'CÁMARA Y ANÁLISIS',
      title: 'Graba con el cuerpo visible',
      description:
          'Coloca el teléfono estable y procura que hombros, caderas, rodillas y pies permanezcan dentro del cuadro.',
      features: [
        'Selecciona correctamente squat, bench o deadlift',
        'Espera a que la pose sea detectada antes de iniciar',
        'Revisa repeticiones, profundidad y alertas al terminar',
      ],
    ),
    _TutorialStep(
      icon: Icons.forum_rounded,
      eyebrow: 'APRENDE EN COMUNIDAD',
      title: 'Publica y conversa',
      description:
          'Comparte preguntas técnicas, abre una publicación y participa en su hilo de respuestas.',
      features: [
        'Filtra por revisión, técnica o temas generales',
        'Abre una tarjeta para leer la conversación completa',
        'Responde al hilo o directamente a otro comentario',
      ],
    ),
    _TutorialStep(
      icon: Icons.insights_rounded,
      eyebrow: 'MIDE TU AVANCE',
      title: 'Historial, ranking y competencias',
      description:
          'Consulta tus marcas estimadas, revisa entrenamientos anteriores y organiza tus próximas competencias.',
      features: [
        'El ranking usa series completadas válidas',
        'Tu QR permite vincularte con un coach',
        'Noticias te mantiene al día con el deporte',
      ],
    ),
    _TutorialStep(
      icon: Icons.tune_rounded,
      eyebrow: 'HAZLA TUYA',
      title: 'Configura tu experiencia',
      description:
          'Cambia entre kg y lb, administra tus accesos y vuelve a consultar esta guía cuando lo necesites.',
      features: [
        'Abre Configurar desde la barra inferior',
        'Usa el menú lateral para accesos adicionales',
        'Selecciona Ver tutorial de nuevo para repetirlo',
      ],
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onComplete();
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No pudimos guardar el tutorial. Revisa tu conexión.'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _skip() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF252525),
        title: const Text('¿Omitir el tutorial?'),
        content: const Text(
          'Podrás verlo nuevamente desde Configurar. Se marcará como completado para que no aparezca en cada inicio.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Continuar tutorial'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Omitir'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _finish();
  }

  void _next() {
    if (_page == _steps.length - 1) {
      _finish();
      return;
    }
    _controller.nextPage(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _steps.length - 1;
    return Scaffold(
      backgroundColor: const Color(0xFF181818),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.redAccent,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'POWERLIFTING AI',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _saving ? null : _skip,
                    child: const Text(
                      'Omitir',
                      style: TextStyle(color: Colors.white60),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _steps.length,
                onPageChanged: (value) => setState(() => _page = value),
                itemBuilder: (context, index) => _StepPage(step: _steps[index]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      _steps.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: index == _page ? 24 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: index == _page
                              ? Colors.redAccent
                              : Colors.white24,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      if (_page > 0) ...[
                        OutlinedButton(
                          onPressed: _saving
                              ? null
                              : () => _controller.previousPage(
                                  duration: const Duration(milliseconds: 280),
                                  curve: Curves.easeOut,
                                ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.redAccent),
                            minimumSize: const Size(54, 52),
                          ),
                          child: const Icon(Icons.arrow_back),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: FilledButton(
                          onPressed: _saving ? null : _next,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.redAccent,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: _saving
                              ? const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  isLast ? 'Comenzar a entrenar' : 'Siguiente',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      ),
                    ],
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

class _StepPage extends StatelessWidget {
  final _TutorialStep step;

  const _StepPage({required this.step});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(
              color: const Color(0xFF310B0B),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: Colors.redAccent.withAlpha(130)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x553F0000),
                  blurRadius: 28,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: Icon(step.icon, size: 46, color: Colors.redAccent),
          ),
          const SizedBox(height: 36),
          Text(
            step.eyebrow,
            style: const TextStyle(
              color: Colors.redAccent,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            step.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 31,
              height: 1.08,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            step.description,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 16,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 30),
          for (final feature in step.features)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.check_circle,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      feature,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TutorialStep {
  final IconData icon;
  final String eyebrow;
  final String title;
  final String description;
  final List<String> features;

  const _TutorialStep({
    required this.icon,
    required this.eyebrow,
    required this.title,
    required this.description,
    required this.features,
  });
}
