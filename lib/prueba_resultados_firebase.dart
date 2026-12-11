import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'modo_catalogo_firebase.dart';
import 'selector_torneo_categoria.dart';
import 'resultados_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  ModoCatalogoFirebase.activo = true;

  runApp(const PruebaResultadosApp());
}

class PruebaResultadosApp extends StatelessWidget {
  const PruebaResultadosApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Resultados Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaPruebaResultados(rol: rol),
      ),
    );
  }
}

// ==============================================
// PANTALLA DE PRUEBAS
// ==============================================

class PantallaPruebaResultados extends StatefulWidget {
  final RolArena rol;

  const PantallaPruebaResultados({super.key, required this.rol});

  @override
  State<PantallaPruebaResultados> createState() =>
      _PantallaPruebaResultadosState();
}

class _PantallaPruebaResultadosState extends State<PantallaPruebaResultados> {
  final campos = <String, TextEditingController>{
    'torneo': TextEditingController(),
    'categoria': TextEditingController(),
  };

  ResultadoConsultaFirebase? resultado;

  bool cargando = false;

  String? error;

  String get torneo => campos['torneo']!.text.trim();

  String get categoria => campos['categoria']!.text.trim();

  // ============================================
  // SELECCIONAR CLASIFICACION
  // ============================================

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
            resultado = null;
            error = null;
          });
        },
      );
    } catch (e) {
      if (!mounted) return;

      setState(() => error = '$e');
    }
  }

  // ============================================
  // CONSULTAR FIREBASE
  // ============================================

  Future<void> consultar() async {
    if (cargando || torneo.isEmpty || categoria.isEmpty) {
      return;
    }

    setState(() {
      cargando = true;
      resultado = null;
      error = null;
    });

    try {
      final datos = await ResultadosFirebase.consultar(
        torneo: torneo,
        categoria: categoria,
      );

      if (!mounted) return;

      setState(() {
        resultado = datos;
        cargando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        cargando = false;
        error = 'No se pudieron calcular los resultados: $e';
      });
    }
  }

  // ============================================
  // TABLA DE POSICIONES
  // ============================================

  Widget tablaPosiciones(ResultadoConsultaFirebase datos) {
    return ArenaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'TABLA DE POSICIONES',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),

          const Divider(),

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('POS')),
                DataColumn(label: Text('EQUIPO')),
                DataColumn(label: Text('PJ')),
                DataColumn(label: Text('PG')),
                DataColumn(label: Text('PE')),
                DataColumn(label: Text('PP')),
                DataColumn(label: Text('GF')),
                DataColumn(label: Text('GC')),
                DataColumn(label: Text('DG')),
                DataColumn(label: Text('PTS')),
              ],
              rows: [
                for (final fila in datos.posiciones)
                  DataRow(
                    cells: [
                      DataCell(Text('${fila.posicion}')),
                      DataCell(Text(fila.nombre)),
                      DataCell(Text('${fila.jugados}')),
                      DataCell(Text('${fila.ganados}')),
                      DataCell(Text('${fila.empatados}')),
                      DataCell(Text('${fila.perdidos}')),
                      DataCell(Text('${fila.golesFavor}')),
                      DataCell(Text('${fila.golesContra}')),
                      DataCell(Text('${fila.diferenciaGoles}')),
                      DataCell(Text('${fila.puntos}')),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // TABLA DE GOLEO
  // ============================================

  Widget tablaGoleo(ResultadoConsultaFirebase datos) {
    final filas = datos.goleo.filas.take(5);

    return ArenaPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'GOLEO INDIVIDUAL - TOP 5',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),

          const Divider(),

          if (filas.isEmpty)
            const Text(
              'No hay goles individuales registrados.',
              textAlign: TextAlign.center,
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('JUGADOR')),
                  DataColumn(label: Text('EQUIPO')),
                  DataColumn(label: Text('GOLES')),
                ],
                rows: [
                  for (final fila in filas)
                    DataRow(
                      cells: [
                        DataCell(Text(fila.nombre)),
                        DataCell(Text(fila.equipo)),
                        DataCell(Text('${fila.goles}')),
                      ],
                    ),
                ],
              ),
            ),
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
    final datos = resultado;

    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'RESULTADOS FIREBASE - PRUEBAS'),

      body: ArenaFondo(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1050),

            child: ListView(
              padding: const EdgeInsets.all(20),

              children: [
                const ArenaTextoMetalico(
                  texto: 'ESTADÍSTICAS FIREBASE',
                  tamano: 25,
                  dorado: true,
                ),

                const SizedBox(height: 20),

                const ArenaPanel(
                  child: Text(
                    'ENTORNO DE PRUEBA. '
                    'Los resultados no son oficiales. '
                    'No se modifican temporadas ni sanciones.',
                    textAlign: TextAlign.center,
                  ),
                ),

                const SizedBox(height: 16),

                if (widget.rol != RolArena.administrador)
                  const ArenaPanel(
                    child: Text(
                      'ACCESO RESTRINGIDO. '
                      'Solo el administrador puede '
                      'consultar estadísticas.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  ElevatedButton.icon(
                    onPressed: cargando ? null : () => seleccionar(false),
                    icon: const Icon(Icons.emoji_events),
                    label: const Text('SELECCIONAR TORNEO'),
                  ),

                  ElevatedButton.icon(
                    onPressed: cargando ? null : () => seleccionar(true),
                    icon: const Icon(Icons.groups),
                    label: const Text('SELECCIONAR CATEGORÍA'),
                  ),

                  const SizedBox(height: 12),

                  ArenaPanel(
                    child: Text(
                      'Torneo: $torneo\n'
                      'Categoría: $categoria',
                    ),
                  ),

                  const SizedBox(height: 12),

                  ElevatedButton.icon(
                    onPressed: cargando || torneo.isEmpty || categoria.isEmpty
                        ? null
                        : consultar,
                    icon: const Icon(Icons.refresh),
                    label: Text(
                      cargando ? 'CONSULTANDO...' : 'ACTUALIZAR ESTADÍSTICAS',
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
                        style: const TextStyle(color: ArenaColores.rojo),
                      ),
                    ),

                  if (datos != null) ...[
                    const SizedBox(height: 18),

                    ArenaPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'RESULTADOS RECUPERADOS',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),

                          const SizedBox(height: 10),

                          Text('Partidos: ${datos.partidos.length}'),

                          Text('Defaults: ${datos.defaults}'),

                          Text('Equipos: ${datos.posiciones.length}'),

                          if (datos.posiblesDuplicados > 0)
                            Text(
                              'Posibles encuentros repetidos: '
                              '${datos.posiblesDuplicados}. '
                              'Requieren revisión.',
                              style: const TextStyle(color: ArenaColores.rojo),
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    tablaPosiciones(datos),

                    const SizedBox(height: 18),

                    tablaGoleo(datos),
                  ],
                ],

                const SizedBox(height: 18),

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
