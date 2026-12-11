import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'modo_catalogo_firebase.dart';
import 'nueva_cedula.dart';
import 'historial_cedulas.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  ModoCatalogoFirebase.activo = true;

  runApp(const PruebaCedulasApp());
}

class PruebaCedulasApp extends StatelessWidget {
  const PruebaCedulasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,

      home: ControlSesion(
        pantallaPrincipal: (rol) => MenuPruebaCedulas(rol: rol),
      ),
    );
  }
}

class MenuPruebaCedulas extends StatelessWidget {
  final RolArena rol;

  const MenuPruebaCedulas({super.key, required this.rol});

  Future<void> abrir(
    BuildContext context,
    Widget pantalla, {
    bool admin = false,
  }) async {
    try {
      final actual = await PermisosArena.verificar();

      if (actual != rol || (admin && actual != RolArena.administrador)) {
        throw const FormatException('Acceso restringido.');
      }

      if (!context.mounted) return;

      final resultado = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(builder: (_) => pantalla),
      );

      if (!context.mounted) return;

      if (resultado == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cédula de prueba guardada en Firebase.'),
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'CÉDULAS FIREBASE - PRUEBAS'),

      body: ArenaFondo(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),

            child: ListView(
              shrinkWrap: true,

              padding: const EdgeInsets.all(24),

              children: [
                const ArenaPanel(
                  child: Text(
                    'Usa únicamente equipos, nombres '
                    'y firmas ficticias de integración. '
                    'No se registran resultados, altas '
                    'ni suspensiones oficiales.',
                    textAlign: TextAlign.center,
                  ),
                ),

                const SizedBox(height: 20),

                ElevatedButton(
                  onPressed: () => abrir(context, const NuevaCedula()),
                  child: const Text('NUEVA CÉDULA DE PRUEBA'),
                ),

                if (rol == RolArena.administrador)
                  ElevatedButton(
                    onPressed: () =>
                        abrir(context, const HistorialCedulas(), admin: true),
                    child: const Text('HISTORIAL DE PRUEBA'),
                  ),

                TextButton(
                  onPressed: () async {
                    await FirebaseAuth.instance.signOut();
                  },
                  child: const Text('CERRAR SESIÓN'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
