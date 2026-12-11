// ==========================================
// MOTOR DE ESTADÍSTICAS
// ARENA MOUSTACHE
// ==========================================

class MotorTablas {
  static String normalizar(String texto) {
    return texto.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  static String texto(dynamic valor) {
    return valor?.toString().trim() ?? '';
  }

  // ==========================================
  // VALIDACIÓN DE RESULTADOS
  // ==========================================

  static int leerMarcador(dynamic valor, String campo) {
    final numero = int.tryParse(texto(valor));

    if (numero == null || numero < 0) {
      throw FormatException('Marcador inválido: $campo');
    }

    return numero;
  }

  // ==========================================
  // VALIDACIÓN DE PARTIDOS POR DEFAULT
  // ==========================================

  static bool marcadorDefaultValido({
    required int golesLocal,
    required int golesVisitante,
  }) {
    return (golesLocal == 2 && golesVisitante == 0) ||
        (golesLocal == 0 && golesVisitante == 2);
  }

  static void validarDefault({
    required int golesLocal,
    required int golesVisitante,
    required int shootoutsLocal,
    required int shootoutsVisitante,
  }) {
    if (!marcadorDefaultValido(
      golesLocal: golesLocal,
      golesVisitante: golesVisitante,
    )) {
      throw const FormatException(
        'El marcador por default debe ser 2-0 o 0-2.',
      );
    }

    if (shootoutsLocal != 0 || shootoutsVisitante != 0) {
      throw const FormatException(
        'Un partido por default no puede '
        'contener shootouts anotados.',
      );
    }
  }

  static bool mismaClasificacion({
    required String torneoA,
    required String categoriaA,
    required String torneoB,
    required String categoriaB,
  }) {
    return normalizar(torneoA) == normalizar(torneoB) &&
        normalizar(categoriaA) == normalizar(categoriaB);
  }

  // ==========================================
  // CALCULAR TABLA DE POSICIONES
  // ==========================================

  static List<FilaTabla> calcular({
    required String torneo,
    required String categoria,
    required List<Map<String, dynamic>> equipos,
    required List<PartidoTabla> partidos,
  }) {
    final filas = <String, FilaTabla>{};

    // Registrar todos los equipos actuales,
    // incluso aquellos que no han jugado.

    for (final equipo in equipos) {
      final pertenece = mismaClasificacion(
        torneoA: texto(equipo['torneo']),
        categoriaA: texto(equipo['categoria']),
        torneoB: torneo,
        categoriaB: categoria,
      );

      if (!pertenece) continue;

      final id = texto(equipo['id']);
      final nombre = texto(equipo['nombre']);

      if (id.isEmpty || nombre.isEmpty) {
        continue;
      }

      filas[id] = FilaTabla(equipoId: id, nombre: nombre);
    }

    // Evitar contabilizar una misma cédula
    // más de una vez.

    final partidosProcesados = <String>{};

    for (final partido in partidos) {
      final pertenece = mismaClasificacion(
        torneoA: partido.torneo,
        categoriaA: partido.categoria,
        torneoB: torneo,
        categoriaB: categoria,
      );

      if (!pertenece) continue;

      if (!partidosProcesados.add(partido.id)) {
        continue;
      }

      final local = filas[partido.localId];
      final visitante = filas[partido.visitanteId];

      // Registrar estadísticas del LOCAL.

      if (partido.contabilizarLocal) {
        local?._registrar(
          golesFavor: partido.golesLocal,
          golesContra: partido.golesVisitante,
          puntos: partido.puntosLocal,
        );
      }

      // Registrar estadísticas del VISITANTE.

      if (partido.contabilizarVisitante) {
        visitante?._registrar(
          golesFavor: partido.golesVisitante,
          golesContra: partido.golesLocal,
          puntos: partido.puntosVisitante,
        );
      }
    }

    final resultado = filas.values.toList();

    // ========================================
    // CRITERIOS OFICIALES DE DESEMPATE
    // ========================================

    resultado.sort((a, b) {
      // 1. Mayor cantidad de puntos.

      int comparacion = b.puntos.compareTo(a.puntos);

      if (comparacion != 0) return comparacion;

      // 2. Mayor diferencia de goles.

      comparacion = b.diferenciaGoles.compareTo(a.diferenciaGoles);

      if (comparacion != 0) return comparacion;

      // 3. Mayor cantidad de goles a favor.

      comparacion = b.golesFavor.compareTo(a.golesFavor);

      if (comparacion != 0) return comparacion;

      // 4. Mayor cantidad de partidos ganados
      // en tiempo regular.

      comparacion = b.ganados.compareTo(a.ganados);

      if (comparacion != 0) return comparacion;

      // 5. Orden alfabético.

      comparacion = normalizar(b.nombre).compareTo(normalizar(a.nombre));

      if (comparacion != 0) {
        return -comparacion;
      }

      return a.equipoId.compareTo(b.equipoId);
    });

    // Asignar posición definitiva.

    for (int i = 0; i < resultado.length; i++) {
      resultado[i].posicion = i + 1;
    }

    return resultado;
  }
}

// ==========================================
// RESULTADO ESTADÍSTICO DE UN PARTIDO
// ==========================================

class PartidoTabla {
  final String id;

