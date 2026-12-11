import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';

import 'ambiente_resultados_firebase.dart';
import 'arena_estilo.dart';
import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'main.dart' show PantallaPrincipal;
import 'modo_catalogo_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!AmbienteResultadosFirebase.piloto) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text('Ejecuta con --dart-define=ARENA_PILOTO=true'),
          ),
        ),
      ),
    );
    return;
  }
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  ModoCatalogoFirebase.activo = true;
  runApp(const ArenaMenuIntegradoApp());
}

class ArenaMenuIntegradoApp extends StatelessWidget {
  const ArenaMenuIntegradoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena Moustache - Menú integrado piloto',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: ControlSesion(
        pantallaPrincipal: (rol) {
          return Column(
            children: [
              const Material(
                color: ArenaColores.negro,
                child: SafeArea(
                  bottom: false,
                  child: SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Text(
                        'PILOTO FIREBASE · SOLO DATOS FICTICIOS',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ArenaColores.dorado,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(child: PantallaPrincipal(rol: rol)),
            ],
          );
        },
      ),
    );
  }
}
