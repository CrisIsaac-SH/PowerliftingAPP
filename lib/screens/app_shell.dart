import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../boxing/screens/boxing_setup_screen.dart';
import '../services/weight_unit_controller.dart';
import '../services/athlete_avatar_service.dart';
import '../services/athlete_tutorial_service.dart';
import '../widgets/athlete_avatar.dart';
import '../widgets/weight_unit_switch_tile.dart';
import 'athlete_qr_screen.dart';
import 'athlete_tutorial_screen.dart';
import 'coach_home_screen.dart';
import 'coach_train_screen.dart';
import 'community_forum_screen.dart';
import 'home_screen.dart';
import 'leaderboard_screen.dart';
import 'login_screen.dart';
import 'news_feed_screen.dart';
import 'scan_athlete_qr_screen.dart';
import 'settings_screen.dart';
import 'train_hub_screen.dart';
import 'workout.dart';

class ShellScope extends InheritedWidget {
  final GlobalKey<ScaffoldState> scaffoldKey;

  const ShellScope({
    super.key,
    required this.scaffoldKey,
    required super.child,
  });

  static ShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<ShellScope>();
  }

  static void openDrawer(BuildContext context) {
    maybeOf(context)?.scaffoldKey.currentState?.openDrawer();
  }

  @override
  bool updateShouldNotify(ShellScope oldWidget) =>
      scaffoldKey != oldWidget.scaffoldKey;
}

class AppShell extends StatefulWidget {
  final bool isCoach;

  const AppShell({super.key, required this.isCoach});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  int _index = 0;
  String _nombre = '';
  String? _avatarPath;
  int _avatarRefresh = 0;
  bool _uploadingAvatar = false;
  bool _tutorialCheckStarted = false;
  bool _tutorialVisible = false;

