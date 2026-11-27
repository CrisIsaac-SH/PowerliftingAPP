import 'package:flutter/material.dart';
import '../services/athlete_avatar_service.dart';
import '../widgets/athlete_avatar.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'login_screen.dart';
import 'athlete_qr_screen.dart';
import '../services/weight_unit_controller.dart';
import '../utils/one_rep_max.dart';
import '../widgets/weight_unit_switch_tile.dart';
import 'workout_detail_screen.dart';
import 'history_screen.dart';
import 'app_shell.dart';
import 'community_forum_screen.dart';
import 'leaderboard_screen.dart';
import 'train_hub_screen.dart';
import '../widgets/progress_chart_card.dart';
import '../services/training_service.dart';
import '../screens/workout.dart';

class HomeScreen extends StatefulWidget {
  final bool embedded;

  const HomeScreen({super.key, this.embedded = false});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // 1. LLAVE PARA CONTROLAR EL MENÚ LATERAL (DRAWER)
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  String _nombre = '';
  String? _avatarPath;
  int _avatarRefresh = 0;
  bool _isLoading = true;

  bool _isLoadingHistory = true;
  List<dynamic> _historialGeneral = [];

  double _maxSquat = 0.0;
  double _maxBench = 0.0;
  double _maxDeadlift = 0.0;
  int _sesionesSemana = 0;
  int? _metaSesiones;
  double _volumenSemana = 0;
  Map<String, double> _mejorSemana = {};
  Map<String, double> _metaPeso = {};

