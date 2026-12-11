import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'catalogo_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const PruebaCatalogoApp());
}

class PruebaCatalogoApp extends StatelessWidget {
  const PruebaCatalogoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Catálogo Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaPruebaCatalogo(rol: rol),
      ),
    );
  }
}

class PantallaPruebaCatalogo extends StatefulWidget {
  final RolArena rol;

  const PantallaPruebaCatalogo({super.key, required this.rol});

  @override
  State<PantallaPruebaCatalogo> createState() => _PantallaPruebaCatalogoState();
}

class _PantallaPruebaCatalogoState extends State<PantallaPruebaCatalogo> {
  final torneoController = TextEditingController();

  final categoriaController = TextEditingController();

  List<Map<String, dynamic>> categorias = [];

  bool procesando = false;

  String mensaje = 'Sin consultas realizadas.';

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    torneoController.dispose();
    categoriaController.dispose();
    super.dispose();
  }

  // ============================================
  // CARGAR
  // ============================================

  Future<void> cargar() async {
    if (procesando) return;

    setState(() => procesando = true);

    try {
      final datos = await CatalogoFirebase.cargarCategorias();

      if (!mounted) return;

      setState(() {
        categorias = datos;
        mensaje =
            'LECTURA CORRECTA: '
            '${datos.length} categorías.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        mensaje = 'ERROR DE LECTURA: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  // ============================================
  // GUARDAR
  // ============================================

  Future<void> guardar() async {
    if (procesando) return;

    setState(() => procesando = true);

    try {
      await CatalogoFirebase.agregarCategoria(
        torneo: torneoController.text,
        categoria: categoriaController.text,
      );

      if (!mounted) return;

      categoriaController.clear();

      final datos = await CatalogoFirebase.cargarCategorias();

      if (!mounted) return;

      setState(() {
        categorias = datos;
        mensaje = 'CATEGORÍA GUARDADA EN FIREBASE';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        mensaje = 'OPERACIÓN RECHAZADA: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  // ============================================
  // INTERFAZ DE PRUEBA
  // ============================================

  @override
  Widget build(BuildContext context) {
    final administrador = widget.rol == RolArena.administrador;

    return Scaffold(
      backgroundColor: const Color(0xFF24191B),

      appBar: AppBar(
        backgroundColor: const Color(0xFF1B0505),
        foregroundColor: Colors.white,
        title: const Text('CATÁLOGO FIREBASE'),

        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: procesando
                ? null
                : () async {
                    await FirebaseAuth.instance.signOut();
                  },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),

      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),

          child: ListView(
            padding: const EdgeInsets.all(24),

            children: [
              const Icon(
                Icons.cloud_outlined,
                size: 65,
                color: Color(0xFFFFD36B),
              ),

              const SizedBox(height: 20),

              const Text(
                'ARENA MOUSTACHE',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFFFFD36B),
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 12),

              Text(
                'ROL: ${widget.rol.name.toUpperCase()}',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),

              const SizedBox(height: 24),

              if (administrador) ...[
                TextField(
                  controller: torneoController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'TORNEO',
                    labelStyle: TextStyle(color: Color(0xFFFFD36B)),
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 12),

                TextField(
                  controller: categoriaController,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'CATEGORÍA',
                    labelStyle: TextStyle(color: Color(0xFFFFD36B)),
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 12),

                ElevatedButton(
                  onPressed: procesando ? null : guardar,
                  child: const Text('GUARDAR CATEGORÍA EN FIREBASE'),
                ),
              ],

              ElevatedButton(
                onPressed: procesando ? null : cargar,
                child: const Text('ACTUALIZAR DESDE FIREBASE'),
              ),

              const SizedBox(height: 20),

              if (procesando) const Center(child: CircularProgressIndicator()),

              SelectableText(
                mensaje,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFD36B),
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 24),

              for (final categoria in categorias)
                Card(
                  color: const Color(0xFF3D292D),
                  child: ListTile(
                    leading: const Icon(
                      Icons.emoji_events,
                      color: Color(0xFFFFD36B),
                    ),
                    title: Text(
                      '${categoria['torneo']}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '${categoria['categoria']}',
                      style: const TextStyle(color: Color(0xFFFFD36B)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
