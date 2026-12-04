import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'motor_tablas.dart';
import 'permisos_arena.dart';

// ==============================================
// ALMACENAMIENTO DE ESTADÍSTICAS
// ARENA MOUSTACHE
// ==============================================

class AlmacenTablas {
  static const String claveRegistro = 'arena_registro_v1';

  static const String claveHistorialAnterior = 'cedulas_borrador';

  static const String claveEquipos = 'equipos';

  static final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  // Evita que dos operaciones locales de escritura
  // se ejecuten simultáneamente.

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

    // Si el nuevo almacenamiento ya existe,
    // no volver a importar el historial anterior.

    if (texto != null) {
      final registro = _RegistroArena.fromJson(
        Map<String, dynamic>.from(jsonDecode(texto) as Map),
      );
      // Completar una modificación de equipo interrumpida.
      await _finalizarCambioEquipo(registro);
      await _finalizarAltasJugadores(registro);
      await _finalizarEliminacionCatalogo(registro);
      return registro;
    }

    // Primera utilización del nuevo sistema.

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

    // Recuperar todos los resultados válidos
    // que se encuentren en el historial original.

    for (final cedula in historialAnterior) {
      final id = MotorTablas.texto(cedula['id']);

      if (id.isEmpty) {
        registro.incidenciasMigracion.add('Cédula antigua sin identificador.');

        continue;
      }

      // Evitar importar dos veces la misma cédula.

      if (!registro.idsProcesados.add(id)) {
        registro.incidenciasMigracion.add('Cédula duplicada: $id');

        continue;
      }

      try {
        final partido = PartidoTabla.desdeCedula(cedula, historica: true);

        registro.partidos.add(partido);
      } catch (e) {
        // Si una cédula antigua no tiene un
        // resultado válido, permanecerá en
        // el historial pero no sumará puntos.

        registro.incidenciasMigracion.add('Cédula $id: $e');
      }
    }

    // Guardar el nuevo registro.
    // El historial anterior no se elimina.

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

      // No se aceptan borradores ni resultados
      // empatados sin definición por shootouts.

      final partido = PartidoTabla.desdeCedula(copia);

      final registro = await _cargar();

      // Una cédula solamente puede registrarse
      // una vez, aunque se intente guardar
      // nuevamente.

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

      // Validar todas las altas antes de guardar el resultado.
      final altas = _prepararAltas(copia, jugadoresNuevos);
      if (altas.isNotEmpty) {
        _aplicarAltas(await _leerEquipos(), altas);
      }

      // Guardar el documento completo.

      registro.historial.add(copia);

      // Guardar únicamente los datos estadísticos.

      registro.partidos.add(partido);

      // Registrar identificador procesado.

      registro.idsProcesados.add(partido.id);

      // Guardar ambas colecciones juntas.

      registro.altasJugadoresPendientes.addAll(altas);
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
  // SIN ALTERAR LAS ESTADÍSTICAS
  // ==============================================