  final String torneo;
  final String categoria;

  final String localId;
  final String visitanteId;

  final String fecha;
  final String jornada;

  final int golesLocal;
  final int golesVisitante;

  final int shootoutsLocal;
  final int shootoutsVisitante;

  // Identifica los resultados administrativos.
  // Los registros anteriores conservan false.

  final bool porDefault;

  // null: no hay detalle individual verificable.
  // Lista vacía: no existen goles individuales.
  // En partidos por default se guarda lista vacía.

  final List<GolesJugadorPartido>? goleoIndividual;

  final bool contabilizarLocal;
  final bool contabilizarVisitante;

  const PartidoTabla._({
    required this.id,
    required this.torneo,
    required this.categoria,
    required this.localId,
    required this.visitanteId,
    required this.fecha,
    required this.jornada,
    required this.golesLocal,
    required this.golesVisitante,
    required this.shootoutsLocal,
    required this.shootoutsVisitante,
    this.porDefault = false,
    this.goleoIndividual,
    this.contabilizarLocal = true,
    this.contabilizarVisitante = true,
  });

  // ==========================================
  // IDENTIFICAR TIPO DE RESULTADO
  // ==========================================

  bool get empateRegular => golesLocal == golesVisitante;

  bool get victoriaLocalRegular => golesLocal > golesVisitante;

  bool get victoriaVisitanteRegular => golesVisitante > golesLocal;

  // ==========================================
  // PUNTOS DEL EQUIPO LOCAL
  // ==========================================

  int get puntosLocal {
    if (victoriaLocalRegular) {
      return 3;
    }

    if (victoriaVisitanteRegular) {
      return 0;
    }

    return shootoutsLocal > shootoutsVisitante ? 2 : 1;
  }

  // ==========================================
  // PUNTOS DEL EQUIPO VISITANTE
  // ==========================================

  int get puntosVisitante {
    if (victoriaVisitanteRegular) {
      return 3;
    }

    if (victoriaLocalRegular) {
      return 0;
    }

    return shootoutsVisitante > shootoutsLocal ? 2 : 1;
  }

  // ==========================================
  // CONVERTIR UNA CÉDULA EN RESULTADO OFICIAL
  // ==========================================

