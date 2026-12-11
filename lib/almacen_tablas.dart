import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'motor_tablas.dart';
import 'motor_expulsiones.dart';
import 'control_disciplinario.dart';
import 'permisos_arena.dart';
import 'identidad_jugador.dart';

// ==============================================
// ALMACENAMIENTO DE ESTADÍSTICAS
// ARENA MOUSTACHE
// ==============================================

class AlmacenTablas {
  static const String claveRegistro = 'arena_registro_v1';

  static const String claveHistorialAnterior = 'cedulas_borrador';

  static const String claveEquipos = 'equipos';

  static final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  // Evita escrituras locales simultáneas.

  static Future<void> _cola = Future<void>.value();

  static Future<T> _ejecutar<T>(Future<T> Function() operacion) {
    final tarea = _cola.then<T>((_) => operacion());

    _cola = tarea.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );

    return tarea;
  }

  // ==============================================
  // CONVERTIR LISTAS JSON
  // ==============================================

  static List<Map<String, dynamic>> _convertirLista(dynamic valor) {
    if (valor is! List) {
      throw const FormatException(
        'El almacenamiento no contiene una lista válida.',
      );
    }

    return valor.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  // ==============================================
  // GUARDAR REGISTRO LOCAL
  // ==============================================

  static Future<void> _guardar(_RegistroArena registro) async {
    await _prefs.setString(claveRegistro, jsonEncode(registro.toJson()));
  }

  // ==============================================
  // RECUPERAR REGISTRO LOCAL
  // ==============================================

  static Future<_RegistroArena> _cargar() async {
    final texto = await _prefs.getString(claveRegistro);

    if (texto != null) {
      final registro = _RegistroArena.fromJson(
        Map<String, dynamic>.from(jsonDecode(texto) as Map),
      );

      // Recuperar operaciones interrumpidas.

      await _finalizarCambioEquipo(registro);
      await _finalizarAltasJugadores(registro);
      await _finalizarEliminacionCatalogo(registro);

      if (!registro.goleoPreparado) {
        _recuperarGoleoAnterior(registro);
        await _guardar(registro);
      }

      return registro;
    }

    return _migrarHistorialAnterior();
  }

  // ==============================================
  // MIGRACIÓN DE CÉDULAS ANTERIORES
  // ==============================================

  static Future<_RegistroArena> _migrarHistorialAnterior() async {
    final textoAnterior = await _prefs.getString(claveHistorialAnterior);

    final historialAnterior = _convertirLista(
      jsonDecode(textoAnterior ?? '[]'),
    );

    final registro = _RegistroArena(
      historial: historialAnterior,
      partidos: [],
      idsProcesados: {},
      incidenciasMigracion: [],
    );

    for (final cedula in historialAnterior) {
      final id = MotorTablas.texto(cedula['id']);

      if (id.isEmpty) {
        registro.incidenciasMigracion.add('Cédula antigua sin identificador.');

        continue;
      }

      if (!registro.idsProcesados.add(id)) {
        registro.incidenciasMigracion.add('Cédula duplicada: $id');

        continue;
      }

      try {
        final partido = PartidoTabla.desdeCedula(cedula, historica: true);

        registro.partidos.add(partido);
      } catch (e) {
        registro.incidenciasMigracion.add('Cédula $id: $e');
      }
    }

    _recuperarGoleoAnterior(registro);
    await _guardar(registro);

    return registro;
  }

  // ==============================================
  // CONSULTAR INCIDENCIAS DE MIGRACIÓN
  // ==============================================

  static Future<List<String>> cargarIncidenciasMigracion() {
    return _ejecutar(() async {
      final registro = await _cargar();

      return List<String>.from(registro.incidenciasMigracion);
    });
  }

  // ==============================================
  // REGISTRAR CÉDULA DEFINITIVA
  // ==============================================

  static Future<bool> registrarDefinitiva(
    Map<String, dynamic> cedula, {
    Map<String, List<Map<String, dynamic>>>? jugadoresNuevos,
  }) {
    return _ejecutar(() async {
      // Crear una copia independiente de los datos.

      final copia = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(cedula)) as Map,
      );

      final partido = PartidoTabla.desdeCedula(copia);

      final registro = await _cargar();

      // No duplicar estadísticas ni suspensiones.

      if (registro.idsProcesados.contains(partido.id)) {
        return false;
      }

      await PermisosArena.verificar();

      final catalogo = _convertirLista(
        jsonDecode(await _prefs.getString('torneos_categorias') ?? '[]'),
      );

      if (!catalogo.any(
        (e) => _partidoDeClasificacion(
          partido,
          MotorTablas.texto(e['torneo']),
          MotorTablas.texto(e['categoria']),
        ),
      )) {
        throw const FormatException('La categoría ya no está registrada.');
      }

      final equiposActuales = await _leerEquipos();

      for (final id in [partido.localId, partido.visitanteId]) {
        if (!equiposActuales.any(
          (e) =>
              MotorTablas.texto(e['id']) == id &&
              _partidoDeClasificacion(
                partido,
                MotorTablas.texto(e['torneo']),
                MotorTablas.texto(e['categoria']),
              ),
        )) {
          throw const FormatException(
            'Un equipo ya no pertenece a esta clasificación.',
          );
        }
      }

      // Validar altas de jugadores.

      final altas = _prepararAltas(copia, jugadoresNuevos);

      if (altas.isNotEmpty) {
        _aplicarAltas(equiposActuales, altas);

        IdentidadJugador.completarPlantillas(equiposActuales);
      }

      // Validar goleo individual.

      final partidoConGoleo = partido.conGoleoIndividual(copia);

      // ==========================================
      // OBTENER TEMPORADA ACTUAL
      // ==========================================

      final temporada =
          registro.temporadas[_claveTemporada(
            partido.torneo,
            partido.categoria,
          )] ??
          1;

      // ==========================================
      // VALIDAR JUGADORES SUSPENDIDOS
      // ==========================================

      _validarSuspendidos(registro, copia, partido, temporada);

      // ==========================================
      // DETECTAR NUEVAS EXPULSIONES
      // ==========================================

      ControlDisciplinario.validarTarjetas(_convertirLista(copia['eventos']));
      final expulsiones = MotorExpulsiones.detectar(
        cedula: copia,
        temporada: temporada,
      );

      // ==========================================
      // DESCONTAR SUSPENSIONES ANTERIORES
      // ==========================================

      // Primero se descuentan las suspensiones
      // existentes y después se registran las nuevas.
      //
      // Esto impide descontar el mismo partido
      // en el que un jugador fue expulsado.
      //
      // Los partidos por default también cuentan.

      for (var i = 0; i < registro.sanciones.length; i++) {
        registro.sanciones[i] = registro.sanciones[i].registrarPartidoPosterior(
          partido: partidoConGoleo,
          temporada: temporada,
          contarDefault: true,
        );
      }

      // ==========================================
      // REGISTRAR NUEVAS SANCIONES PENDIENTES
      // ==========================================

      final idsSanciones = registro.sanciones.map((s) => s.id).toSet();

      for (final expulsion in expulsiones) {
        if (idsSanciones.add(expulsion.id)) {
          registro.sanciones.add(SancionArena.pendiente(expulsion));
        }
      }

      // ==========================================
      // GUARDAR DOCUMENTO Y ESTADÍSTICAS
      // ==========================================

      registro.historial.add(copia);

      registro.partidos.add(partidoConGoleo);

      registro.idsProcesados.add(partido.id);

      registro.altasJugadoresPendientes.addAll(altas);

      // Guardar historial, estadísticas, sanciones
      // e identificadores en una misma escritura.

      await _guardar(registro);

      await _finalizarAltasJugadores(registro);

      return true;
    });
  }

  // ==============================================
  // CONSULTAR CÉDULAS DEL HISTORIAL
  // ==============================================

  static Future<List<Map<String, dynamic>>> cargarHistorial() {
    return _ejecutar(() async {
      final registro = await _cargar();

      final historial = registro.historial
          .map((item) => Map<String, dynamic>.from(item))
          .toList();

      historial.sort(
        (a, b) =>
            MotorTablas.texto(b['creadaEn'])
                .compareTo(MotorTablas.texto(a['creadaEn'])),
      );

      return historial;
    });
  }

  // ==============================================
  // ELIMINAR DOCUMENTO DEL HISTORIAL
  // SIN ALTERAR ESTADÍSTICAS NI SANCIONES
  // ==============================================

  static Future<void> eliminarCedula(String cedulaId) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final registro = await _cargar();

      registro.historial.removeWhere(
        (cedula) => MotorTablas.texto(cedula['id']) == cedulaId,
      );

      // No eliminar resultados oficiales.
      // No eliminar IDs procesados.
      // No eliminar expulsiones ni suspensiones.

      await _guardar(registro);
    });
  }

  // ==============================================
  // CONSULTAR RESULTADOS ESTADÍSTICOS
  // ==============================================

  static Future<List<PartidoTabla>> cargarPartidos() {
    return _ejecutar(() async {
      final registro = await _cargar();

      return List<PartidoTabla>.from(registro.partidos);
    });
  }

  // ==============================================
  // CONSULTAR EQUIPOS REGISTRADOS
  // ==============================================

  static Future<List<Map<String, dynamic>>> cargarEquipos() {
    return _ejecutar(() async {
      await _cargar();

      return _leerEquipos();
    });
  }

  // ==============================================
  // GENERAR TABLA DE POSICIONES
  // ==============================================

  static Future<List<FilaTabla>> cargarTabla({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      final registro = await _cargar();

      final textoEquipos = await _prefs.getString(claveEquipos);

      final equipos = _convertirLista(jsonDecode(textoEquipos ?? '[]'));

      return MotorTablas.calcular(
        torneo: torneo,
        categoria: categoria,
        equipos: equipos,
        partidos: registro.partidos,
      );
    });
  }

  // ==============================================
  // RECUPERAR GOLEO ANTERIOR
  // ==============================================

  static void _recuperarGoleoAnterior(_RegistroArena registro) {
    final historial = <String, Map<String, dynamic>>{};
    final ambiguos = <String>{};

    for (final c in registro.historial) {
      final id = MotorTablas.texto(c['id']);

      if (id.isEmpty) continue;

      if (historial.containsKey(id)) {
        ambiguos.add(id);
      }

      historial[id] = c;
    }

    PartidoTabla recuperar(PartidoTabla p) {
      final cedula = historial[p.id];

      if (p.goleoIndividual != null ||
          cedula == null ||
          ambiguos.contains(p.id)) {
        return p;
      }

      try {
        return p.conGoleoIndividual(cedula);
      } on FormatException {
        return p;
      } on TypeError {
        return p;
      }
    }

    for (var i = 0; i < registro.partidos.length; i++) {
      registro.partidos[i] = recuperar(registro.partidos[i]);
    }

    for (final archivo in registro.temporadasArchivadas) {
      archivo['partidos'] = _convertirLista(archivo['partidos'])
          .map((p) => recuperar(PartidoTabla.fromJson(p)).toJson())
          .toList();
    }

    registro.goleoPreparado = true;
  }

  // ==============================================
  // CONSULTAR GOLEO INDIVIDUAL
  // ==============================================

  static Future<ResultadoGoleo> cargarGoleo({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final registro = await _cargar();

      return MotorGoleo.calcular(
        torneo: torneo,
        categoria: categoria,
        partidos: registro.partidos,
        equipos: await _leerEquipos(),
      );
    });
  }

  // ==============================================
  // EXPULSIONES Y SUSPENSIONES
  // ==============================================

  static bool _sancionDeClasificacion(
    SancionArena sancion,
    String torneo,
    String categoria,
  ) {
    return MotorTablas.mismaClasificacion(
      torneoA: sancion.expulsion.torneo,
      categoriaA: sancion.expulsion.categoria,
      torneoB: torneo,
      categoriaB: categoria,
    );
  }

  // Obtener únicamente sanciones pertenecientes
  // a la temporada actual.

  static List<SancionArena> _sancionesActuales(
    _RegistroArena registro,
    String torneo,
    String categoria,
  ) {
    final temporada =
        registro.temporadas[_claveTemporada(torneo, categoria)] ?? 1;

    return registro.sanciones
        .where(
          (s) =>
              s.expulsion.temporada == temporada &&
              _sancionDeClasificacion(s, torneo, categoria),
        )
        .toList();
  }

  // ==============================================
  // CONSULTAR TODAS LAS SANCIONES
  // EXCLUSIVO DEL ADMINISTRADOR
  // ==============================================

  static Future<List<SancionArena>> cargarSanciones({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final registro = await _cargar();

      return _sancionesActuales(registro, torneo, categoria);
    });
  }

  // ==============================================
  // CONSULTAR JUGADORES BLOQUEADOS
  // ADMINISTRADOR Y CRONOMETRISTA
  // ==============================================

  static Future<List<SancionArena>> cargarSuspendidos({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      await PermisosArena.verificar();

      final registro = await _cargar();

      return _sancionesActuales(
        registro,
        torneo,
        categoria,
      ).where((s) => s.bloqueado).toList();
    });
  }

  // ==============================================
  // ASIGNAR SUSPENSIÓN
  // EXCLUSIVO DEL ADMINISTRADOR
  // ==============================================

  static Future<void> asignarSuspension({
    required String sancionId,
    required int partidos,
    required int temporadaEsperada,
  }) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final registro = await _cargar();

      final indice = registro.sanciones.indexWhere((s) => s.id == sancionId);

      if (indice < 0) {
        throw const FormatException('La expulsión ya no está activa.');
      }

      final sancion = registro.sanciones[indice];

      final e = sancion.expulsion;

      final actual =
          registro.temporadas[_claveTemporada(e.torneo, e.categoria)] ?? 1;

      if (actual != temporadaEsperada || actual != e.temporada) {
        throw const FormatException(
          'La temporada cambió. Actualiza las sanciones.',
        );
      }

      registro.sanciones[indice] = sancion.asignar(partidos);

      await _guardar(registro);
    });
  }

  // ==============================================
  // VALIDAR JUGADORES SUSPENDIDOS
  // ANTES DE GUARDAR DEFINITIVAMENTE
  // ==============================================

  static void _validarSuspendidos(
    _RegistroArena registro,
    Map<String, dynamic> cedula,
    PartidoTabla partido,
    int temporada,
  ) {
    final bloqueados = registro.sanciones
        .where(
          (s) =>
              s.bloqueado &&
              s.expulsion.temporada == temporada &&
              _sancionDeClasificacion(s, partido.torneo, partido.categoria),
        )
        .toList();

    if (bloqueados.isEmpty) return;

    // Los jugadores permanecen en la plantilla.
    // No pueden registrar acontecimientos mientras
    // tengan una suspensión activa.

    for (final lado in ['local', 'visitante']) {
      final equipoId = lado == 'local' ? partido.localId : partido.visitanteId;

      final ids = bloqueados
          .where((s) => s.expulsion.equipoId == equipoId)
          .map((s) => s.expulsion.jugadorId)
          .toSet();

      if (ids.isEmpty) continue;

      final equipo =
          cedula[lado == 'local' ? 'equipoLocal' : 'equipoVisitante'] as Map;

      final plantilla = _convertirLista(equipo['jugadores'] ?? []);

      final numeros = <int, String>{};

      for (final jugador in plantilla) {
        final jugadorId = MotorTablas.texto(jugador['id']);

        if (!ids.contains(jugadorId)) {
          continue;
        }

        final numero = int.tryParse(MotorTablas.texto(jugador['numero']));

        if (numero != null) {
          numeros[numero] = MotorTablas.texto(jugador['nombre']);
        }
      }

      // Comprobar goles, tarjetas, faltas y shootouts.

      for (final clave in ['eventos', 'shootouts', 'faltasBloques']) {
        final registros = _convertirLista(cedula[clave] ?? []);

        for (final evento in registros) {
          if (evento['lado'] != lado) continue;

          final numero = int.tryParse(MotorTablas.texto(evento['numero']));

          if (numeros.containsKey(numero)) {
            throw FormatException('Jugador suspendido: ${numeros[numero]}.');
          }
        }
      }
    }
  }

  // ==============================================
  // TEMPORADAS POR TORNEO Y CATEGORÍA
  // ==============================================

  static String _claveTemporada(String torneo, String categoria) {
    return jsonEncode([
      MotorTablas.normalizar(torneo),
      MotorTablas.normalizar(categoria),
    ]);
  }

  static bool _partidoDeClasificacion(
    PartidoTabla partido,
    String torneo,
    String categoria,
  ) {
    return MotorTablas.mismaClasificacion(
      torneoA: partido.torneo,
      categoriaA: partido.categoria,
      torneoB: torneo,
      categoriaB: categoria,
    );
  }

  static Future<int> cargarTemporadaActual({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      final registro = await _cargar();

      return registro.temporadas[_claveTemporada(torneo, categoria)] ?? 1;
    });
  }

  // ==============================================
  // COMENZAR NUEVA TEMPORADA
  // ==============================================

  static Future<int> comenzarNuevaTemporada({
    required String torneo,
    required String categoria,
    required int temporadaEsperada,
  }) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      if (torneo.trim().isEmpty || categoria.trim().isEmpty) {
        throw const FormatException('Torneo o categoría inválidos.');
      }

      final registro = await _cargar();

      final catalogo = _convertirLista(
        jsonDecode(await _prefs.getString('torneos_categorias') ?? '[]'),
      );

      if (!catalogo.any(
        (e) => MotorTablas.mismaClasificacion(
          torneoA: MotorTablas.texto(e['torneo']),
          categoriaA: MotorTablas.texto(e['categoria']),
          torneoB: torneo,
          categoriaB: categoria,
        ),
      )) {
        throw const FormatException('La clasificación ya no está registrada.');
      }

      final clave = _claveTemporada(torneo, categoria);

      final actual = registro.temporadas[clave] ?? 1;

      if (actual != temporadaEsperada) {
        throw const FormatException(
          'La temporada ya cambió. '
          'Actualiza la tabla e inténtalo de nuevo.',
        );
      }

      final equipos = await _leerEquipos();

      final partidosCerrados = registro.partidos
          .where((p) => _partidoDeClasificacion(p, torneo, categoria))
          .toList();

      final tablaCerrada = MotorTablas.calcular(
        torneo: torneo,
        categoria: categoria,
        equipos: equipos,
        partidos: partidosCerrados,
      );

      final sancionesCerradas = _sancionesActuales(registro, torneo, categoria);

      // Archivar resultados y sanciones.

      registro.temporadasArchivadas.add({
        'torneo': torneo,
        'categoria': categoria,
        'temporada': actual,
        'cerradaEn': DateTime.now().toIso8601String(),
        'partidos': partidosCerrados.map((p) => p.toJson()).toList(),
        'tabla': tablaCerrada.map((f) => f.toJson()).toList(),
        'sanciones': sancionesCerradas.map((s) => s.toJson()).toList(),
      });

      registro.partidos.removeWhere(
        (p) => _partidoDeClasificacion(p, torneo, categoria),
      );

      // Liberar las sanciones de la temporada
      // que acaba de finalizar.

      registro.sanciones.removeWhere(
        (s) => _sancionDeClasificacion(s, torneo, categoria),
      );

      registro.temporadas[clave] = actual + 1;

      // Historial, catálogo e IDs permanecen.

      await _guardar(registro);

      return actual + 1;
    });
  }

  // ==============================================
  // CONSULTAR TEMPORADAS ARCHIVADAS
  // ==============================================

  static Future<List<Map<String, dynamic>>> cargarTemporadasArchivadas({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      final registro = await _cargar();

      return registro.temporadasArchivadas
          .where(
            (e) => MotorTablas.mismaClasificacion(
              torneoA: MotorTablas.texto(e['torneo']),
              categoriaA: MotorTablas.texto(e['categoria']),
              torneoB: torneo,
              categoriaB: categoria,
            ),
          )
          .map(
            (e) => Map<String, dynamic>.from(jsonDecode(jsonEncode(e)) as Map),
          )
          .toList();
    });
  }

  // ==============================================
  // ELIMINAR ESTADÍSTICAS DE UNA CLASIFICACIÓN
  // ==============================================

  static Future<void> eliminarTabla({
    required String torneo,
    required String categoria,
    required int temporadaEsperada,
  }) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      if (torneo.trim().isEmpty || categoria.trim().isEmpty) {
        throw const FormatException('Torneo o categoría inválidos.');
      }

      final registro = await _cargar();

      final catalogo = _convertirLista(
        jsonDecode(await _prefs.getString('torneos_categorias') ?? '[]'),
      );

      bool pertenece(Map<String, dynamic> e) => MotorTablas.mismaClasificacion(
        torneoA: MotorTablas.texto(e['torneo']),
        categoriaA: MotorTablas.texto(e['categoria']),
        torneoB: torneo,
        categoriaB: categoria,
      );

      if (!catalogo.any(pertenece)) {
        throw const FormatException('La clasificación ya no está registrada.');
      }

      final clave = _claveTemporada(torneo, categoria);

      final actual = registro.temporadas[clave] ?? 1;

      if (actual != temporadaEsperada) {
        throw const FormatException(
          'La tabla ya cambió. Actualiza e inténtalo de nuevo.',
        );
      }

      registro.partidos.removeWhere(
        (p) => _partidoDeClasificacion(p, torneo, categoria),
      );

      registro.temporadasArchivadas.removeWhere(pertenece);

      registro.sanciones.removeWhere(
        (s) => _sancionDeClasificacion(s, torneo, categoria),
      );

      registro.temporadas[clave] = actual + 1;

      await _guardar(registro);
    });
  }

  // ==============================================
  // ELIMINAR ESTADÍSTICAS DE TODO UN TORNEO
  // ==============================================

  static Future<void> eliminarTorneo({required String torneo}) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final nombre = MotorTablas.normalizar(torneo);

      if (nombre.isEmpty) {
        throw const FormatException('Torneo inválido.');
      }

      final registro = await _cargar();

      final catalogo = _convertirLista(
        jsonDecode(await _prefs.getString('torneos_categorias') ?? '[]'),
      );

      bool pertenece(dynamic valor) =>
          MotorTablas.normalizar(MotorTablas.texto(valor)) == nombre;

      final categorias = catalogo.where((e) => pertenece(e['torneo']));

      if (categorias.isEmpty) {
        throw const FormatException('El torneo ya no está registrado.');
      }

      final claves = <String>{
        for (final e in categorias)
          _claveTemporada(torneo, MotorTablas.texto(e['categoria'])),
        for (final p in registro.partidos)
          if (pertenece(p.torneo)) _claveTemporada(p.torneo, p.categoria),
        for (final e in registro.temporadasArchivadas)
          if (pertenece(e['torneo']))
            _claveTemporada(torneo, MotorTablas.texto(e['categoria'])),
      };

      for (final clave in claves) {
        registro.temporadas[clave] = (registro.temporadas[clave] ?? 1) + 1;
      }

      registro.partidos.removeWhere((p) => pertenece(p.torneo));

      registro.temporadasArchivadas.removeWhere((e) => pertenece(e['torneo']));

      registro.sanciones.removeWhere((s) => pertenece(s.expulsion.torneo));

      await _guardar(registro);
    });
  }

  // ==============================================
  // BORRADO COMPLETO DE CATÁLOGO
  // ==============================================

  static Future<int> eliminarClasificacionCompleta({
    required String torneo,
    String? categoria,
  }) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final t = MotorTablas.normalizar(torneo);

      final c = categoria == null ? null : MotorTablas.normalizar(categoria);

      if (t.isEmpty || c == '') {
        throw const FormatException('Clasificación inválida.');
      }

      final registro = await _cargar();

      final catalogo = _convertirLista(
        jsonDecode(await _prefs.getString('torneos_categorias') ?? '[]'),
      );

      bool coincide(dynamic tor, dynamic cat) =>
          MotorTablas.normalizar(MotorTablas.texto(tor)) == t &&
          (c == null || MotorTablas.normalizar(MotorTablas.texto(cat)) == c);

      final borrar = catalogo
          .where((e) => coincide(e['torneo'], e['categoria']))
          .toList();

      if (borrar.isEmpty) {
        throw const FormatException('La clasificación ya no está registrada.');
      }

      final idsCategoria = borrar
          .map((e) => MotorTablas.texto(e['id']))
          .where((id) => id.isNotEmpty)
          .toSet();

      final equipos = await _leerEquipos();

      final idsEquipo = equipos
          .where(
            (e) =>
                coincide(e['torneo'], e['categoria']) ||
                idsCategoria.contains(MotorTablas.texto(e['categoriaId'])),
          )
          .map((e) => MotorTablas.texto(e['id']))
          .where((id) => id.isNotEmpty)
          .toSet();

      final claves = <String>{
        for (final e in borrar)
          _claveTemporada(torneo, MotorTablas.texto(e['categoria'])),
        for (final p in registro.partidos)
          if (coincide(p.torneo, p.categoria))
            _claveTemporada(p.torneo, p.categoria),
        for (final e in registro.temporadasArchivadas)
          if (coincide(e['torneo'], e['categoria']))
            _claveTemporada(torneo, MotorTablas.texto(e['categoria'])),
      };

      for (final clave in claves) {
        registro.temporadas[clave] = (registro.temporadas[clave] ?? 1) + 1;
      }

      registro.partidos.removeWhere((p) => coincide(p.torneo, p.categoria));

      registro.temporadasArchivadas.removeWhere(
        (e) => coincide(e['torneo'], e['categoria']),
      );

      registro.sanciones.removeWhere(
        (s) => coincide(s.expulsion.torneo, s.expulsion.categoria),
      );

      registro.eliminacionCatalogoPendiente = {
        'torneo': t,
        'categoria': c,
        'idsCategoria': idsCategoria.toList(),
        'idsEquipo': idsEquipo.toList(),
      };

      await _guardar(registro);

      await _finalizarEliminacionCatalogo(registro);

      return idsEquipo.length;
    });
  }

  // ==============================================
  // RECUPERAR ELIMINACIÓN PENDIENTE
  // ==============================================

  static Future<void> recuperarEliminacionPendiente() {
    return _ejecutar(() async {
      final texto = await _prefs.getString(claveRegistro);

      if (texto == null) return;

      final json = Map<String, dynamic>.from(jsonDecode(texto) as Map);

      if (json['eliminacionCatalogoPendiente'] != null) {
        await _cargar();
      }
    });
  }

  static Future<void> _finalizarEliminacionCatalogo(
    _RegistroArena registro,
  ) async {
    final pendiente = registro.eliminacionCatalogoPendiente;

    if (pendiente == null) return;

    final t = pendiente['torneo'] as String;

    final c = pendiente['categoria'] as String?;

    if (t.isEmpty || c == '') {
      throw const FormatException('Borrado pendiente inválido.');
    }

    final idsCategoria = Set<String>.from(pendiente['idsCategoria'] as List);

    final idsEquipo = Set<String>.from(pendiente['idsEquipo'] as List);

    bool coincide(Map<String, dynamic> e) =>
        MotorTablas.normalizar(MotorTablas.texto(e['torneo'])) == t &&
        (c == null ||
            MotorTablas.normalizar(MotorTablas.texto(e['categoria'])) == c);

    final equipos = await _leerEquipos();

    final catalogo = _convertirLista(
      jsonDecode(await _prefs.getString('torneos_categorias') ?? '[]'),
    );

    equipos.removeWhere(
      (e) =>
          coincide(e) ||
          idsCategoria.contains(MotorTablas.texto(e['categoriaId'])) ||
          idsEquipo.contains(MotorTablas.texto(e['id'])),
    );

    catalogo.removeWhere(
      (e) => coincide(e) || idsCategoria.contains(MotorTablas.texto(e['id'])),
    );

    await _prefs.setString(claveEquipos, jsonEncode(equipos));

    await _prefs.setString('torneos_categorias', jsonEncode(catalogo));

    final seleccion = await _prefs.getString('partido_equipos');

    if (seleccion != null) {
      final datos = jsonDecode(seleccion);

      if (datos is Map &&
          (idsEquipo.contains(MotorTablas.texto(datos['localId'])) ||
              idsEquipo.contains(MotorTablas.texto(datos['visitanteId'])))) {
        await _prefs.remove('partido_equipos');
      }
    }

    registro.eliminacionCatalogoPendiente = null;

    await _guardar(registro);
  }

  // ==============================================
  // RETIRAR EQUIPO DE TEMPORADAS ARCHIVADAS
  // ==============================================

  static void _retirarEquipoDeArchivo(_RegistroArena registro, String id) {
    for (final archivo in registro.temporadasArchivadas) {
      final tabla = _convertirLista(archivo['tabla']);

      tabla.removeWhere((f) => MotorTablas.texto(f['equipoId']) == id);

      for (var i = 0; i < tabla.length; i++) {
        tabla[i]['posicion'] = i + 1;
        tabla[i]['clasificado'] = i < 4;
      }

      archivo['tabla'] = tabla;

      final sanciones = _convertirLista(archivo['sanciones'] ?? []);

      sanciones.removeWhere(
        (s) => MotorTablas.texto((s['expulsion'] as Map)['equipoId']) == id,
      );

      archivo['sanciones'] = sanciones;

      archivo['partidos'] = _convertirLista(archivo['partidos'])
          .map((p) => PartidoTabla.fromJson(p).retirarEquipo(id).toJson())
          .toList();
    }
  }

  // ==============================================
  // LEER EQUIPOS Y COMPLETAR IDENTIDADES
  // ==============================================

  static Future<List<Map<String, dynamic>>> _leerEquipos() async {
    final equipos = _convertirLista(
      jsonDecode(await _prefs.getString(claveEquipos) ?? '[]'),
    );

    if (IdentidadJugador.completarPlantillas(equipos)) {
      await _prefs.setString(claveEquipos, jsonEncode(equipos));
    }

    return equipos;
  }

  // ==============================================
  // ALTAS DE JUGADORES AL CONFIRMAR CÉDULA
  // ==============================================

  static List<Map<String, dynamic>> _prepararAltas(
    Map<String, dynamic> cedula,
    Map<String, List<Map<String, dynamic>>>? nuevas,
  ) {
    final altas = <Map<String, dynamic>>[];

    for (final lado in ['local', 'visitante']) {
      final jugadores = nuevas?[lado] ?? <Map<String, dynamic>>[];

      if (jugadores.isEmpty) continue;

      final clave = lado == 'local' ? 'equipoLocal' : 'equipoVisitante';

      final equipo = Map<String, dynamic>.from(cedula[clave] as Map);

      final id = MotorTablas.texto(equipo['id']);

      if (id.isEmpty) {
        throw const FormatException('Equipo inválido.');
      }

      final plantilla = _convertirLista(equipo['jugadores']);

      for (final jugador in jugadores) {
        final numero = int.tryParse('${jugador['numero']}');

        final nombre = MotorTablas.texto(jugador['nombre']);

        if (numero == null || numero < 1 || numero > 99 || nombre.isEmpty) {
          throw const FormatException('Datos de jugador inválidos.');
        }

        final jugadorId = IdentidadJugador.leer(jugador['id']);

        if (jugadorId.isEmpty ||
            !plantilla.any(
              (j) =>
                  int.tryParse('${j['numero']}') == numero &&
                  MotorTablas.texto(j['nombre']) == nombre &&
                  IdentidadJugador.leer(j['id']) == jugadorId,
            )) {
          throw const FormatException('El jugador no está en la cédula.');
        }
      }

      altas.add({
        'id': id,
        'torneo': equipo['torneo'],
        'categoria': equipo['categoria'],
        'jugadores': jugadores
            .map((j) => Map<String, dynamic>.from(j))
            .toList(),
      });
    }

    return altas;
  }

  // ==============================================
  // APLICAR ALTAS SIN DUPLICAR JUGADORES
  // ==============================================

  static void _aplicarAltas(
    List<Map<String, dynamic>> equipos,
    List<Map<String, dynamic>> altas,
  ) {
    for (final alta in altas) {
      final id = MotorTablas.texto(alta['id']);

      final indice = equipos.indexWhere(
        (e) => MotorTablas.texto(e['id']) == id,
      );

      if (id.isEmpty || indice < 0) {
        throw const FormatException(
          'El equipo de un jugador nuevo ya no existe.',
        );
      }

      final equipo = equipos[indice];

      if (!_mismaClasificacionEquipo(equipo, alta)) {
        throw const FormatException('El equipo cambió de torneo o categoría.');
      }

      final plantilla = _convertirLista(equipo['jugadores'] ?? []);

      for (final jugador in _convertirLista(alta['jugadores'])) {
        final numero = int.tryParse('${jugador['numero']}');

        final nombre = MotorTablas.texto(jugador['nombre']);

        if (numero == null || numero < 1 || numero > 99 || nombre.isEmpty) {
          throw const FormatException('Datos de jugador inválidos.');
        }

        final existentes = plantilla
            .where((j) => int.tryParse('${j['numero']}') == numero)
            .toList();

        if (existentes.isNotEmpty) {
          final jugadorId = IdentidadJugador.leer(jugador['id']);

          if (existentes.length == 1 &&
              MotorTablas.texto(existentes.single['nombre']) == nombre &&
              (jugadorId.isEmpty ||
                  IdentidadJugador.leer(existentes.single['id']) ==
                      jugadorId)) {
            continue;
          }

          throw FormatException(
            'El número $numero ya pertenece a otro jugador.',
          );
        }

        if (plantilla.length >= 20) {
          throw const FormatException('El equipo ya tiene 20 jugadores.');
        }

        plantilla.add({...jugador, 'numero': numero, 'nombre': nombre});
      }

      equipos[indice] = {...equipo, 'jugadores': plantilla};
    }
  }

  // ==============================================
  // RECUPERAR ALTAS PENDIENTES
  // ==============================================

  static Future<void> _finalizarAltasJugadores(_RegistroArena registro) async {
    if (registro.altasJugadoresPendientes.isEmpty) {
      return;
    }

    final equipos = await _leerEquipos();

    _aplicarAltas(equipos, registro.altasJugadoresPendientes);

    IdentidadJugador.completarPlantillas(equipos);

    await _prefs.setString(claveEquipos, jsonEncode(equipos));

    registro.altasJugadoresPendientes.clear();

    await _guardar(registro);
  }

  // ==============================================
  // ACTUALIZAR EQUIPO
  // ==============================================

  static Future<void> actualizarEquipo(Map<String, dynamic> equipo) {
    final copia = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(equipo)) as Map,
    );

    return _ejecutar(() async {
      final registro = await _cargar();

      final equipos = await _leerEquipos();

      final id = MotorTablas.texto(copia['id']);

      final indice = equipos.indexWhere(
        (e) => MotorTablas.texto(e['id']) == id,
      );

      if (id.isEmpty || indice < 0) {
        throw const FormatException('No se encontró el equipo.');
      }

      final anterior = equipos[indice];

      final rol = await PermisosArena.verificar();

      if (rol == RolArena.cronometrista) {
        for (final campo in ['torneo', 'categoria', 'categoriaId']) {
          if (copia.containsKey(campo) && copia[campo] != anterior[campo]) {
            throw const FormatException(PermisosArena.mensaje);
          }
        }
      }

      final actualizado = rol == RolArena.administrador
          ? <String, dynamic>{...anterior, ...copia, 'id': id}
          : <String, dynamic>{
              ...anterior,
              if (copia.containsKey('nombre')) 'nombre': copia['nombre'],
              if (copia.containsKey('jugadores'))
                'jugadores': copia['jugadores'],
            };

      final nombre = MotorTablas.texto(actualizado['nombre']);

      if (nombre.isEmpty) {
        throw const FormatException('El nombre del equipo no es válido.');
      }

      final repetido = equipos.any(
        (e) =>
            MotorTablas.texto(e['id']) != id &&
            MotorTablas.normalizar(MotorTablas.texto(e['nombre'])) ==
                MotorTablas.normalizar(nombre) &&
            _mismaClasificacionEquipo(e, actualizado),
      );

      if (repetido) {
        throw const FormatException(
          'Ya existe un equipo con ese nombre en esta clasificación.',
        );
      }

      equipos[indice] = actualizado;

      IdentidadJugador.completarPlantillas(equipos);

      // Cambios de nombre o plantilla:
      // conservar resultados y sanciones.

      if (_mismaClasificacionEquipo(anterior, actualizado)) {
        await _prefs.setString(claveEquipos, jsonEncode(equipos));

        return;
      }

      // Cambio real de clasificación.

      await _iniciarCambioEquipo(registro, id, actualizado);
    });
  }

  static bool _mismaClasificacionEquipo(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) {
    return MotorTablas.mismaClasificacion(
      torneoA: MotorTablas.texto(a['torneo']),
      categoriaA: MotorTablas.texto(a['categoria']),
      torneoB: MotorTablas.texto(b['torneo']),
      categoriaB: MotorTablas.texto(b['categoria']),
    );
  }

  // ==============================================
  // ELIMINAR EQUIPO
  // ==============================================

  static Future<void> eliminarEquipo(String equipoId) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      final id = equipoId.trim();

      if (id.isEmpty) {
        throw const FormatException('Identificador de equipo inválido.');
      }

      final registro = await _cargar();

      final equipos = await _leerEquipos();

      if (!equipos.any((e) => MotorTablas.texto(e['id']) == id)) {
        throw const FormatException('El equipo ya no está registrado.');
      }

      _retirarEquipoDeArchivo(registro, id);

      await _iniciarCambioEquipo(registro, id, null);
    });
  }

  // ==============================================
  // INICIAR CAMBIO DE EQUIPO
  // ==============================================

  static Future<void> _iniciarCambioEquipo(
    _RegistroArena registro,
    String id,
    Map<String, dynamic>? nuevo,
  ) async {
    for (var i = 0; i < registro.partidos.length; i++) {
      registro.partidos[i] = registro.partidos[i].retirarEquipo(id);
    }

    registro.sanciones.removeWhere((s) => s.expulsion.equipoId == id);

    registro.cambioEquipoPendiente = {'id': id, 'nuevo': nuevo};

    await _guardar(registro);

    await _finalizarCambioEquipo(registro);
  }

  // ==============================================
  // FINALIZAR CAMBIO DE EQUIPO
  // ==============================================

  static Future<void> _finalizarCambioEquipo(_RegistroArena registro) async {
    final pendiente = registro.cambioEquipoPendiente;

    if (pendiente == null) return;

    final id = MotorTablas.texto(pendiente['id']);

    if (id.isEmpty) {
      throw const FormatException('Cambio de equipo inválido.');
    }

    final equipos = await _leerEquipos();

    final nuevo = pendiente['nuevo'];

    final indice = equipos.indexWhere((e) => MotorTablas.texto(e['id']) == id);

    if (nuevo == null) {
      equipos.removeWhere((e) => MotorTablas.texto(e['id']) == id);
    } else {
      if (indice < 0) {
        throw const FormatException(
          'No se pudo recuperar el cambio del equipo.',
        );
      }

      equipos[indice] = Map<String, dynamic>.from(nuevo as Map);
    }

    IdentidadJugador.completarPlantillas(equipos);

    await _prefs.setString(claveEquipos, jsonEncode(equipos));

    registro.cambioEquipoPendiente = null;

    await _guardar(registro);
  }

  // ==============================================
  // RETIRAR ESTADÍSTICAS DE UN EQUIPO
  // ==============================================

  static Future<void> retirarEquipo(String equipoId) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();

      if (equipoId.trim().isEmpty) {
        throw const FormatException('Identificador de equipo inválido.');
      }

      final registro = await _cargar();

      for (int i = 0; i < registro.partidos.length; i++) {
        registro.partidos[i] = registro.partidos[i].retirarEquipo(equipoId);
      }

      registro.sanciones.removeWhere((s) => s.expulsion.equipoId == equipoId);

      await _guardar(registro);
    });
  }
}