  static Future<void> eliminarCedula(String cedulaId) {
    return _ejecutar(() async {
      await PermisosArena.exigirAdministrador();
      final registro = await _cargar();

      registro.historial.removeWhere(
        (cedula) => MotorTablas.texto(cedula['id']) == cedulaId,
      );

      // IMPORTANTE:
      //
      // No se elimina el resultado de partidos.
      //
      // No se elimina el identificador de
      // idsProcesados.
      //
      // Por lo tanto, los puntos permanecen
      // y la cédula no podrá volver a contabilizarse.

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
      final texto = await _prefs.getString(claveEquipos);

      return _convertirLista(jsonDecode(texto ?? '[]'));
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
  ) => MotorTablas.mismaClasificacion(
    torneoA: partido.torneo,
    categoriaA: partido.categoria,
    torneoB: torneo,
    categoriaB: categoria,
  );

  static Future<int> cargarTemporadaActual({
    required String torneo,
    required String categoria,
  }) {
    return _ejecutar(() async {
      final registro = await _cargar();
      return registro.temporadas[_claveTemporada(torneo, categoria)] ?? 1;
    });
  }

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
          'La temporada ya cambió. Actualiza la tabla e inténtalo de nuevo.',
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
      registro.temporadasArchivadas.add({
        'torneo': torneo,
        'categoria': categoria,
        'temporada': actual,
        'cerradaEn': DateTime.now().toIso8601String(),
        'partidos': partidosCerrados.map((p) => p.toJson()).toList(),
        'tabla': tablaCerrada.map((f) => f.toJson()).toList(),
      });
      registro.partidos.removeWhere(
        (p) => _partidoDeClasificacion(p, torneo, categoria),
      );
      registro.temporadas[clave] = actual + 1;
      // Historial, identificadores procesados y catálogo permanecen.
      // Archivo y reinicio se guardan juntos en el registro existente.
      await _guardar(registro);
      return actual + 1;
    });
  }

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
  // ELIMINAR ESTADÍSTICAS DE UNA SOLA CLASIFICACIÓN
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
      registro.temporadas[clave] = actual + 1;

      // Mantener historial, IDs procesados, plantillas y catálogo.
      // Solo se altera la combinación exacta de torneo y categoría.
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

      // Invalidar las generaciones internas de las categorías afectadas.
      // No se muestran números de temporada en pantalla.
      final claves = <String>{
        for (final e in categorias)
          _claveTemporada(torneo, MotorTablas.texto(e['categoria'])),
        for (final p in registro.partidos)
          if (pertenece(p.torneo)) _claveTemporada(torneo, p.categoria),
        for (final e in registro.temporadasArchivadas)
          if (pertenece(e['torneo']))
            _claveTemporada(torneo, MotorTablas.texto(e['categoria'])),
      };
      for (final clave in claves) {
        registro.temporadas[clave] = (registro.temporadas[clave] ?? 1) + 1;
      }

      // Eliminar los resultados activos y las temporadas archivadas
      // de todas las categorías de este torneo, en una sola escritura.
      registro.partidos.removeWhere((p) => pertenece(p.torneo));
      registro.temporadasArchivadas.removeWhere((e) => pertenece(e['torneo']));

      // No tocar historial, IDs procesados, catálogo ni plantillas.
      // Conservar IDs evita recontabilizar cédulas antiguas.
      await _guardar(registro);
    });
  }

  // Borrado de catálogo: distinto de eliminarTabla/eliminarTorneo.
  // Conserva las cédulas y los IDs procesados.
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
      // Guardar primero la intención junto con los resultados modificados.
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
    // Quitar la selección anterior de equipos solo si está afectada.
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

  // Eliminar definitivamente las aportaciones de un equipo también
  // de las temporadas cerradas, conservando las de sus rivales.
  static void _retirarEquipoDeArchivo(_RegistroArena registro, String id) {
    for (final archivo in registro.temporadasArchivadas) {
      final tabla = _convertirLista(archivo['tabla']);
      tabla.removeWhere((f) => MotorTablas.texto(f['equipoId']) == id);
      for (var i = 0; i < tabla.length; i++) {
        tabla[i]['posicion'] = i + 1;
        tabla[i]['clasificado'] = i < 4;
      }
      archivo['tabla'] = tabla;
      archivo['partidos'] = _convertirLista(archivo['partidos'])
          .map((p) => PartidoTabla.fromJson(p).retirarEquipo(id).toJson())
          .toList();
    }
  }

  // ==============================================
  // MODIFICAR O ELIMINAR EQUIPOS Y SUS ESTADÍSTICAS
  // ==============================================

  static Future<List<Map<String, dynamic>>> _leerEquipos() async {
    return _convertirLista(
      jsonDecode(await _prefs.getString(claveEquipos) ?? '[]'),
    );
  }

  // ==============================================
  // ALTAS DE JUGADORES AL CONFIRMAR UNA CÉDULA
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
      if (id.isEmpty) throw const FormatException('Equipo inválido.');
      final plantilla = _convertirLista(equipo['jugadores']);
      for (final jugador in jugadores) {
        final numero = int.tryParse('${jugador['numero']}');
        final nombre = MotorTablas.texto(jugador['nombre']);
        if (numero == null || numero < 1 || numero > 99 || nombre.isEmpty) {
          throw const FormatException('Datos de jugador inválidos.');
        }
        if (!plantilla.any(
          (j) =>
              int.tryParse('${j['numero']}') == numero &&
              MotorTablas.texto(j['nombre']) == nombre,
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

  // Mezclar únicamente las altas; conservar la plantilla y demás datos existentes.
  // Si se repite una operación ya aplicada, no duplicar jugadores.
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
          if (existentes.length == 1 &&
              MotorTablas.texto(existentes.single['nombre']) == nombre) {
            continue;
          }
          throw FormatException(
            'El número $numero ya pertenece a otro jugador.',
          );
        }
        if (plantilla.length >= 20) {
          throw const FormatException('El equipo ya tiene 20 jugadores.');
        }
        plantilla.add({'numero': numero, 'nombre': nombre});
      }
      equipos[indice] = {...equipo, 'jugadores': plantilla};
    }
  }

  // Recuperar altas pendientes tras una escritura interrumpida.
  static Future<void> _finalizarAltasJugadores(_RegistroArena registro) async {
    if (registro.altasJugadoresPendientes.isEmpty) return;
    final equipos = await _leerEquipos();
    _aplicarAltas(equipos, registro.altasJugadoresPendientes);
    await _prefs.setString(claveEquipos, jsonEncode(equipos));
    registro.altasJugadoresPendientes.clear();
    await _guardar(registro);
  }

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
      if (_mismaClasificacionEquipo(anterior, actualizado)) {
        // Cambios de nombre o plantilla: no tocar los resultados.
        equipos[indice] = actualizado;
        await _prefs.setString(claveEquipos, jsonEncode(equipos));
        return;
      }
      // Cambio real de clasificación: retirar únicamente sus aportaciones.
      await _iniciarCambioEquipo(registro, id, actualizado);
    });
  }

  static bool _mismaClasificacionEquipo(
    Map<String, dynamic> a,
    Map<String, dynamic> b,
  ) => MotorTablas.mismaClasificacion(
    torneoA: MotorTablas.texto(a['torneo']),
    categoriaA: MotorTablas.texto(a['categoria']),
    torneoB: MotorTablas.texto(b['torneo']),
    categoriaB: MotorTablas.texto(b['categoria']),
  );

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

  static Future<void> _iniciarCambioEquipo(
    _RegistroArena registro,
    String id,
    Map<String, dynamic>? nuevo,
  ) async {
    for (var i = 0; i < registro.partidos.length; i++) {
      registro.partidos[i] = registro.partidos[i].retirarEquipo(id);
    }
    // Registrar la operación pendiente junto con las estadísticas.
    // El historial, los IDs procesados y los puntos del rival se conservan.
    registro.cambioEquipoPendiente = {'id': id, 'nuevo': nuevo};
    await _guardar(registro);
    await _finalizarCambioEquipo(registro);
  }

  static Future<void> _finalizarCambioEquipo(_RegistroArena registro) async {
    final pendiente = registro.cambioEquipoPendiente;
    if (pendiente == null) return;
    final id = MotorTablas.texto(pendiente['id']);
    if (id.isEmpty) throw const FormatException('Cambio de equipo inválido.');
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
    // La recuperación es idempotente si la segunda escritura se interrumpe.
    await _prefs.setString(claveEquipos, jsonEncode(equipos));
    registro.cambioEquipoPendiente = null;
    await _guardar(registro);
  }

  // ==============================================
  // RETIRAR ESTADÍSTICAS DE UN EQUIPO
  // ==============================================

  // Se utilizará cuando un equipo cambie
  // de torneo, categoría o sea eliminado.
  //
  // Los puntos de sus antiguos rivales
  // permanecerán intactos.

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

  final Set<String> idsProcesados;

  final List<String> incidenciasMigracion;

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
    this.cambioEquipoPendiente,
    this.eliminacionCatalogoPendiente,
    List<Map<String, dynamic>>? altasJugadoresPendientes,
    Map<String, int>? temporadas,
    List<Map<String, dynamic>>? temporadasArchivadas,
  }) : altasJugadoresPendientes =
           altasJugadoresPendientes ?? <Map<String, dynamic>>[],
       temporadas = temporadas ?? <String, int>{},
       temporadasArchivadas = temporadasArchivadas ?? <Map<String, dynamic>>[];

  // ==============================================
  // CONVERTIR REGISTRO A JSON
  // ==============================================

  Map<String, dynamic> toJson() {
    return {
      'version': 1,

      'historial': historial,

      'partidos': partidos.map((partido) => partido.toJson()).toList(),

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

    return _RegistroArena(
      historial: historial,
      partidos: partidos,
      idsProcesados: idsProcesados,
      incidenciasMigracion: incidencias,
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