  factory PartidoTabla.desdeCedula(
    Map<String, dynamic> cedula, {
    bool historica = false,
  }) {
    final estado = MotorTablas.normalizar(MotorTablas.texto(cedula['estado']));

    // Los borradores nuevos no cuentan.
    // La opción histórica se utiliza durante
    // la migración de cédulas anteriores.

    if (estado != 'definitiva' && !(historica && estado == 'borrador')) {
      throw const FormatException('La cédula no es definitiva.');
    }

    final id = MotorTablas.texto(cedula['id']);

    final torneo = MotorTablas.texto(cedula['torneo']);

    final categoria = MotorTablas.texto(cedula['categoria']);

    final fecha = MotorTablas.texto(cedula['fecha']);

    final jornada = MotorTablas.texto(cedula['jornada']);

    if (id.isEmpty || torneo.isEmpty || categoria.isEmpty || fecha.isEmpty) {
      throw const FormatException('Faltan datos generales del partido.');
    }

    final local = cedula['equipoLocal'];
    final visitante = cedula['equipoVisitante'];

    if (local is! Map || visitante is! Map) {
      throw const FormatException('Selecciona los dos equipos.');
    }

    final localId = MotorTablas.texto(local['id']);

    final visitanteId = MotorTablas.texto(visitante['id']);

    if (localId.isEmpty || visitanteId.isEmpty || localId == visitanteId) {
      throw const FormatException('Los equipos del partido no son válidos.');
    }

    final golesLocal = MotorTablas.leerMarcador(
      cedula['golesLocal'],
      'Goles local',
    );

    final golesVisitante = MotorTablas.leerMarcador(
      cedula['golesVisitante'],
      'Goles visitante',
    );

    final shootoutsLocal = MotorTablas.leerMarcador(
      cedula['shootoutsGolLocal'] ?? (golesLocal != golesVisitante ? 0 : null),
      'Shootouts local',
    );

    final shootoutsVisitante = MotorTablas.leerMarcador(
      cedula['shootoutsGolVisitante'] ??
          (golesLocal != golesVisitante ? 0 : null),
      'Shootouts visitante',
    );

    // ========================================
    // IDENTIFICAR PARTIDO POR DEFAULT
    // ========================================

    final indicadorDefault = cedula['porDefault'];

    if (indicadorDefault != null && indicadorDefault is! bool) {
      throw const FormatException('El tipo de resultado no es válido.');
    }

    final porDefault = indicadorDefault == true;

    if (porDefault) {
      MotorTablas.validarDefault(
        golesLocal: golesLocal,
        golesVisitante: golesVisitante,
        shootoutsLocal: shootoutsLocal,
        shootoutsVisitante: shootoutsVisitante,
      );
    }

    // ========================================
    // NO PERMITIR EMPATE SIN DEFINICIÓN
    // ========================================

    if (golesLocal == golesVisitante && shootoutsLocal == shootoutsVisitante) {
      throw const FormatException(
        'El partido está empatado. '
        'Debes definir un ganador por shootouts.',
      );
    }

    return PartidoTabla._(
      id: id,
      torneo: torneo,
      categoria: categoria,
      localId: localId,
      visitanteId: visitanteId,
      fecha: fecha,
      jornada: jornada,
      golesLocal: golesLocal,
      golesVisitante: golesVisitante,
      shootoutsLocal: shootoutsLocal,
      shootoutsVisitante: shootoutsVisitante,
      porDefault: porDefault,
    );
  }

  // ==========================================
  // OBTENER GOLES INDIVIDUALES
  // ==========================================

  // Utiliza la plantilla de la cédula original.
  // No intenta identificar jugadores antiguos
  // utilizando plantillas actuales.

