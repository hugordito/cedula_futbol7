import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_options_produccion.dart';
import 'ambiente_resultados_firebase.dart';
import 'arena_estilo.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'modo_catalogo_firebase.dart';
import 'catalogo_firebase.dart';
import 'agregar_categoria.dart';
import 'estado_disciplina_firebase.dart';
import 'indice_encuentros_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final opciones = DefaultFirebaseOptions.currentPlatform;
  if (!AmbienteResultadosFirebase.produccion ||
      opciones.projectId != 'arena-moustache-produccion') {
    throw StateError('Configuración de producción incorrecta.');
  }
  await Firebase.initializeApp(options: opciones);
  ModoCatalogoFirebase.activo = true;
  runApp(const _App());
}

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Arena Moustache',
    home: ControlSesion(pantallaPrincipal: (rol) => _Pantalla(rol: rol)),
  );
}

class _Pantalla extends StatefulWidget {
  final RolArena rol;
  const _Pantalla({required this.rol});

  @override
  State<_Pantalla> createState() => _PantallaState();
}

class _PantallaState extends State<_Pantalla> {
  List<Map<String, dynamic>> _categorias = [];
  bool _ocupado = false;
  String? _mensaje;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _mensaje = null;
    });
    try {
      final lista = await CatalogoFirebase.cargarCategorias();
      if (!mounted) return;
      setState(() => _categorias = lista);
    } catch (e) {
      if (mounted) {
        setState(() => _mensaje = 'No se pudo cargar el catálogo: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<void> _comprobar(Map<String, dynamic> c) async {
    if (_ocupado) return;
    setState(() {
      _ocupado = true;
      _mensaje = null;
    });
    try {
      final torneo = c['torneo'].toString();
      final categoria = c['categoria'].toString();
      final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
      final estado = await EstadoDisciplinaFirebase.cargarEstado(
        torneo: torneo,
        categoria: categoria,
      );
      final snap = await IndiceEncuentrosFirebase.referencia(
        clave,
        estado.temporada,
      ).get(const GetOptions(source: Source.server));
      final encuentros = IndiceEncuentrosFirebase.leer(
        snap.data(),
        clave,
        estado.temporada,
      );
      if (estado.temporada != 1 ||
          estado.sanciones.isNotEmpty ||
          encuentros.isNotEmpty ||
          snap.data()?['versionEstado'] != 1) {
        throw const FormatException(
          'El estado no corresponde a una categoría inicial vacía.',
        );
      }
      if (mounted) {
        setState(
          () => _mensaje =
              '$torneo / $categoria: LISTA. Temporada 1, 0 sanciones y 0 encuentros.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _mensaje = 'No se pudo comprobar la categoría: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const ArenaBarraSuperior(titulo: 'CONEXIÓN Y CATÁLOGO'),
    body: ArenaFondo(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ArenaPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ArenaTextoMetalico(
                  texto: 'ARENA MOUSTACHE',
                  tamano: 24,
                  dorado: true,
                ),
                Text('Rol: ${widget.rol.name}'),
                Text('Proyecto: ${Firebase.app().options.projectId}'),
                const SizedBox(height: 12),
                if (widget.rol == RolArena.administrador)
                  ElevatedButton(
                    onPressed: _ocupado
                        ? null
                        : () async {
                            await Navigator.of(context).push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) => const AgregarCategoria(),
                              ),
                            );
                            if (mounted) await _cargar();
                          },
                    child: const Text('AGREGAR CATEGORÍA'),
                  ),
                ElevatedButton(
                  onPressed: _ocupado ? null : _cargar,
                  child: const Text('ACTUALIZAR CATÁLOGO'),
                ),
                if (_ocupado) const LinearProgressIndicator(),
                if (_mensaje != null)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(_mensaje!),
                  ),
                if (!_ocupado && _categorias.isEmpty)
                  const Text('Sin categorías registradas.'),
                for (final c in _categorias)
                  ElevatedButton(
                    onPressed: _ocupado ? null : () => _comprobar(c),
                    child: Text(
                      'COMPROBAR: ${c['torneo']} / ${c['categoria']}',
                    ),
                  ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _ocupado
                      ? null
                      : () async {
                          await FirebaseAuth.instance.signOut();
                        },
                  child: const Text('CERRAR SESIÓN'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
