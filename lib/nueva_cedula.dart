import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambiente_resultados_firebase.dart';
import 'cargar_equipo.dart';
import 'registro_shootouts.dart';
import 'cedula_tactil.dart';
import 'arena_estilo.dart';
import 'almacen_tablas.dart';
import 'modo_catalogo_firebase.dart';
import 'cedulas_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'equipos_firebase.dart';
import 'identidad_jugador.dart';
import 'marcador_default.dart';
import 'motor_tablas.dart';
import 'motor_expulsiones.dart';
import 'control_disciplinario.dart';

class NuevaCedula extends StatefulWidget {
  const NuevaCedula({super.key});

  @override
  State<NuevaCedula> createState() => _NuevaCedulaState();
}

class _NuevaCedulaState extends State<NuevaCedula> {
  final Map<String, TextEditingController> campos = {
    'ciudad': TextEditingController(),
    'torneo': TextEditingController(),
    'cancha': TextEditingController(),
    'fecha': TextEditingController(),
    'hora': TextEditingController(),
    'jornada': TextEditingController(),
    'categoria': TextEditingController(),
    'rama': TextEditingController(),
    'arbitro': TextEditingController(),
    'observaciones': TextEditingController(),
    'dtLocal': TextEditingController(),
    'atLocal': TextEditingController(),
    'dtVisitante': TextEditingController(),
    'atVisitante': TextEditingController(),
  };

  Map<String, dynamic>? equipoLocal;
  Map<String, dynamic>? equipoVisitante;

  final jugadoresNuevos = <String, List<Map<String, dynamic>>>{
    'local': [],
    'visitante': [],
  };

  List<Map<String, dynamic>> eventos = [];
  List<Map<String, dynamic>> shootouts = [];
  List<Map<String, dynamic>> faltasBloques = [];
  List<Map<String, dynamic>> marcasVisuales = [];

  Map<String, String> firmas = {};

  bool cargando = true;
  bool guardando = false;
  bool editandoMarcador = false;
  List<SancionArena> suspendidos = [];
  int? temporadaCedula;

  String? bloqueoJugador(String lado, int numero) {
    final equipo = lado == 'local' ? equipoLocal : equipoVisitante;
    if (equipo == null) return null;
    final plantilla = (equipo['jugadores'] as List?) ?? [];
    for (final jugador in plantilla.whereType<Map>()) {
      if (int.tryParse('${jugador['numero']}') != numero) continue;
      final sanciones = suspendidos.where((s) => s.bloqueado &&
          s.expulsion.equipoId == '${equipo['id']}' &&
          s.expulsion.jugadorId == '${jugador['id']}').toList();
      if (sanciones.isEmpty) return null;
      final nombre = jugador['nombre'];
      if (sanciones.any((s) => s.pendienteAsignacion)) {
        return '$nombre: expulsado, pendiente de sanción.';
      }
      final pendientes = sanciones.map((s) => s.partidosPendientes ?? 0)
          .reduce((a, b) => a > b ? a : b);
      return '$nombre: suspendido ($pendientes partidos pendientes).';
    }
    return null;
  }

  // ==============================================
  // MARCADOR ADMINISTRATIVO POR DEFAULT
  // ==============================================

  MarcadorDefault marcadorAdministrativo =
  const MarcadorDefault.automatico();

  bool get porDefault => marcadorAdministrativo.activo;

  bool get hayGolesOShootouts =>
      eventos.any((e) => e['tipo'] == 'gol') ||
          shootouts.isNotEmpty;

  final String idCedula = ModoCatalogoFirebase.activo
      ? CedulasFirebase.nuevoId()
      : DateTime.now().microsecondsSinceEpoch.toString();

  String? error;

  String dato(String clave) =>
      campos[clave]?.text.trim() ?? '';

  String normalizar(String texto) =>
      texto.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  bool perteneceAlPartido(Map<String, dynamic>? equipo) {
    if (equipo == null ||
        dato('torneo').isEmpty ||
        dato('categoria').isEmpty) {
      return false;
    }

    return normalizar(equipo['torneo']?.toString() ?? '') ==
        normalizar(dato('torneo')) &&
        normalizar(equipo['categoria']?.toString() ?? '') ==
            normalizar(dato('categoria'));
  }