  PartidoTabla conGoleoIndividual(Map<String, dynamic> cedula) {
    final original = PartidoTabla.desdeCedula(cedula, historica: true);

    if (original.id != id ||
        original.localId != localId ||
        original.visitanteId != visitanteId ||
        original.fecha != fecha ||
        original.jornada != jornada ||
        original.golesLocal != golesLocal ||
        original.golesVisitante != golesVisitante ||
        original.shootoutsLocal != shootoutsLocal ||
        original.shootoutsVisitante != shootoutsVisitante ||
        original.porDefault != porDefault ||
        !MotorTablas.mismaClasificacion(
          torneoA: torneo,
          categoriaA: categoria,
          torneoB: original.torneo,
          categoriaB: original.categoria,
        )) {
      throw const FormatException('La cédula no coincide con el resultado.');
    }

    final eventos = cedula['eventos'];

    if (eventos is! List) {
      throw const FormatException(
        'La cédula no contiene eventos verificables.',
      );
    }

    // ========================================
    // PARTIDOS POR DEFAULT
    // NO ASIGNAR GOLES A JUGADORES
    // ========================================

    if (porDefault) {
      MotorTablas.validarDefault(
        golesLocal: golesLocal,
        golesVisitante: golesVisitante,
        shootoutsLocal: shootoutsLocal,
        shootoutsVisitante: shootoutsVisitante,
      );

      for (final evento in eventos) {
        if (evento is! Map) {
          throw const FormatException('Evento inválido.');
        }

        if (evento['tipo'] == 'gol') {
          throw const FormatException(
            'Un partido por default no puede '
            'contener goles individuales.',
          );
        }
      }

      // La lista vacía indica que el resultado
      // es válido y no tiene anotadores.

      return PartidoTabla.fromJson({
        ...toJson(),
        'goleoIndividual': <Map<String, dynamic>>[],
      });
    }

    // ========================================
    // PARTIDOS NORMALES
    // CONSERVAR VALIDACIÓN DE ANOTADORES
    // ========================================

    final acumulados = <String, GolesJugadorPartido>{};

    var local = 0;
    var visitante = 0;

    for (final dato in eventos) {
      if (dato is! Map) {
        throw const FormatException('Evento inválido.');
      }

      if (dato['tipo'] != 'gol') continue;

      final lado = dato['lado'];

      if (lado != 'local' && lado != 'visitante') {
        throw const FormatException('Gol sin equipo válido.');
      }

      final esLocal = lado == 'local';

      final equipoId = esLocal ? localId : visitanteId;

      final equipo = cedula[esLocal ? 'equipoLocal' : 'equipoVisitante'] as Map;

      if (MotorTablas.texto(dato['equipoId']) != equipoId) {
        throw const FormatException('El gol no corresponde al equipo.');
      }

      final numero = int.tryParse(MotorTablas.texto(dato['numero']));

      final plantilla = equipo['jugadores'];

      if (numero == null || plantilla is! List) {
        throw const FormatException('Gol sin jugador identificable.');
      }

      final coincidencias = plantilla
          .whereType<Map>()
          .where((j) => int.tryParse(MotorTablas.texto(j['numero'])) == numero)
          .toList();

      if (coincidencias.length != 1) {
        throw const FormatException('No se pudo identificar al anotador.');
      }

      final jugador = coincidencias.single;

      final jugadorId = MotorTablas.texto(jugador['id']);

      final nombre = MotorTablas.texto(jugador['nombre']);

      final nombreEquipo = MotorTablas.texto(equipo['nombre']);

      if (jugadorId.isEmpty ||
          nombre.isEmpty ||
          nombreEquipo.isEmpty ||
          MotorTablas.normalizar(MotorTablas.texto(dato['jugador'])) !=
              MotorTablas.normalizar(nombre)) {
        throw const FormatException('Gol sin identidad verificable.');
      }

      final previo = acumulados[jugadorId];

      if (previo != null && previo.equipoId != equipoId) {
        throw const FormatException('Jugador repetido en ambos equipos.');
      }

      acumulados[jugadorId] = GolesJugadorPartido(
        jugadorId: jugadorId,
        nombre: nombre,
        equipoId: equipoId,
        equipo: nombreEquipo,
        goles: (previo?.goles ?? 0) + 1,
      );

      if (esLocal) {
        local++;
      } else {
        visitante++;
      }
    }

    // La validación original permanece intacta
    // para todos los partidos normales.

    if (local != golesLocal || visitante != golesVisitante) {
      throw const FormatException(
        'Los goles individuales no coinciden '
        'con el marcador.',
      );
    }

    return PartidoTabla.fromJson({
      ...toJson(),
      'goleoIndividual': acumulados.values.map((e) => e.toJson()).toList(),
    });
  }

