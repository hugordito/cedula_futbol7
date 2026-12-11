import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'modo_catalogo_firebase.dart';
import 'selector_torneo_categoria.dart';
import 'motor_expulsiones.dart';
import 'disciplina_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  ModoCatalogoFirebase.activo = true;

  runApp(const PruebaDisciplinaApp());
}

class PruebaDisciplinaApp extends StatelessWidget {
  const PruebaDisciplinaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Disciplina Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaDisciplina(rol: rol),
      ),
    );
  }
}

class PantallaDisciplina extends StatefulWidget {
  final RolArena rol;

  const PantallaDisciplina({super.key, required this.rol});

  @override
  State<PantallaDisciplina> createState() => _PantallaDisciplinaState();
}

class _PantallaDisciplinaState extends State<PantallaDisciplina> {
  final campos = <String, TextEditingController>{
    'torneo': TextEditingController(),
    'categoria': TextEditingController(),
  };

  List<SancionArena> sanciones = [];

  bool cargando = false;
  bool consultado = false;
  bool mostrarCumplidas = false;

  String? error;

  String get torneo => campos['torneo']!.text.trim();

  String get categoria => campos['categoria']!.text.trim();

  Future<void> seleccionar(bool desdeCategoria) async {
    if (cargando) return;

    try {
      await PermisosArena.exigirAdministrador();

      if (!mounted) return;

      await SelectorTorneoCategoria.seleccionar(
        context: context,
        campos: campos,
        desdeCategoria: desdeCategoria,
        onCamposActualizados: () {
          if (!mounted) return;

          setState(() {
            sanciones = [];
            consultado = false;
            error = null;
          });
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => error = '$e');
    }
  }

  // ==========================================
  // CONSULTAR
  // ==========================================

  Future<void> consultar() async {
    if (cargando || torneo.isEmpty || categoria.isEmpty) {
      return;
    }

    setState(() {
      cargando = true;
      error = null;
      consultado = false;
      sanciones = [];
    });

    try {
      final resultado = await DisciplinaFirebase.cargarSanciones(
        torneo: torneo,
        categoria: categoria,
        soloActivas: false,
      );

      if (!mounted) return;

      setState(() {
        sanciones = resultado;
        consultado = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = '$e');
    } finally {
      if (mounted) {
        setState(() => cargando = false);
      }
    }
  }

  // ==========================================
  // ASIGNAR PARTIDOS
  // ==========================================

  Future<void> asignar(SancionArena sancion) async {
    if (cargando || !sancion.pendienteAsignacion) {
      return;
    }

    final formulario = GlobalKey<FormState>();

    int cantidad = 1;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('ASIGNAR SUSPENSIÓN'),
        content: Form(
          key: formulario,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(sancion.expulsion.nombre),
              Text(sancion.expulsion.equipo),
              const SizedBox(height: 15),

              TextFormField(
                initialValue: '1',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Partidos de suspensión',
                  border: OutlineInputBorder(),
                ),
                validator: (valor) {
                  final numero = int.tryParse(valor?.trim() ?? '');

                  if (numero == null || numero < 1 || numero > 99) {
                    return 'Introduce de 1 a 99.';
                  }

                  cantidad = numero;

                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogo, false),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () {
              if (formulario.currentState?.validate() ?? false) {
                Navigator.pop(dialogo, true);
              }
            },
            child: const Text('ASIGNAR'),
          ),
        ],
      ),
    );

    if (!mounted || confirmar != true) return;

    setState(() {
      cargando = true;
      error = null;
    });

