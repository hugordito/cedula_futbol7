import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'catalogo_firebase.dart';
import 'cedulas_firebase.dart';
import 'disciplina_firebase.dart';
import 'estado_disciplina_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const InicializarDisciplinaApp());
}

class InicializarDisciplinaApp extends StatelessWidget {
  const InicializarDisciplinaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Inicializar disciplina Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaInicializarDisciplina(rol: rol),
      ),
    );
  }
}

class PantallaInicializarDisciplina extends StatefulWidget {
  final RolArena rol;

  const PantallaInicializarDisciplina({super.key, required this.rol});

  @override
  State<PantallaInicializarDisciplina> createState() =>
      _PantallaInicializarDisciplinaState();
}

class _PantallaInicializarDisciplinaState
    extends State<PantallaInicializarDisciplina> {
  bool trabajando = false;

  final List<String> mensajes = [];

  void agregarMensaje(String texto) {
    if (!mounted) return;

    setState(() {
      mensajes.add(texto);
    });
  }

  Future<void> inicializar() async {
    if (trabajando) return;

    setState(() {
      trabajando = true;
      mensajes.clear();
    });

    int correctas = 0;
    int errores = 0;

    try {
      await PermisosArena.exigirAdministrador();

      final categorias = await CatalogoFirebase.cargarCategorias();

      final categoriasPrueba = categorias
          .where((c) => CedulasFirebase.esTorneoPrueba(c['torneo'].toString()))
          .toList();

      agregarMensaje(
        'Categorías de prueba encontradas: '
        '${categoriasPrueba.length}',
      );

      for (final datos in categoriasPrueba) {
        if (!mounted) return;

        final torneo = datos['torneo'].toString();

        final categoria = datos['categoria'].toString();

        agregarMensaje('Inicializando: $torneo / $categoria');

        try {
          final sanciones = await DisciplinaFirebase.cargarSanciones(
            torneo: torneo,
            categoria: categoria,
            soloActivas: false,
          );

          final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);

          final documento = await EstadoDisciplinaFirebase.referencia(clave)
              .get(const GetOptions(source: Source.server));

          if (!documento.exists) {
            throw const FormatException('No se creó el estado disciplinario.');
          }

          final estado = documento.data();

          EstadoDisciplinaFirebase.decodificar(estado, clave);

          correctas++;

          agregarMensaje(
            'CORRECTO: $torneo / $categoria\n'
            'Versión: ${estado?['version']}\n'
            'Sanciones recuperadas: ${sanciones.length}\n'
            'Documento: $clave',
          );
        } catch (e) {
          errores++;

          agregarMensaje('ERROR: $torneo / $categoria\n$e');
        }
      }

      agregarMensaje(
        'PROCESO FINALIZADO\n'
        'Correctas: $correctas\n'
        'Errores: $errores',
      );
    } catch (e) {
      agregarMensaje('ERROR GENERAL: $e');
    } finally {
      if (mounted) {
        setState(() {
          trabajando = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'INICIALIZAR DISCIPLINA'),

      body: ArenaFondo(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),

            child: ListView(
              padding: const EdgeInsets.all(20),

              children: [
                const ArenaTextoMetalico(
                  texto: 'ESTADO DISCIPLINARIO FIREBASE',
                  tamano: 24,
                  dorado: true,
                ),

                const SizedBox(height: 20),

                if (widget.rol != RolArena.administrador)
                  const ArenaPanel(
                    child: Text(
                      'ACCESO RESTRINGIDO',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  const ArenaPanel(
                    child: Text(
                      'Inicialización de categorías '
                      'ficticias de integración. '
                      'Se conservarán las sanciones '
                      'existentes.',
                      textAlign: TextAlign.center,
                    ),
                  ),

                  const SizedBox(height: 15),

                  ElevatedButton.icon(
                    onPressed: trabajando ? null : inicializar,

                    icon: const Icon(Icons.sync),

                    label: const Text('INICIALIZAR TODAS LAS CATEGORÍAS'),
                  ),

                  if (trabajando)
                    const Padding(
                      padding: EdgeInsets.all(20),

                      child: Center(
                        child: CircularProgressIndicator(
                          color: ArenaColores.dorado,
                        ),
                      ),
                    ),

                  for (final mensaje in mensajes) ...[
                    const SizedBox(height: 10),

                    ArenaPanel(
                      child: SelectableText(
                        mensaje,

                        style: TextStyle(
                          color: mensaje.startsWith('ERROR')
                              ? Colors.red
                              : mensaje.startsWith('CORRECTO')
                              ? Colors.green
                              : ArenaColores.negro,

                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],

                const SizedBox(height: 20),

                TextButton(
                  onPressed: trabajando
                      ? null
                      : () async {
                          await FirebaseAuth.instance.signOut();
                        },

                  child: const Text(
                    'CERRAR SESIÓN',

                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