  // ==========================================
  // RETIRAR ESTADÍSTICAS DE UN EQUIPO
  // ==========================================

  // Conserva las estadísticas del rival
  // cuando un equipo cambia de clasificación
  // o se elimina definitivamente.

  PartidoTabla retirarEquipo(String equipoId) {
    return PartidoTabla._(
      id: id,
      torneo: torneo,
      categoria: categoria,
      localId: localId,
      visitanteId: visitanteId,
      fecha: fecha,
      jornada: jornada,
      golesLocal: golesLocal,
      golesVisitante: golesVisitante,
      shootoutsLocal: shootoutsLocal,
      shootoutsVisitante: shootoutsVisitante,
      porDefault: porDefault,
      goleoIndividual: goleoIndividual,
      contabilizarLocal: contabilizarLocal && localId != equipoId,
      contabilizarVisitante: contabilizarVisitante && visitanteId != equipoId,
    );
  }

  // ==========================================
  // PREPARAR RESULTADO PARA ALMACENAMIENTO
  // ==========================================

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'torneo': torneo,
      'categoria': categoria,
      'localId': localId,
      'visitanteId': visitanteId,
      'fecha': fecha,
      'jornada': jornada,
      'golesLocal': golesLocal,
      'golesVisitante': golesVisitante,
      'shootoutsLocal': shootoutsLocal,
      'shootoutsVisitante': shootoutsVisitante,
      'porDefault': porDefault,

      if (goleoIndividual != null)
        'goleoIndividual': goleoIndividual!.map((g) => g.toJson()).toList(),

      'contabilizarLocal': contabilizarLocal,
      'contabilizarVisitante': contabilizarVisitante,
    };
  }

  // ==========================================
  // RECUPERAR RESULTADO ALMACENADO
  // ==========================================

  factory PartidoTabla.fromJson(Map<String, dynamic> json) {
    final validado = PartidoTabla.desdeCedula({
      'id': json['id'],
      'estado': 'definitiva',
      'torneo': json['torneo'],
      'categoria': json['categoria'],
      'fecha': json['fecha'],
      'jornada': json['jornada'],

      'equipoLocal': {'id': json['localId']},

      'equipoVisitante': {'id': json['visitanteId']},

      'golesLocal': json['golesLocal'],
      'golesVisitante': json['golesVisitante'],
      'shootoutsGolLocal': json['shootoutsLocal'],
      'shootoutsGolVisitante': json['shootoutsVisitante'],

      'porDefault': json['porDefault'],
    });

    List<GolesJugadorPartido>? detalle;

    if (json['goleoIndividual'] != null) {
      detalle = List<GolesJugadorPartido>.unmodifiable(
        (json['goleoIndividual'] as List).map(
          (g) =>
              GolesJugadorPartido.fromJson(Map<String, dynamic>.from(g as Map)),
        ),
      );
    }

    // Impedir que un resultado administrativo
    // recuperado del almacenamiento contenga
    // goles asignados a jugadores.

    if (validado.porDefault) {
      if (detalle != null && detalle.isNotEmpty) {
        throw const FormatException(
          'Un resultado por default no puede '
          'contener anotadores.',
        );
      }

      detalle = const <GolesJugadorPartido>[];
    }

    return PartidoTabla._(
      id: validado.id,
      torneo: validado.torneo,
      categoria: validado.categoria,
      localId: validado.localId,
      visitanteId: validado.visitanteId,
      fecha: validado.fecha,
      jornada: validado.jornada,
      golesLocal: validado.golesLocal,
      golesVisitante: validado.golesVisitante,
      shootoutsLocal: validado.shootoutsLocal,
      shootoutsVisitante: validado.shootoutsVisitante,
      porDefault: validado.porDefault,
      goleoIndividual: detalle,
      contabilizarLocal: json['contabilizarLocal'] != false,
      contabilizarVisitante: json['contabilizarVisitante'] != false,
    );
  }
}