  @override
  void initState() {
    super.initState();
    _cargarNombre();
    if (!widget.isCoach) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkTutorial());
    }
  }

  Future<void> _checkTutorial() async {
    if (_tutorialCheckStarted || widget.isCoach) return;
    _tutorialCheckStarted = true;
    try {
      final shouldShow = await AthleteTutorialService()
          .shouldShowForCurrentUser();
      if (shouldShow && mounted) await _openTutorial();
    } catch (error) {
      // Un error de red o una columna aún no desplegada no bloquea la app.
      debugPrint('Tutorial de atleta no disponible: $error');
    }
  }

  Future<void> _openTutorial() async {
    if (_tutorialVisible || !mounted || widget.isCoach) return;
    _tutorialVisible = true;
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => AthleteTutorialScreen(
            onComplete: AthleteTutorialService().markCompleted,
          ),
        ),
      );
    } finally {
      _tutorialVisible = false;
    }
  }

  Future<void> _cargarNombre() async {
    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) return;

    try {
      final data = await Supabase.instance.client
          .from('profiles')
          .select('full_name, avatar_path')
          .eq('id', user.id)
          .single();

      if (!mounted) return;
      setState(() {
        _nombre = data['full_name']?.toString().trim().isNotEmpty == true
            ? data['full_name'].toString().trim()
            : 'Atleta';
        _avatarPath = data['avatar_path']?.toString();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _nombre = 'Atleta');
    }
  }

  Future<void> _chooseAvatar() async {
    if (_uploadingAvatar) return;
    setState(() => _uploadingAvatar = true);
    try {
      final path = await AthleteAvatarService().chooseAndSave();
      if (!mounted || path == null) return;
      setState(() {
        _avatarPath = path;
        _avatarRefresh = DateTime.now().millisecondsSinceEpoch;
      });
    } catch (error) {
      debugPrint('Avatar: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos guardar tu foto. Prueba con una imagen JPG o PNG menor de 2 MB.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _signOut() async {
    final units = context.read<WeightUnitController>();
    await Supabase.instance.client.auth.signOut();
    if (!mounted) return;
    units.reset();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => const LoginScreen()),
      (route) => false,
    );
  }

  void _push(Widget screen) {
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (context) => screen));
  }

  Widget _athleteDrawer() {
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
                  onTap: _uploadingAvatar ? null : _chooseAvatar,
                  child: AthleteAvatar(
                    path: _avatarPath,
                    refresh: _avatarRefresh,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text(
                        'Toca tu foto para cambiarla',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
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
              style: TextStyle(color: Colors.white),
            ),
            onTap: () => _push(const AthleteQrScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.forum_outlined, color: Colors.white),
            title: const Text(
              'Comunidad y Noticias',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () => _push(const CommunityForumScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.military_tech, color: Colors.white),
            title: const Text(
              'Ranking Global',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () => _push(const LeaderboardScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.fitness_center, color: Colors.white),
            title: const Text(
              'Mis Entrenamientos',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () => _push(const WorkoutScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.sports_mma, color: Colors.white),
            title: const Text(
              'Boxeo — Beta',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: const Text(
              'Experimental',
              style: TextStyle(color: Colors.white38, fontSize: 11),
            ),
            onTap: () => _push(const BoxingSetupScreen()),
          ),
          const Divider(color: Colors.white12),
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
          const Spacer(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: const Text(
              'Cerrar sesión',
              style: TextStyle(color: Colors.redAccent),
            ),
            onTap: _signOut,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _coachDrawer() {
    return Drawer(
      backgroundColor: const Color(0xFF2C2C2C),
      child: Column(
        children: [
          const DrawerHeader(
            decoration: BoxDecoration(
              color: Color(0xFF180A0A),
              border: Border(
                bottom: BorderSide(color: Colors.redAccent, width: 2),
              ),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Modo Coach',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.qr_code_scanner, color: Colors.white),
            title: const Text(
              'Escanear QR Atleta',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () async {
              Navigator.pop(context);
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const ScanAthleteQrScreen(),
                ),
              );
            },
          ),
          const Divider(color: Colors.white12),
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
          const Spacer(),
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.redAccent),
            title: const Text(
              'Cerrar sesión',
              style: TextStyle(color: Colors.redAccent),
            ),
            onTap: _signOut,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.isCoach
        ? const [
            CoachHomeScreen(embedded: true),
            CommunityForumScreen(showNewsTab: false),
            CoachTrainScreen(),
            _NewsTab(),
            SettingsScreen(isCoach: true),
          ]
        : [
            const HomeScreen(embedded: true),
            const CommunityForumScreen(showNewsTab: false),
            TrainHubScreen(isActive: _index == 2),
            const _NewsTab(),
            SettingsScreen(isCoach: false, onReplayTutorial: _openTutorial),
          ];

    return ShellScope(
      scaffoldKey: _scaffoldKey,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: const Color(0xFF333333),
        drawer: widget.isCoach ? _coachDrawer() : _athleteDrawer(),
        body: IndexedStack(index: _index, children: pages),
        bottomNavigationBar: NavigationBar(
          backgroundColor: const Color(0xFF180A0A),
          indicatorColor: Colors.redAccent.withAlpha(64),
          selectedIndex: _index,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (index) => setState(() => _index = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Inicio',
            ),
            NavigationDestination(
              icon: Icon(Icons.forum_outlined),
              selectedIcon: Icon(Icons.forum),
              label: 'Comunidad',
            ),
            NavigationDestination(
              icon: Icon(Icons.fitness_center_outlined),
              selectedIcon: Icon(Icons.fitness_center),
              label: 'Entrenar',
            ),
            NavigationDestination(
              icon: Icon(Icons.article_outlined),
              selectedIcon: Icon(Icons.article),
              label: 'Noticias',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Configurar',
            ),
          ],
        ),
      ),
    );
  }
}

class ShellMenuButton extends StatelessWidget {
  const ShellMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.menu),
      tooltip: 'Abrir menú',
      onPressed: () => ShellScope.openDrawer(context),
    );
  }
}

class _NewsTab extends StatelessWidget {
  const _NewsTab();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF333333),
      appBar: AppBar(
        backgroundColor: const Color(0xFF180A0A),
        foregroundColor: Colors.white,
        leading: const ShellMenuButton(),
        title: const Text('Noticias'),
      ),
      body: const NewsFeedScreen(),
    );
  }
}