  // ==============================================
  // LIMPIAR REGISTROS CUANDO CAMBIAN LOS EQUIPOS
  // ==============================================

  void limpiarRegistrosDelPartido() {
    marcadorAdministrativo =
    const MarcadorDefault.automatico();

    suspendidos = [];
    temporadaCedula = null;
    jugadoresNuevos['local']!.clear();
    jugadoresNuevos['visitante']!.clear();

    eventos = [];
    shootouts = [];
    faltasBloques = [];
    marcasVisuales = [];
    firmas = {};
  }

  @override
  void initState() {
    super.initState();
    cargarEquipos();
  }

  // Si se cambió el torneo o la categoría,
  // nunca mostrar ni conservar equipos que
  // pertenecen a otra combinación.

  void actualizarCampos() {
    setState(() {
      if ((equipoLocal != null &&
          !perteneceAlPartido(equipoLocal)) ||
          (equipoVisitante != null &&
              !perteneceAlPartido(equipoVisitante))) {
        equipoLocal = null;
        equipoVisitante = null;

        limpiarRegistrosDelPartido();
      }
    });
  }

  // ==============================================
  // CONTADORES DE ACONTECIMIENTOS
  // ==============================================

  int contar(String lado, String tipo) {
    final eventosContados = eventos
        .where(
          (item) =>
      item['lado'] == lado &&
          item['tipo'] == tipo,
    )
        .length;

    if (tipo != 'falta') return eventosContados;

    return eventosContados +
        faltasBloques
            .where((item) => item['lado'] == lado)
            .length;
  }

  int shootoutsAcertados(String lado) => shootouts
      .where(
        (intento) =>
    intento['lado'] == lado &&
        intento['resultado'] == 'gol',
  )
      .length;