// ==========================================
// ESTADÍSTICAS DE CADA EQUIPO
// ==========================================

class FilaTabla {
  final String equipoId;
  final String nombre;

  int posicion = 0;

  int jugados = 0;
  int ganados = 0;
  int empatados = 0;
  int perdidos = 0;

  int golesFavor = 0;
  int golesContra = 0;

  int puntos = 0;

  // Estadísticas adicionales de shootouts.

  int shootoutsGanados = 0;
  int shootoutsPerdidos = 0;

  FilaTabla({required this.equipoId, required this.nombre});

  int get diferenciaGoles => golesFavor - golesContra;

  bool get clasificado => posicion >= 1 && posicion <= 4;

  // ==========================================
  // ACTUALIZAR ESTADÍSTICAS
  // ==========================================

  void _registrar({
    required int golesFavor,
    required int golesContra,
    required int puntos,
  }) {
    jugados++;

    this.golesFavor += golesFavor;
    this.golesContra += golesContra;
    this.puntos += puntos;

    if (golesFavor > golesContra) {
      ganados++;
    } else if (golesFavor < golesContra) {
      perdidos++;
    } else {
      empatados++;

      if (puntos == 2) {
        shootoutsGanados++;
      } else if (puntos == 1) {
        shootoutsPerdidos++;
      }
    }
  }

  // ==========================================
  // CONVERTIR ESTADÍSTICAS
  // ==========================================

  Map<String, dynamic> toJson() {
    return {
      'equipoId': equipoId,
      'nombre': nombre,
      'posicion': posicion,
      'pj': jugados,
      'pg': ganados,
      'pe': empatados,
      'pp': perdidos,
      'gf': golesFavor,
      'gc': golesContra,
      'dg': diferenciaGoles,
      'pts': puntos,
      'shootoutsGanados': shootoutsGanados,
      'shootoutsPerdidos': shootoutsPerdidos,
      'clasificado': clasificado,
    };
  }
}

// ==========================================
// RESUMEN INDIVIDUAL DE GOLES
// ==========================================

// No requiere conservar la cédula ni sus firmas.

class GolesJugadorPartido {
  final String jugadorId;
  final String nombre;
  final String equipoId;
  final String equipo;
  final int goles;

  const GolesJugadorPartido({
    required this.jugadorId,
    required this.nombre,
    required this.equipoId,
    required this.equipo,
    required this.goles,
  });

  Map<String, dynamic> toJson() => {
    'jugadorId': jugadorId,
    'nombre': nombre,
    'equipoId': equipoId,
    'equipo': equipo,
    'goles': goles,
  };

  factory GolesJugadorPartido.fromJson(Map<String, dynamic> json) {
    final jugadorId = MotorTablas.texto(json['jugadorId']);

    final nombre = MotorTablas.texto(json['nombre']);

    final equipoId = MotorTablas.texto(json['equipoId']);

    final equipo = MotorTablas.texto(json['equipo']);

    final goles = MotorTablas.leerMarcador(json['goles'], 'Goles individuales');

    if (jugadorId.isEmpty ||
        nombre.isEmpty ||
        equipoId.isEmpty ||
        equipo.isEmpty ||
        goles == 0) {
      throw const FormatException('Detalle de goleo inválido.');
    }

    return GolesJugadorPartido(
      jugadorId: jugadorId,
      nombre: nombre,
      equipoId: equipoId,
      equipo: equipo,
      goles: goles,
    );
  }
}

// ==========================================
// RESULTADO DE TABLA DE GOLEO
// ==========================================

class ResultadoGoleo {
  final List<GolesJugadorPartido> filas;

  // Partidos con goles que no pudieron
  // atribuirse de forma verificable.

