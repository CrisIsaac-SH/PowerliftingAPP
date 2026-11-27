import 'package:flutter/material.dart'; //para lo visual
import 'package:supabase_flutter/supabase_flutter.dart'; //paara conectar con supabase
import 'package:google_fonts/google_fonts.dart'; //tipografia
import 'package:provider/provider.dart';

//importaciones de pantallas
import 'screens/login_screen.dart';
import 'services/weight_unit_controller.dart';

void main() async {
  //prioridad de inicializar Supabase, aseguramos que Flutter esté listo
  WidgetsFlutterBinding.ensureInitialized();
  // La URL y la clave pública se aportan localmente con --dart-define-from-file.
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (supabaseUrl.isEmpty || supabasePublishableKey.isEmpty) {
    throw StateError(
      'Falta configurar Supabase. Consulta doc/CONFIGURACION_LOCAL_Y_GIT.md',
    );
  }
  await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  // 3. iniciamos la app
  runApp(
    ChangeNotifierProvider(
      create: (_) => WeightUnitController(),
      child: const PowerliftingApp(),
    ),
  );
}

class PowerliftingApp extends StatelessWidget {
  const PowerliftingApp({super.key});

  //raiz de la app
  @override
  Widget build(BuildContext context) {
    //tema de la app y sus caracteristicas visuales
    return MaterialApp(
      title: 'Powerlifting AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.red,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.redAccent,
          brightness: Brightness.dark,
        ).copyWith(secondary: Colors.redAccent),
        textTheme: GoogleFonts.robotoTextTheme(
          Theme.of(context).textTheme.apply(bodyColor: Colors.white),
        ),
      ),
      //pantalla inicial de la app que redirige al login
      home: const LoginScreen(),
    );
  }
}

//parte inneeserais, sirvio para partes incialse
class InitialScreen extends StatelessWidget {
  const InitialScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Powerlifting AI Coach'),
        centerTitle: true,
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.fitness_center, size: 80, color: Colors.blueAccent),
            SizedBox(height: 20),
            Text(
              'Entorno configurado correctamente.',
              style: TextStyle(fontSize: 18),
            ),
            Text(
              'Esperando conexión a base de datos...',
              style: TextStyle(fontSize: 14, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}

//ojala que aqui me abra el visual cuando vuelva a encender la compu