  bool _datosIniciados = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_datosIniciados) return;
    _datosIniciados = true;
    _inicializarDatos();
  }

  Future<void> _inicializarDatos() async {
    await _obtenerDatosDelUsuario();
    _cargarMarcasPersonales();
    _obtenerHistorialGeneral();
    _cargarSemana();
  }

  Future<void> _obtenerDatosDelUsuario() async {
    try {
      await context.read<WeightUnitController>().load();
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null) {
        final data = await Supabase.instance.client
            .from('profiles')
            .select('full_name, is_coach, avatar_path')
            .eq('id', user.id)
            .single();

        if (mounted) {
          setState(() {
            _nombre = data['full_name'] ?? 'Atleta';
            _avatarPath = data['avatar_path']?.toString();
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al cargar datos del usuario: $e')),
        );
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _changeAvatar() async {
    try {
      final path = await AthleteAvatarService().chooseAndSave();
      if (mounted && path != null) {
        setState(() {
          _avatarPath = path;
          _avatarRefresh = DateTime.now().millisecondsSinceEpoch;
        });
      }
    } catch (error) {
      debugPrint('Avatar Home: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos guardar tu foto. Usa JPG o PNG menor de 2 MB.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _cargarMarcasPersonales() async {
    try {
      final supabase = Supabase.instance.client;
      final user = supabase.auth.currentUser;
      if (user == null) return;

      final response = await supabase
          .from('workouts')
          .select('id, sets(weight, reps, status, exercises(name))')
          .eq('user_id', user.id);

      double maxSq = 0;
      double maxBp = 0;
      double maxDl = 0;

      for (var workout in response) {
        final sets = workout['sets'] as List<dynamic>? ?? [];
        for (var s in sets) {
          if (s['status'] != 'completed') continue;
          final exerciseName = (s['exercises']?['name'] ?? '')
              .toString()
              .toLowerCase();
          final weight = double.tryParse(s['weight'].toString()) ?? 0.0;
          final reps = int.tryParse(s['reps'].toString()) ?? 0;

          final rmCalculado = PowerliftingUtils.calcular1RM(weight, reps);

          if (exerciseName.contains('squat') ||
              exerciseName.contains('sentadilla')) {
            if (rmCalculado > maxSq) maxSq = rmCalculado;
          } else if (exerciseName.contains('bench') ||
              exerciseName.contains('banca')) {
            if (rmCalculado > maxBp) maxBp = rmCalculado;
          } else if (exerciseName.contains('deadlift') ||
              exerciseName.contains('muerto')) {
            if (rmCalculado > maxDl) maxDl = rmCalculado;
          }
        }
      }

      if (mounted) {
        setState(() {
          _maxSquat = maxSq;
          _maxBench = maxBp;
          _maxDeadlift = maxDl;
        });
      }
    } catch (e) {
      debugPrint('Error al cargar marcas personales: $e');
    }
  }

  Future<void> _obtenerHistorialGeneral() async {
    if (!mounted) return;
    setState(() => _isLoadingHistory = true);

    try {
      final user = Supabase.instance.client.auth.currentUser;
      if (user != null) {
        final data = await Supabase.instance.client
            .from('sets')
            .select(
              'workout_id, weight, reps, rpe, exercises(name), workouts!inner(user_id, date)',
            )
            .eq('workouts.user_id', user.id)
            .order('created_at', ascending: false)
            .limit(10);

        if (mounted) {
          setState(() {
            _historialGeneral = data;
            _isLoadingHistory = false;
          });
        }
      }
    } catch (e) {
      debugPrint('Error al cargar historial general: $e');
      if (mounted) setState(() => _isLoadingHistory = false);
    }
  }

  Future<void> _cargarSemana() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;
    final service = TrainingService();
    final start = TrainingService.mondayOf(DateTime.now());
    final end = start.add(const Duration(days: 6));
    try {
      final workouts = await service.workoutsBetween(
        userId: userId,
        start: start,
        end: end,
      );
      var sesiones = 0;
      var volumen = 0.0;
      final mejor = <String, double>{};
      for (final workout in workouts) {
        if (workout['status'] == 'completed') sesiones++;
        for (final set in List<dynamic>.from(workout['sets'] ?? [])) {
          if (set['status'] != null && set['status'] != 'completed') continue;
          final key = TrainingService.liftKey(
            (set['exercises']?['name'] ?? '').toString(),
          );
          final weight = double.tryParse(set['weight'].toString()) ?? 0;
          final reps = int.tryParse(set['reps'].toString()) ?? 0;
          volumen += weight * reps;
          if (key == null) continue;
          final rm = PowerliftingUtils.calcular1RM(weight, reps);
          if (rm > (mejor[key] ?? 0)) mejor[key] = rm;
        }
      }
      Map<String, dynamic>? goal;
      try {
        goal = await service.weeklyGoal(userId, DateTime.now());
      } catch (_) {
        goal = null;
      }
      final metas = <String, double>{};
      for (final lift in List<dynamic>.from(goal?['weekly_lift_goals'] ?? [])) {
        final key = TrainingService.liftKey(
          (lift['exercises']?['name'] ?? '').toString(),
        );
        final weight = (lift['target_weight_kg'] as num?)?.toDouble() ?? 0;
        if (key != null && weight > 0) metas[key] = weight;
      }
      if (mounted) {
        setState(() {
          _sesionesSemana = sesiones;
          _metaSesiones = (goal?['target_sessions'] as num?)?.toInt();
          _volumenSemana = volumen;
          _mejorSemana = mejor;
          _metaPeso = metas;
        });
      }
    } catch (e) {
      debugPrint('Semana: $e');
    }
  }

  Widget _buildWeekCard(WeightUnitController units) {
    String peso(String key) {
      final actual = _mejorSemana[key] ?? 0;
      final meta = _metaPeso[key];
      final actualText = actual <= 0 ? '--' : units.format(actual);
      if (meta == null) return actualText;
      return '$actualText / ${units.format(meta)}';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF252525),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ESTA SEMANA',
            style: TextStyle(color: Colors.white54, letterSpacing: 1.1),
          ),
          const SizedBox(height: 12),
          Text(
            _metaSesiones == null
                ? '$_sesionesSemana entrenamientos'
                : '$_sesionesSemana / $_metaSesiones entrenamientos',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Volumen ${units.format(_volumenSemana)}',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 10),
          Text(
            'Squat ${peso('squat')}',
            style: const TextStyle(color: Colors.white70),
          ),
          Text(
            'Bench ${peso('bench')}',
            style: const TextStyle(color: Colors.white70),
          ),
          Text(
            'Deadlift ${peso('deadlift')}',
            style: const TextStyle(color: Colors.white70),
          ),
          if (_metaSesiones == null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Sin objetivo guardado para esta semana.',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  // 2. WIDGET DEL MENÚ LATERAL (SIDEBAR)
  Widget _buildDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFF2C2C2C),
      child: Column(
        children: [
          DrawerHeader(
            decoration: const BoxDecoration(
              color: Color(0xFF180A0A),
              border: Border(
                bottom: BorderSide(color: Colors.redAccent, width: 2),
              ),
            ),
            child: Row(
              children: [
                InkWell(
                  onTap: _changeAvatar,
                  child: AthleteAvatar(
                    path: _avatarPath,
                    refresh: _avatarRefresh,
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _nombre,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const Text(
                        'Toca tu foto para cambiarla',
                        style: TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.qr_code_2, color: Colors.white),
            title: const Text(
              'Mi código QR',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context); // Cierra el Drawer
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AthleteQrScreen(),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.forum_outlined, color: Colors.white),
            title: const Text(
              'Comunidad y Noticias',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const CommunityForumScreen(),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.military_tech, color: Colors.white),
            title: const Text(
              'Ranking Global',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const LeaderboardScreen(),
                ),
              );
            },
          ),

          ListTile(
            leading: const Icon(Icons.fitness_center, color: Colors.white),
            title: const Text(
              'Mis Entrenamientos',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const WorkoutScreen()),
              );
            },
          ),

          const Divider(color: Colors.white12, height: 1),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'CONFIGURACIÓN',
                style: TextStyle(
                  color: Colors.white38,
                  fontSize: 12,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
          const WeightUnitSwitchTile(),

          const Spacer(), // Empuja el botón de cerrar sesión hacia abajo
          const Divider(color: Colors.white12, height: 1),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: const Text(
              'Cerrar sesión',
              style: TextStyle(color: Colors.redAccent, fontSize: 16),
            ),
            onTap: () async {
              final units = context.read<WeightUnitController>();
              await Supabase.instance.client.auth.signOut();
              if (!mounted) return;
              units.reset();
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (context) => const LoginScreen()),
                (route) => false,
              );
            },
          ),
          const SizedBox(height: 20), // Margen inferior
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const backgroundColor = Color(0xFF333333);
    const darkAccentColor = Color(0xFF180A0A);
    final units = context.watch<WeightUnitController>();
    final double total = _maxSquat + _maxBench + _maxDeadlift;

    return Scaffold(
      key: _scaffoldKey, // 3. ASIGNAMOS LA LLAVE AL SCAFFOLD
      backgroundColor: backgroundColor,
      drawer: widget.embedded ? null : _buildDrawer(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.redAccent),
            )
          : Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.topCenter,
                  children: [
                    ClipPath(
                      clipper: HeaderClipper(),
                      child: Container(
                        height: 180,
                        width: double.infinity,
                        color: darkAccentColor,
                        padding: const EdgeInsets.only(
                          top: 60,
                          left: 20,
                          right: 20,
                        ),
                        child: Text(
                          'Bienvenid@\n"$_nombre"',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w400,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    // 5. NUEVO BOTÓN DE MENÚ (HAMBURGUESA)
                    Positioned(
                      top: 40,
                      left: 10,
                      child: IconButton(
                        icon: const Icon(
                          Icons.menu,
                          color: Colors.white,
                          size: 28,
                        ),
                        tooltip: 'Abrir menú',
                        onPressed: () {
                          if (widget.embedded) {
                            ShellScope.openDrawer(context);
                          } else {
                            _scaffoldKey.currentState?.openDrawer();
                          }
                        },
                      ),
                    ),
                    Positioned(
                      bottom: -15,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.redAccent.withOpacity(0.5),
                            width: 2,
                          ), // Un toque de rojo
                        ),
                        child: Text(
                          'Total SBD: ${units.format(total)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 50),

                Expanded(
                  flex: 3,
                  child: RefreshIndicator(
                    onRefresh: _inicializarDatos,
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      children: [
                        _buildWeekCard(units),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                              foregroundColor: Colors.white,
                              textStyle: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const TrainHubScreen(),
                                ),
                              ).then((_) => _inicializarDatos());
                            },
                            child: const Text('¡Entrenar!'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        ProgressChartCard(
                          userId:
                              Supabase.instance.client.auth.currentUser?.id ??
                              '',
                          height: 220,
                        ),
                      ],
                    ),
                  ),
                ),

                Expanded(
                  flex: 2,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.only(
                      top: 20,
                      left: 24,
                      right: 24,
                    ),
                    decoration: const BoxDecoration(
                      color: darkAccentColor,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'HISTORIAL GENERAL',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                                letterSpacing: 1.2,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => const HistoryScreen(),
                                  ),
                                );
                              },
                              icon: const Icon(
                                Icons.show_chart,
                                color: Colors.redAccent,
                                size: 18,
                              ),
                              label: const Text(
                                'Ver todo',
                                style: TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 13,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Expanded(
                          child: _isLoadingHistory
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    color: Colors.redAccent,
                                  ),
                                )
                              : _historialGeneral.isEmpty
                              ? const Center(
                                  child: Text(
                                    'Sin levantamientos recientes.',
                                    style: TextStyle(color: Colors.white54),
                                  ),
                                )
                              : ListView.builder(
                                  padding: EdgeInsets.zero,
                                  itemCount: _historialGeneral.length,
                                  itemBuilder: (context, index) {
                                    final set = _historialGeneral[index];
                                    final exerciseName =
                                        set['exercises']?['name'] ??
                                        'Ejercicio';

                                    return InkWell(
                                      onTap: () async {
                                        await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) =>
                                                WorkoutDetailScreen(
                                                  workoutId: set['workout_id'],
                                                  date:
                                                      set['workouts']?['date'] ??
                                                      '',
                                                ),
                                          ),
                                        );
                                        _obtenerHistorialGeneral();
                                        _cargarMarcasPersonales();
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8.0,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                exerciseName,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: Text(
                                                '${units.formatStored(set['weight'])} x ${set['reps']} ${set['rpe'] != null ? '@ RPE ${set['rpe']}' : ''}',
                                                style: const TextStyle(
                                                  color: Colors.white70,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                                textAlign: TextAlign.right,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            const Icon(
                                              Icons.chevron_right,
                                              color: Colors.white38,
                                              size: 18,
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class HeaderClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 30);
    path.lineTo(size.width / 2, size.height);
    path.lineTo(size.width, size.height - 30);
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