  final int partidosSinDetalle;

  const ResultadoGoleo({required this.filas, required this.partidosSinDetalle});
}

// ==========================================
// MOTOR DE GOLEO INDIVIDUAL
// ==========================================

class MotorGoleo {
  static ResultadoGoleo calcular({
    required String torneo,
    required String categoria,
    required List<PartidoTabla> partidos,
    required List<Map<String, dynamic>> equipos,
  }) {
    final nombresEquipo = <String, String>{};
    final nombresJugador = <String, String>{};

    for (final e in equipos) {
      if (!MotorTablas.mismaClasificacion(
        torneoA: MotorTablas.texto(e['torneo']),
        categoriaA: MotorTablas.texto(e['categoria']),
        torneoB: torneo,
        categoriaB: categoria,
      )) {
        continue;
      }

      final id = MotorTablas.texto(e['id']);

      nombresEquipo[id] = MotorTablas.texto(e['nombre']);

      final plantilla = e['jugadores'];

      if (plantilla is List) {
        for (final j in plantilla.whereType<Map>()) {
          final jugadorId = MotorTablas.texto(j['id']);

          if (jugadorId.isNotEmpty) {
            nombresJugador[jugadorId] = MotorTablas.texto(j['nombre']);
          }
        }
      }
    }

    final totales = <String, GolesJugadorPartido>{};

    final procesados = <String>{};

    var incompletos = 0;

    for (final p in partidos) {
      if (!MotorTablas.mismaClasificacion(
            torneoA: p.torneo,
            categoriaA: p.categoria,
            torneoB: torneo,
            categoriaB: categoria,
          ) ||
          !procesados.add(p.id)) {
        continue;
      }

      // ======================================
      // EXCLUIR RESULTADOS ADMINISTRATIVOS
      // DEL GOLEO INDIVIDUAL
      // ======================================

      if (p.porDefault) {
        continue;
      }

      final local = p.contabilizarLocal && nombresEquipo.containsKey(p.localId);

      final visitante =
          p.contabilizarVisitante && nombresEquipo.containsKey(p.visitanteId);

      final detalle = p.goleoIndividual;

      if (detalle == null) {
        if ((local && p.golesLocal > 0) ||
            (visitante && p.golesVisitante > 0)) {
          incompletos++;
        }

        continue;
      }

      for (final g in detalle) {
        if (!(local && g.equipoId == p.localId) &&
            !(visitante && g.equipoId == p.visitanteId)) {
          continue;
        }

        final anterior = totales[g.jugadorId];

        totales[g.jugadorId] = GolesJugadorPartido(
          jugadorId: g.jugadorId,
          equipoId: g.equipoId,
          nombre: nombresJugador[g.jugadorId] ?? g.nombre,
          equipo: nombresEquipo[g.equipoId] ?? g.equipo,
          goles: (anterior?.goles ?? 0) + g.goles,
        );
      }
    }

    // ========================================
    // ORDEN OFICIAL DEL GOLEO
    // ========================================

    final filas = totales.values.toList()
      ..sort((a, b) {
        // 1. Mayor cantidad de goles.

        final goles = b.goles.compareTo(a.goles);

        if (goles != 0) return goles;

        // 2. Orden alfabético del jugador.

        final nombre = MotorTablas.normalizar(a.nombre)
            .compareTo(MotorTablas.normalizar(b.nombre));

        if (nombre != 0) return nombre;

        // 3. Orden alfabético del equipo.

        final equipo = MotorTablas.normalizar(a.equipo)
            .compareTo(MotorTablas.normalizar(b.equipo));

        if (equipo != 0) return equipo;

        // 4. Identidad única del jugador.

        return a.jugadorId.compareTo(b.jugadorId);
      });

    // Únicamente mostrar los cinco mejores.

    return ResultadoGoleo(
      filas: List.unmodifiable(filas.take(5)),
      partidosSinDetalle: incompletos,
    );
  }
}