    try {
      await DisciplinaFirebase.asignar(sancion: sancion, partidos: cantidad);

      if (!mounted) return;

      setState(() => cargando = false);

      await consultar();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        cargando = false;
        error = '$e';
      });
    }
  }

  // ==========================================
  // TARJETA DE SANCION
  // ==========================================

  Widget tarjeta(SancionArena sancion) {
    final expulsion = sancion.expulsion;

    final estado = sancion.pendienteAsignacion
        ? 'PENDIENTE DE ASIGNACIÓN'
        : sancion.cumplida
        ? 'SANCIÓN CUMPLIDA'
        : 'SUSPENDIDO';

    final color = sancion.cumplida ? Colors.green : ArenaColores.rojo;

    return ArenaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            expulsion.nombre.toUpperCase(),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
          ),

          Text('Equipo: ${expulsion.equipo}'),
          Text('Jornada: ${expulsion.jornada}'),

          const Divider(),

          Text(
            estado,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 10),

          Text(
            'Asignados: '
            '${sancion.partidosAsignados ?? "-"}',
          ),

          Text(
            'Cumplidos: '
            '${sancion.partidosCumplidos.length}',
          ),

          Text(
            'Pendientes: '
            '${sancion.partidosPendientes ?? "-"}',
          ),

          if (sancion.pendienteAsignacion) ...[
            const SizedBox(height: 12),

            ElevatedButton.icon(
              onPressed: cargando ? null : () => asignar(sancion),
              icon: const Icon(Icons.gavel),
              label: const Text('ASIGNAR SUSPENSIÓN'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  void dispose() {
    for (final campo in campos.values) {
      campo.dispose();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visibles = sanciones
        .where((s) => mostrarCumplidas || s.bloqueado)
        .toList();

    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'DISCIPLINA FIREBASE - PRUEBAS'),

      body: ArenaFondo(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),

            child: ListView(
              padding: const EdgeInsets.all(20),

              children: [
                const ArenaTextoMetalico(
                  texto: 'EXPULSIONES Y SUSPENSIONES',
                  tamano: 24,
                  dorado: true,
                ),

                const SizedBox(height: 15),

                const ArenaPanel(
                  child: Text(
                    'SANCIONES DE PRUEBA. '
                    'No modifican los resultados '
                    'ni las plantillas oficiales.',
                    textAlign: TextAlign.center,
                  ),
                ),

                const SizedBox(height: 15),

                if (widget.rol != RolArena.administrador)
                  const ArenaPanel(
                    child: Text(
                      'ACCESO RESTRINGIDO',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  ElevatedButton(
                    onPressed: cargando ? null : () => seleccionar(false),
                    child: const Text('SELECCIONAR TORNEO'),
                  ),

                  ElevatedButton(
                    onPressed: cargando ? null : () => seleccionar(true),
                    child: const Text('SELECCIONAR CATEGORÍA'),
                  ),

                  const SizedBox(height: 10),

                  ArenaPanel(
                    child: Text(
                      'Torneo: $torneo\n'
                      'Categoría: $categoria',
                    ),
                  ),

                  const SizedBox(height: 10),

                  ElevatedButton.icon(
                    onPressed: cargando || torneo.isEmpty || categoria.isEmpty
                        ? null
                        : consultar,
                    icon: const Icon(Icons.refresh),
                    label: const Text('ACTUALIZAR SANCIONES'),
                  ),

                  ArenaPanel(
                    child: SwitchListTile(
                      title: const Text('Mostrar sanciones cumplidas'),
                      value: mostrarCumplidas,
                      onChanged: cargando
                          ? null
                          : (valor) {
                              setState(() {
                                mostrarCumplidas = valor;
                              });
                            },
                    ),
                  ),

                  if (cargando)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: ArenaColores.dorado,
                        ),
                      ),
                    ),

                  if (error != null)
                    ArenaPanel(
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),

                  if (consultado && visibles.isEmpty)
                    const ArenaPanel(
                      child: Text(
                        'No hay sanciones para mostrar.',
                        textAlign: TextAlign.center,
                      ),
                    ),

                  for (final sancion in visibles) ...[
                    const SizedBox(height: 12),
                    tarjeta(sancion),
                  ],
                ],

                const SizedBox(height: 20),

                TextButton(
                  onPressed: cargando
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
