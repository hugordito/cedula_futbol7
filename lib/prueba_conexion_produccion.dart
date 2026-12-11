import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options_produccion.dart';
import 'inicio_sesion.dart';
import 'arena_estilo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final opciones = DefaultFirebaseOptions.currentPlatform;

  if (opciones.projectId != 'arena-moustache-produccion') {
    throw StateError('La configuración no corresponde a producción.');
  }

  await Firebase.initializeApp(options: opciones);

  runApp(const PruebaConexionProduccion());
}

class PruebaConexionProduccion extends StatelessWidget {
  const PruebaConexionProduccion({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena Moustache',
      home: ControlSesion(
        pantallaPrincipal: (rol) {
          return Scaffold(
            appBar: const ArenaBarraSuperior(titulo: 'CONEXIÓN'),
            body: ArenaFondo(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ArenaPanel(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.check_circle,
                          color: Colors.green,
                          size: 72,
                        ),
                        const SizedBox(height: 20),
                        const ArenaTextoMetalico(
                          texto: 'CONEXIÓN CORRECTA',
                          tamano: 25,
                          dorado: true,
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Firebase de producción conectado.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Rol: ${rol.name.toUpperCase()}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          Firebase.app().options.projectId,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        ElevatedButton.icon(
                          onPressed: () async {
                            await FirebaseAuth.instance.signOut();
                          },
                          icon: const Icon(Icons.logout),
                          label: const Text('CERRAR SESIÓN'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: ArenaColores.negro,
                            foregroundColor: ArenaColores.dorado,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