// ==============================================
// ESTRUCTURA INTERNA DEL ALMACENAMIENTO
// ==============================================

class _RegistroArena {
  final List<Map<String, dynamic>> historial;

  final List<PartidoTabla> partidos;

  // Nueva colección disciplinaria.

  final List<SancionArena> sanciones;

  final Set<String> idsProcesados;

  final List<String> incidenciasMigracion;

  bool goleoPreparado;

  final Map<String, int> temporadas;

  final List<Map<String, dynamic>> temporadasArchivadas;

  Map<String, dynamic>? cambioEquipoPendiente;

  Map<String, dynamic>? eliminacionCatalogoPendiente;

  final List<Map<String, dynamic>> altasJugadoresPendientes;

  _RegistroArena({
    required this.historial,
    required this.partidos,
    required this.idsProcesados,
    required this.incidenciasMigracion,
    this.goleoPreparado = false,
    this.cambioEquipoPendiente,
    this.eliminacionCatalogoPendiente,
    List<SancionArena>? sanciones,
    List<Map<String, dynamic>>? altasJugadoresPendientes,
    Map<String, int>? temporadas,
    List<Map<String, dynamic>>? temporadasArchivadas,
  }) : sanciones = sanciones ?? <SancionArena>[],
       altasJugadoresPendientes =
           altasJugadoresPendientes ?? <Map<String, dynamic>>[],
       temporadas = temporadas ?? <String, int>{},
       temporadasArchivadas = temporadasArchivadas ?? <Map<String, dynamic>>[];

