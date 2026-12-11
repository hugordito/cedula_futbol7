import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'agregar_categoria.dart';
import 'agregar_equipo.dart';
import 'editar_equipo.dart';
import 'modo_catalogo_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  ModoCatalogoFirebase.activo = true;

  runApp(const IntegracionCatalogoApp());
}

class IntegracionCatalogoApp extends StatelessWidget {
  const IntegracionCatalogoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Integración catálogo',
      home: ControlSesion(
        pantallaPrincipal: (rol) => MenuIntegracionCatalogo(rol: rol),
      ),
    );
  }
}

class MenuIntegracionCatalogo extends StatelessWidget {
  final RolArena rol;

  const MenuIntegracionCatalogo({super.key, required this.rol});

  Future<void> abrir(BuildContext context, Widget pantalla) async {
    try {
      final actual = await PermisosArena.verificar();

      if (actual != rol) {
        throw const FormatException('Vuelve a iniciar sesión.');
      }

      if (!context.mounted) return;

      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => pantalla),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = rol == RolArena.administrador;

    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'CATÁLOGO - PRUEBAS'),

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
                    'PRUEBA DE INTEGRACIÓN FIREBASE\n'
                    'Usa únicamente datos ficticios '
                    'de TORNEO INTEGRACION.',
                    textAlign: TextAlign.center,
                  ),
                ),

                const SizedBox(height: 20),

                if (admin)
                  ElevatedButton(
                    onPressed: () => abrir(context, const AgregarCategoria()),
                    child: const Text('AGREGAR CATEGORÍA'),
                  ),

                ElevatedButton(
                  onPressed: () => abrir(context, const AgregarEquipo()),
                  child: const Text('AGREGAR EQUIPO'),
                ),

                ElevatedButton(
                  onPressed: () =>
                      abrir(context, EditarEquipo(puedeAdministrar: admin)),
                  child: const Text('EDITAR EQUIPO'),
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