  void mensaje(String texto) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(texto)),
    );
  }

  // ==============================================
  // ALTA TÁCTIL DE JUGADORES
  // ==============================================

  // El jugador se añade a la copia de la plantilla
  // del partido.
  // No se escribe todavía en SharedPreferences.

  void agregarJugadorCedula(
      String lado,
      Map<String, dynamic> jugador,
      ) {
    if (guardando || cargando || !mounted) return;

    if (lado != 'local' && lado != 'visitante') {
      return;
    }

    final equipo =
    lado == 'local' ? equipoLocal : equipoVisitante;

    if (equipo == null || !perteneceAlPartido(equipo)) {
      return;
    }

    final plantilla =
    ((equipo['jugadores'] as List?) ?? [])
        .map((j) => Map<String, dynamic>.from(j as Map))
        .toList();

    final numero = int.tryParse('${jugador['numero']}');

    final nombre =
        jugador['nombre']?.toString().trim() ?? '';

    if (numero == null ||
        numero < 1 ||
        numero > 99 ||
        nombre.isEmpty) {
      mensaje(
        'Completa el nombre y un número del 1 al 99.',
      );
      return;
    }

    if (plantilla.length >= 20) {
      mensaje('El equipo ya tiene 20 jugadores.');
      return;
    }

    if (plantilla.any(
          (j) => int.tryParse('${j['numero']}') == numero,
    )) {
      mensaje('Ese número ya está registrado.');
      return;
    }

    final nuevo = <String, dynamic>{
      'id': IdentidadJugador.nueva(),
      'numero': numero,
      'nombre': nombre,
    };

    final actualizado = <String, dynamic>{
      ...equipo,
      'jugadores': [...plantilla, nuevo],
    };

    setState(() {
      jugadoresNuevos[lado]!.add(nuevo);

      if (lado == 'local') {
        equipoLocal = actualizado;
      } else {
        equipoVisitante = actualizado;
      }
    });

    mensaje(
      ModoCatalogoFirebase.activo
          ? (AmbienteResultadosFirebase.produccion
          ? 'Jugador agregado. Se guardará en el equipo al confirmar la cédula.'
          : 'Jugador agregado solo a la cédula de prueba.')
          : 'Jugador agregado a la cédula. '
          'Se guardará al confirmar el partido.',
    );
  }

  // ==============================================
  // CARGAR EQUIPOS
  // ==============================================

  Future<void> cargarEquipos() async {
    if (!mounted) return;

    setState(() {
      cargando = true;
      error = null;
    });

    try {
      final prefs = SharedPreferencesAsync();

      final equipos = ModoCatalogoFirebase.activo
          ? await EquiposFirebase.cargarEquipos()
          : await AlmacenTablas.cargarEquipos();

      final textoSeleccion =
      await prefs.getString(ModoCatalogoFirebase.activo
          ? AmbienteResultadosFirebase.seleccion : 'partido_equipos');

      Map<String, dynamic>? local;
      Map<String, dynamic>? visitante;

      if (textoSeleccion != null) {
        final seleccion = Map<String, dynamic>.from(
          jsonDecode(textoSeleccion) as Map,
        );

        final idLocal = seleccion['localId']?.toString();

        final idVisitante =
        seleccion['visitanteId']?.toString();

        for (final equipo in equipos) {
          if (equipo['id']?.toString() == idLocal &&
              perteneceAlPartido(equipo)) {
            local = equipo;
          }

          if (equipo['id']?.toString() == idVisitante &&
              perteneceAlPartido(equipo)) {
            visitante = equipo;
          }
        }
      }

      EstadoDisciplinaLeido? estadoFirebase;
      var sanciones = <SancionArena>[];
      if (local != null || visitante != null) {
        if (ModoCatalogoFirebase.activo) {
          estadoFirebase = await EstadoDisciplinaFirebase.cargarEstado(
            torneo: dato('torneo'), categoria: dato('categoria'),
          );
          if (temporadaCedula != null && temporadaCedula != estadoFirebase.temporada) {
            throw const FormatException('La temporada cambió. Sal de esta cédula y abre una nueva.');
          }
          sanciones = estadoFirebase.sanciones.where((s) => s.bloqueado).toList();
        } else {
          sanciones = await AlmacenTablas.cargarSuspendidos(
            torneo: dato('torneo'), categoria: dato('categoria'),
          );
        }
      }
      if (!mounted) return;

      final cambiaron =
          equipoLocal?['id'] != local?['id'] ||
              equipoVisitante?['id'] != visitante?['id'];

      setState(() {
        // Si se vuelve a seleccionar la misma pareja,
        // conservar altas pendientes.

        if (cambiaron || jugadoresNuevos['local']!.isEmpty) {
          equipoLocal = local;
        }

        if (cambiaron ||
            jugadoresNuevos['visitante']!.isEmpty) {
          equipoVisitante = visitante;
        }

        if (cambiaron) {
          limpiarRegistrosDelPartido();
        }

        suspendidos = sanciones;
        temporadaCedula = estadoFirebase?.temporada;
        cargando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        cargando = false;
        error = 'No se pudieron cargar equipos: $e';
      });
    }
  }

  Future<void> actualizarSuspendidosFirebase() async {
    if (!ModoCatalogoFirebase.activo || cargando || guardando ||
        equipoLocal == null || equipoVisitante == null) {
      return;
    }
    setState(() => cargando = true);
    try {
      final estado = await EstadoDisciplinaFirebase.cargarEstado(
        torneo: dato('torneo'), categoria: dato('categoria'),
      );
      if (!mounted) return;
      if (temporadaCedula != estado.temporada) {
        throw const FormatException('La temporada cambió. Sal de esta cédula y abre una nueva.');
      }
      setState(() {
        suspendidos = estado.sanciones.where((s) => s.bloqueado).toList();
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = 'No se pudieron verificar las suspensiones: $e');
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  // ==============================================
  // SELECCIONAR EQUIPOS
  // ==============================================

  Future<void> seleccionarEquipos() async {
    final torneo = dato('torneo');
    final categoria = dato('categoria');

    if (torneo.isEmpty) {
      mensaje(
        'Primero toca TORNEO en la hoja y selecciona uno',
      );
      return;
    }

    if (categoria.isEmpty) {
      mensaje('Primero selecciona la CATEGORÍA en la hoja');
      return;
    }

    if (ModoCatalogoFirebase.activo && !CedulasFirebase.esTorneoPrueba(torneo)) {
      mensaje('Selecciona un torneo habilitado en este entorno.');
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (context) => CargarEquipo(
          torneo: torneo,
          categoria: categoria,
        ),
      ),
    );

    if (!mounted) return;

    await cargarEquipos();
  }

  // ==============================================
  // EDITAR MARCADOR POR DEFAULT
  // ==============================================

  // El resultado administrativo no crea eventos
  // de gol ni modifica los contadores individuales.

  Future<void> editarMarcadorDefault() async {
    if (!mounted ||
        guardando ||
        cargando ||
        editandoMarcador) {
      return;
    }

    // Verificar que ambos equipos estén seleccionados
    // y pertenezcan a la clasificación actual.

    if (!perteneceAlPartido(equipoLocal) ||
        !perteneceAlPartido(equipoVisitante)) {
      mensaje(
        'Primero selecciona los dos equipos '
            'del torneo y categoría.',
      );
      return;
    }

    final idLocal = equipoLocal!['id'];
    final idVisitante = equipoVisitante!['id'];

    if (idLocal == null ||
        idVisitante == null ||
        idLocal == idVisitante) {
      mensaje('Selecciona dos equipos diferentes.');
      return;
    }

    // No eliminar automáticamente acontecimientos
    // previamente registrados.

    if (!porDefault && hayGolesOShootouts) {
      mensaje(
        'Elimina los goles individuales y shootouts '
            'antes de registrar un default.',
      );
      return;
    }

    final torneo = normalizar(dato('torneo'));
    final categoria = normalizar(dato('categoria'));

    // Evitar que se abran varios diálogos
    // al tocar repetidamente el marcador.

    editandoMarcador = true;

    try {
      final resultado = await MarcadorDefault.mostrar(
        context: context,
        nombreLocal:
        (equipoLocal!['nombre'] ?? 'LOCAL').toString(),
        nombreVisitante:
        (equipoVisitante!['nombre'] ?? 'VISITANTE')
            .toString(),
        actual: marcadorAdministrativo,
      );

      // Cancelar no modifica el marcador existente.

      if (!mounted ||
          guardando ||
          cargando ||
          resultado == null) {
        return;
      }

      // Comprobar que los equipos y la clasificación
      // no hayan cambiado mientras estaba abierto.

      if (equipoLocal?['id'] != idLocal ||
          equipoVisitante?['id'] != idVisitante ||
          normalizar(dato('torneo')) != torneo ||
          normalizar(dato('categoria')) != categoria) {
        return;
      }

      if (resultado.activo && hayGolesOShootouts) {
        mensaje(
          'Un default no puede contener goles '
              'individuales ni shootouts.',
        );
        return;
      }

      // Si resultado.activo es false, se recupera
      // el marcador automático.

      setState(() {
        marcadorAdministrativo = resultado;
      });
    } finally {
      editandoMarcador = false;
    }
  }

  // ==============================================
  // REGISTRAR SHOOTOUTS
  // ==============================================

  Future<void> abrirShootouts() async {
    // Mantener el apartado de shootouts, pero no
    // permitir registrar intentos durante un default.

    if (porDefault) {
      mensaje(
        'Un partido por default no requiere shootouts.',
      );
      return;
    }

    if (equipoLocal == null || equipoVisitante == null) {
      mensaje('Primero selecciona los equipos');
      return;
    }

    final resultado =
    await Navigator.push<List<Map<String, dynamic>>>(
      context,
      MaterialPageRoute<List<Map<String, dynamic>>>(
        builder: (context) => RegistroShootouts(
          equipoLocal: equipoLocal!,
          equipoVisitante: equipoVisitante!,
          intentosIniciales: shootouts,
          bloqueoJugador: bloqueoJugador,
        ),
      ),
    );

    if (!mounted || resultado == null || porDefault) {
      return;
    }

    setState(() => shootouts = resultado);
  }

  // ==============================================
  // GUARDAR CÉDULA DEFINITIVA
  // ==============================================

  Future<void> guardarDefinitiva() async {
    if (guardando || cargando || editandoMarcador) {
      return;
    }

    if (dato('torneo').isEmpty ||
        dato('categoria').isEmpty) {
      mensaje('Selecciona el torneo y la categoría');
      return;
    }

    if (equipoLocal == null || equipoVisitante == null) {
      mensaje('Selecciona los dos equipos');
      return;
    }

    if (!perteneceAlPartido(equipoLocal) ||
        !perteneceAlPartido(equipoVisitante)) {
      mensaje(
        'Los equipos deben pertenecer al torneo '
            'y categoría elegidos',
      );
      return;
    }

    if (equipoLocal!['id'] == equipoVisitante!['id']) {
      mensaje('Los equipos deben ser diferentes');
      return;
    }

    if (dato('fecha').isEmpty) {
      mensaje('Completa la fecha');
      return;
    }

    // ============================================
    // OBTENER EL MARCADOR OFICIAL
    // ============================================

    try {
      ControlDisciplinario.validarTarjetas(eventos);
    } on FormatException catch (e) {
      mensaje(e.message);
      return;
    }
    final esDefault = porDefault;

    // Cuando existe un default se utilizan
    // los goles administrativos.
    // En partidos normales se cuentan los eventos.

    final gl = marcadorAdministrativo.local ??
        contar('local', 'gol');

    final gv = marcadorAdministrativo.visitante ??
        contar('visitante', 'gol');

    final sl = shootoutsAcertados('local');
    final sv = shootoutsAcertados('visitante');

    // ============================================
    // VALIDAR PARTIDO POR DEFAULT
    // ============================================

    if (esDefault) {
      if (!MotorTablas.marcadorDefaultValido(
        golesLocal: gl,
        golesVisitante: gv,
      )) {
        mensaje(
          'El marcador por default debe ser 2-0 o 0-2.',
        );
        return;
      }

      if (hayGolesOShootouts) {
        mensaje(
          'Un default no puede contener goles '
              'individuales ni shootouts.',
        );
        return;
      }
    }

    // ============================================
    // CONSERVAR VALIDACIÓN DE PARTIDOS NORMALES
    // ============================================

    if (gl == gv && sl == sv) {
      mensaje(
        'El partido está empatado. '
            'Define un ganador por shootouts.',
      );
      return;
    }

    setState(() => guardando = true);

    try {
      final confirmar =
      await mostrarDialogoConfirmacionDefinitiva(
        golesLocal: gl,
        golesVisitante: gv,
        shootoutsLocal: sl,
        shootoutsVisitante: sv,
        porDefault: esDefault,
      );

      if (!mounted || !confirmar) return;

      // ==========================================
      // DOCUMENTO COMPLETO DE LA CÉDULA
      // ==========================================

      final nuevaCedula = <String, dynamic>{
        'id': idCedula,
        'estado': 'definitiva',
        'creadaEn': DateTime.now().toIso8601String(),

        for (final entrada in campos.entries)
          entrada.key: entrada.value.text.trim(),

        'equipoLocal': equipoLocal,
        'equipoVisitante': equipoVisitante,

        'eventos': eventos,
        'shootouts': shootouts,
        'faltasBloques': faltasBloques,
        'marcasVisuales': marcasVisuales,

        'firmas': Map<String, String>.from(firmas),

        // Indicador administrativo.

        'porDefault': esDefault,

        // Marcador oficial.

        'golesLocal': gl,
        'golesVisitante': gv,

        'faltasLocal': contar('local', 'falta'),
        'faltasVisitante': contar('visitante', 'falta'),

        'shootoutsGolLocal': sl,
        'shootoutsGolVisitante': sv,
      };

      // Conservar el sistema de almacenamiento,
      // permisos, altas de jugadores y protección
      // contra resultados duplicados.

      if (ModoCatalogoFirebase.activo && temporadaCedula == null) {
        throw const FormatException('Carga nuevamente los equipos para verificar la temporada.');
      }
      final registrado = ModoCatalogoFirebase.activo
          ? await CedulasFirebase.guardarPrueba(
        nuevaCedula,
        temporadaEsperada: temporadaCedula!,
        jugadoresNuevos: jugadoresNuevos,
      )
          : await AlmacenTablas.registrarDefinitiva(
        nuevaCedula, jugadoresNuevos: jugadoresNuevos,
      );

      if (!mounted) return;

      if (ModoCatalogoFirebase.activo) {
        mensaje(AmbienteResultadosFirebase.produccion
            ? 'Cédula guardada correctamente.'
            : 'Cédula de prueba guardada en Firebase.');
      } else if (!registrado) {
        mensaje(
          'Esta cédula ya estaba registrada. '
              'No se duplicaron los puntos.',
        );
      }

      Navigator.pop(context, true);
    } catch (e) {
      mensaje('Error al guardar cédula: $e');
    } finally {
      if (mounted) {
        setState(() => guardando = false);
      }
    }
  }

  // ==============================================
  // DIÁLOGO DE CONFIRMACIÓN DEFINITIVA
  // ESTILO ARENA MOUSTACHE
  // ==============================================

  Future<bool> mostrarDialogoConfirmacionDefinitiva({
    required int golesLocal,
    required int golesVisitante,
    required int shootoutsLocal,
    required int shootoutsVisitante,
    required bool porDefault,
  }) async {
    const dorado = Color(0xFFE8BD62);

    final nombreLocal =
    (equipoLocal?['nombre'] ?? 'LOCAL').toString();

    final nombreVisitante =
    (equipoVisitante?['nombre'] ?? 'VISITANTE')
        .toString();

    final resultado = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogo) => Dialog(
        backgroundColor: Colors.transparent,

        insetPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 24,
        ),

        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: 600,
          ),

          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),

              border: Border.all(
                color: dorado,
                width: 1.5,
              ),

              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF5C141B),
                  Color(0xFF150B10),
                ],
              ),

              boxShadow: const [
                BoxShadow(
                  color: Colors.black54,
                  blurRadius: 22,
                  offset: Offset(0, 8),
                ),
              ],
            ),

            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),

              child: Column(
                mainAxisSize: MainAxisSize.min,

                crossAxisAlignment:
                CrossAxisAlignment.stretch,

                children: [
                  const Icon(
                    Icons.verified_outlined,
                    color: dorado,
                    size: 42,
                  ),

                  const SizedBox(height: 10),

                  const ArenaTextoMetalico(
                    texto: 'GUARDAR RESULTADO DEFINITIVO',
                    tamano: 22,
                    dorado: true,
                  ),

                  const SizedBox(height: 10),

                  Text(
                    porDefault
                        ? 'RESULTADO POR DEFAULT. '
                        'No se asignarán goles individuales.'
                        : 'Verifica el marcador antes de confirmar.',

                    textAlign: TextAlign.center,

                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                    ),
                  ),

                  const SizedBox(height: 20),

                  Container(
                    padding: const EdgeInsets.all(14),

                    decoration: BoxDecoration(
                      color: const Color(0xFF181519),

                      borderRadius:
                      BorderRadius.circular(14),

                      border: Border.all(
                        color: dorado.withValues(
                          alpha: 0.65,
                        ),
                      ),
                    ),

                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _equipoConfirmacion(
                                'LOCAL',
                                nombreLocal,
                                golesLocal,
                              ),
                            ),

                            const Padding(
                              padding:
                              EdgeInsets.symmetric(
                                horizontal: 8,
                              ),

                              child: Text(
                                '–',
                                style: TextStyle(
                                  color: dorado,
                                  fontSize: 28,
                                  fontWeight:
                                  FontWeight.w900,
                                ),
                              ),
                            ),

                            Expanded(
                              child: _equipoConfirmacion(
                                'VISITANTE',
                                nombreVisitante,
                                golesVisitante,
                              ),
                            ),
                          ],
                        ),

                        if (golesLocal == golesVisitante) ...[
                          const SizedBox(height: 12),

                          const Divider(color: dorado),

                          const SizedBox(height: 6),

                          const Text(
                            'DEFINICIÓN POR SHOOT OUTS',
                            textAlign: TextAlign.center,

                            style: TextStyle(
                              color: dorado,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),

                          const SizedBox(height: 6),

                          Text(
                            '$shootoutsLocal - $shootoutsVisitante',

                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 25,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  Container(
                    padding: const EdgeInsets.all(14),

                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: 0.06,
                      ),

                      borderRadius:
                      BorderRadius.circular(12),

                      border: Border.all(
                        color: Colors.white24,
                      ),
                    ),

                    child: Text(
                      ModoCatalogoFirebase.activo
                          ? (AmbienteResultadosFirebase.produccion
                          ? 'Se guardarán la cédula y sus firmas. El resultado y las sanciones se actualizarán automáticamente. Los jugadores nuevos se registrarán solo en esta cédula.'
                          : 'PRUEBA: se guardará la hoja y sus firmas. Se actualizarán las sanciones de prueba, sin modificar resultados ni plantillas oficiales.')
                          : 'La cédula no podrá editarse '
                          'después de guardar. '
                          'El resultado se incorporará '
                          'automáticamente a la tabla de '
                          'posiciones. Los jugadores nuevos '
                          'se incorporarán a sus equipos.',

                      textAlign: TextAlign.center,

                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  Row(
                    children: [
                      Expanded(
                        child: botonMetalico(
                          texto: 'CANCELAR',
                          icono: Icons.close,
                          acento: const Color(0xFFDCE1E8),
                          altura: 48,
                          onPressed: () =>
                              Navigator.pop(dialogo, false),
                        ),
                      ),

                      const SizedBox(width: 12),

                      Expanded(
                        child: botonMetalico(
                          texto: 'CONFIRMAR',
                          icono: Icons.check,
                          acento: dorado,
                          altura: 48,
                          onPressed: () =>
                              Navigator.pop(dialogo, true),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return resultado ?? false;
  }

  // ==============================================
  // EQUIPOS EN EL DIÁLOGO DE CONFIRMACIÓN
  // ==============================================

  Widget _equipoConfirmacion(
      String lado,
      String nombre,
      int goles,
      ) {
    return Column(
      children: [
        Text(
          lado,

          style: const TextStyle(
            color: Colors.white70,
            fontSize: 11,
            letterSpacing: 1.2,
          ),
        ),

        const SizedBox(height: 5),

        Text(
          nombre.toUpperCase(),

          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,

          style: const TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
        ),

        const SizedBox(height: 8),

        Text(
          '$goles',

          style: const TextStyle(
            color: Color(0xFFE8BD62),
            fontSize: 36,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  // ==============================================
  // LIBERAR CONTROLADORES
  // ==============================================

  @override
  void dispose() {
    for (final controlador in campos.values) {
      controlador.dispose();
    }

    super.dispose();
  }

  // ==============================================
  // BOTÓN METÁLICO CORPORATIVO
  // ==============================================

  Widget botonMetalico({
    required String texto,
    required IconData icono,
    required VoidCallback? onPressed,
    Color acento = ArenaColores.dorado,
    double altura = 43,
  }) {
    return SizedBox(
      height: altura,

      child: Material(
        color: Colors.transparent,

        borderRadius: BorderRadius.circular(12),

        clipBehavior: Clip.antiAlias,

        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),

            border: Border.all(
              color: acento,
              width: 1.3,
            ),

            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,

              colors: [
                Color(0xFF50302E),
                Color(0xFF2D1B1D),
                Color(0xFF100B0D),
              ],
            ),
          ),

          child: InkWell(
            onTap: onPressed,

            splashColor: acento.withValues(
              alpha: 0.22,
            ),

            child: Opacity(
              opacity: onPressed == null ? 0.5 : 1,

              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),

                  child: FittedBox(
                    fit: BoxFit.scaleDown,

                    child: Row(
                      mainAxisSize: MainAxisSize.min,

                      children: [
                        Icon(
                          icono,
                          size: 19,
                          color: acento,
                        ),

                        const SizedBox(width: 8),

                        Text(
                          texto,
                          maxLines: 1,

                          style: TextStyle(
                            color: acento,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,

                            shadows: const [
                              Shadow(
                                color: Colors.black87,
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ==============================================
  // PANTALLA PRINCIPAL DE NUEVA CÉDULA
  // ==============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Los campos de escritura viven en diálogos y hojas modales.
      // Mantener estable la hoja completa al abrir el teclado.
      resizeToAvoidBottomInset: false,
      appBar: const ArenaBarraSuperior(
        titulo: 'NUEVA CÉDULA',
      ),

      body: ArenaFondo(
        child: cargando
            ? const Center(
          child: CircularProgressIndicator(
            color: ArenaColores.dorado,
          ),
        )
            : error != null
            ? Center(
          child: Padding(
            padding: const EdgeInsets.all(20),

            child: ArenaPanel(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  ElevatedButton(onPressed: cargarEquipos, child: const Text('REINTENTAR')),
                ],
              ),
            ),
          ),
        )
            : Column(
          children: [
            if (ModoCatalogoFirebase.activo && !AmbienteResultadosFirebase.produccion)
              ArenaPanel(child: Text(
                '${AmbienteResultadosFirebase.piloto ? "PILOTO" : "PRUEBA"} FIREBASE · Sin efectos oficiales. '
                    'Temporada: ${temporadaCedula ?? "sin seleccionar"}. Usa datos ficticios.',
                textAlign: TextAlign.center,
              )),
            if (ModoCatalogoFirebase.activo && equipoLocal != null && equipoVisitante != null)
              TextButton.icon(
                onPressed: guardando ? null : actualizarSuspendidosFirebase,
                icon: const Icon(Icons.refresh, color: ArenaColores.dorado),
                label: const Text('ACTUALIZAR SUSPENSIONES', style: TextStyle(color: ArenaColores.dorado)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                16,
                12,
                16,
                4,
              ),

              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 260,
                  ),

                  child: SizedBox(
                    width: double.infinity,

                    child: botonMetalico(
                      texto: guardando
                          ? 'GUARDANDO...'
                          : 'GUARDAR CÉDULA',

                      icono: guardando
                          ? Icons.hourglass_top
                          : Icons.save,

                      onPressed: guardando
                          ? null
                          : guardarDefinitiva,
                    ),
                  ),
                ),
              ),
            ),

            const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 5,
              ),

              child: Text(
                'Toca las casillas de la hoja '
                    'para introducir datos y firmas.',

                textAlign: TextAlign.center,

                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,

                  shadows: [
                    Shadow(
                      color: Colors.black,
                      blurRadius: 5,
                    ),
                  ],
                ),
              ),
            ),

            Expanded(
              child: AbsorbPointer(
                absorbing: guardando,

                // Aislar el pintado de la hoja de las animaciones de los modales.
                child: RepaintBoundary(
                  child: CedulaTactil(
                    campos: campos,

                    equipoLocal: equipoLocal,
                    equipoVisitante: equipoVisitante,

                    eventos: eventos,
                    shootouts: shootouts,
                    bloqueoJugador: bloqueoJugador,

                    faltasBloques: faltasBloques,

                    marcasVisuales: marcasVisuales,

                    firmas: firmas,

                    // ==========================
                    // ACTUALIZAR BLOQUES DE FALTAS
                    // ==========================

                    onFaltasBloquesActualizadas:
                        (nuevas) {
                      setState(
                            () => faltasBloques = nuevas,
                      );
                    },

                    // ==========================
                    // MARCAS VISUALES
                    // ==========================

                    onMarcasVisualesActualizadas:
                        (nuevas) {
                      setState(
                            () => marcasVisuales = nuevas,
                      );
                    },

                    onCamposActualizados:
                    actualizarCampos,

                    // ==========================
                    // ACONTECIMIENTOS
                    // ==========================

                    onEventosActualizados:
                        (nuevosEventos) {
                      // Protección adicional:
                      // no asignar goles individuales
                      // durante un partido por default.

                      if (porDefault &&
                          nuevosEventos.any(
                                (e) => e['tipo'] == 'gol',
                          )) {
                        mensaje(
                          'Un default no admite '
                              'goles individuales.',
                        );

                        return;
                      }

                      setState(
                            () => eventos = nuevosEventos,
                      );
                    },

                    // ==========================
                    // FIRMAS DIGITALES
                    // ==========================

                    onFirmasActualizadas:
                        (nuevasFirmas) {
                      setState(
                            () => firmas =
                        Map<String, String>.from(
                          nuevasFirmas,
                        ),
                      );
                    },

                    // ==========================
                    // EQUIPOS Y SHOOTOUTS
                    // ==========================

                    onEditarEquipos:
                    seleccionarEquipos,

                    onEditarShootouts:
                    abrirShootouts,

                    // ==========================
                    // CONEXIÓN DEL MARCADOR DEFAULT
                    // ==========================

                    onEditarMarcador:
                    editarMarcadorDefault,

                    golesAdministrativosLocal:
                    marcadorAdministrativo.local,

                    golesAdministrativosVisitante:
                    marcadorAdministrativo.visitante,

                    // ==========================
                    // ALTA TÁCTIL DE JUGADORES
                    // ==========================

                    onAgregarJugador:
                    agregarJugadorCedula,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