  // ==============================================
  // CONVERTIR REGISTRO A JSON
  // ==============================================

  Map<String, dynamic> toJson() {
    return {
      'version': 1,

      'goleoPreparado': goleoPreparado,

      'historial': historial,

      'partidos': partidos.map((partido) => partido.toJson()).toList(),

      'sanciones': sanciones.map((sancion) => sancion.toJson()).toList(),

      'idsProcesados': idsProcesados.toList(),

      'incidenciasMigracion': incidenciasMigracion,

      'temporadas': temporadas,

      'temporadasArchivadas': temporadasArchivadas,

      if (altasJugadoresPendientes.isNotEmpty)
        'altasJugadoresPendientes': altasJugadoresPendientes,

      if (cambioEquipoPendiente != null)
        'cambioEquipoPendiente': cambioEquipoPendiente,

      if (eliminacionCatalogoPendiente != null)
        'eliminacionCatalogoPendiente': eliminacionCatalogoPendiente,
    };
  }

  // ==============================================
  // RECUPERAR REGISTRO DESDE JSON
  // ==============================================

  factory _RegistroArena.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) {
      throw const FormatException('Versión de almacenamiento no compatible.');
    }

    final historial = AlmacenTablas._convertirLista(json['historial']);

    final partidos = AlmacenTablas._convertirLista(json['partidos'])
        .map((item) => PartidoTabla.fromJson(item))
        .toList();

    final idsProcesados = List<String>.from(json['idsProcesados'] as List)
        .toSet();

    final incidencias = List<String>.from(json['incidenciasMigracion'] as List);

    // Compatibilidad con instalaciones anteriores:
    // si no existen sanciones, comenzar con lista vacía.

    final sanciones = AlmacenTablas._convertirLista(json['sanciones'] ?? [])
        .map((item) => SancionArena.fromJson(item))
        .toList();

    return _RegistroArena(
      historial: historial,

      partidos: partidos,

      sanciones: sanciones,

      idsProcesados: idsProcesados,

      incidenciasMigracion: incidencias,

      goleoPreparado: json['goleoPreparado'] == true,

      temporadas: Map<String, int>.from(
        (json['temporadas'] ?? <String, int>{}) as Map,
      ),

      temporadasArchivadas: AlmacenTablas._convertirLista(
        json['temporadasArchivadas'] ?? [],
      ),

      altasJugadoresPendientes: AlmacenTablas._convertirLista(
        json['altasJugadoresPendientes'] ?? [],
      ),

      eliminacionCatalogoPendiente: json['eliminacionCatalogoPendiente'] == null
          ? null
          : Map<String, dynamic>.from(
              json['eliminacionCatalogoPendiente'] as Map,
            ),

      cambioEquipoPendiente: json['cambioEquipoPendiente'] == null
          ? null
          : Map<String, dynamic>.from(json['cambioEquipoPendiente'] as Map),
    );
  }
}
