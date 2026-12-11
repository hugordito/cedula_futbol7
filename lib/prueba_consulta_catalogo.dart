import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'modo_catalogo_firebase.dart';
import 'equipos_guardados.dart';
import 'cargar_equipo.dart';
import 'selector_torneo_categoria.dart';
import 'tablas.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  ModoCatalogoFirebase.activo = true;

  runApp(const ConsultaCatalogoApp());
}

class ConsultaCatalogoApp extends StatelessWidget {
  const ConsultaCatalogoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Consulta Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => MenuConsultaCatalogo(rol: rol),
      ),
    );
  }
}

class MenuConsultaCatalogo extends StatefulWidget {
  final RolArena rol;

  const MenuConsultaCatalogo({super.key, required this.rol});

  @override
  State<MenuConsultaCatalogo> createState() => _MenuConsultaCatalogoState();
}

class _MenuConsultaCatalogoState extends State<MenuConsultaCatalogo> {
  final campos = <String, TextEditingController>{
    'torneo': TextEditingController(),
    'categoria': TextEditingController(),
  };

  @override
  void dispose() {
    for (final campo in campos.values) {
      campo.dispose();
    }

    super.dispose();
  }

  Future<void> abrir(Widget pantalla, {bool admin = false}) async {
    try {
      final rol = await PermisosArena.verificar();

      if (rol != widget.rol || (admin && rol != RolArena.administrador)) {
        throw const FormatException('Acceso restringido.');
      }

      if (!mounted) return;

      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => pantalla),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> elegir(bool desdeCategoria) async {
    await SelectorTorneoCategoria.seleccionar(
      context: context,
      campos: campos,
      desdeCategoria: desdeCategoria,
      onCamposActualizados: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final torneo = campos['torneo']!.text;
    final categoria = campos['categoria']!.text;

    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'CONSULTA FIREBASE - PRUEBAS'),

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
                    'Catálogo en Firebase. '
                    'Selección de partido de prueba. '
                    'No se registran resultados oficiales.',
                    textAlign: TextAlign.center,
                  ),
                ),

                const SizedBox(height: 20),

                ElevatedButton(
                  onPressed: () => abrir(const EquiposGuardados()),
                  child: const Text('EQUIPOS GUARDADOS'),
                ),

                ElevatedButton(
                  onPressed: () => abrir(const CargarEquipo()),
                  child: const Text('CARGAR EQUIPOS'),
                ),

                ElevatedButton(
                  onPressed: () => elegir(false),
                  child: const Text('SELECCIONAR TORNEO'),
                ),

                ElevatedButton(
                  onPressed: () => elegir(true),
                  child: const Text('SELECCIONAR CATEGORÍA'),
                ),

                ArenaPanel(
                  child: Text(
                    'Torneo: $torneo\n'
                    'Categoría: $categoria',
                  ),
                ),

                ElevatedButton(
                  onPressed: torneo.isEmpty || categoria.isEmpty
                      ? null
                      : () => abrir(
                          CargarEquipo(torneo: torneo, categoria: categoria),
                        ),
                  child: const Text('CARGAR CON FILTROS FIJOS'),
                ),

                if (widget.rol == RolArena.administrador)
                  ElevatedButton(
                    onPressed: () => abrir(const Tablas(), admin: true),
                    child: const Text('FILTROS DE ESTADÍSTICAS'),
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
