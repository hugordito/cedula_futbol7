import 'dart:convert';
import 'dart:io';

import 'lib/motor_tablas.dart';

// ==============================================
// PRUEBAS AUTOMATIZADAS DE PARTIDOS POR DEFAULT
// ARENA MOUSTACHE
// ==============================================

int aprobadas = 0;
int fallidas = 0;

// ==============================================
// FUNCIONES DE PRUEBA
// ==============================================

void comprobar(bool condicion, String mensaje) {
  if (!condicion) {
    throw StateError(mensaje);
  }
}

void prueba(String nombre, void Function() ejecutar) {
  try {
    ejecutar();

    aprobadas++;

    stdout.writeln('[OK] $nombre');
  } catch (e) {
    fallidas++;

    stdout.writeln('[ERROR] $nombre');
    stdout.writeln('        $e');
  }
}

void debeRechazar(void Function() ejecutar) {
  try {
    ejecutar();
  } on FormatException {
    return;
  }

  throw StateError(
    'Se aceptó un resultado que debía rechazarse.',
  );
}

// ==============================================
// EQUIPOS FICTICIOS
// ==============================================

final equipoLocal = <String, dynamic>{
  'id': 'equipo_azul',
  'nombre': 'AZUL',
  'torneo': 'INTERNO',
  'categoria': '2016',
  'jugadores': [
    {
      'id': 'jugador_001',
      'numero': 10,
      'nombre': 'ALBERTO',
    },
    {
      'id': 'jugador_002',
      'numero': 7,
      'nombre': 'CARLOS',
    },
  ],
};

final equipoVisitante = <String, dynamic>{
  'id': 'equipo_verde',
  'nombre': 'VERDE',
  'torneo': 'INTERNO',
  'categoria': '2016',
  'jugadores': [
    {
      'id': 'jugador_003',
      'numero': 9,
      'nombre': 'DANIEL',
    },
  ],
};

final equipos = <Map<String, dynamic>>[
  equipoLocal,
  equipoVisitante,
];

// ==============================================
// GENERAR EVENTOS DE GOLES NORMALES
// ==============================================

Map<String, dynamic> golLocal() {
  return {
    'tipo': 'gol',
    'lado': 'local',
    'equipoId': 'equipo_azul',
    'numero': 10,
    'jugador': 'ALBERTO',
  };
}

Map<String, dynamic> golVisitante() {
  return {
    'tipo': 'gol',
    'lado': 'visitante',
    'equipoId': 'equipo_verde',
    'numero': 9,
    'jugador': 'DANIEL',
  };
}

// ==============================================
// GENERAR CÉDULAS FICTICIAS
// ==============================================

Map<String, dynamic> crearCedula({
  required String id,
  required int golesLocal,
  required int golesVisitante,
  bool porDefault = false,
  int shootoutsLocal = 0,
  int shootoutsVisitante = 0,
  String estado = 'definitiva',
  List<Map<String, dynamic>>? eventos,
}) {
  return {
    'id': id,
    'estado': estado,
    'torneo': 'INTERNO',
    'categoria': '2016',
    'fecha': '04/12/2026',
    'jornada': '1',
    'equipoLocal': equipoLocal,
    'equipoVisitante': equipoVisitante,
    'golesLocal': golesLocal,
    'golesVisitante': golesVisitante,
    'shootoutsGolLocal': shootoutsLocal,
    'shootoutsGolVisitante': shootoutsVisitante,
    'porDefault': porDefault,
    'eventos': eventos ?? <Map<String, dynamic>>[],
  };
}

PartidoTabla crearPartido(
    Map<String, dynamic> cedula,
    ) {
  return PartidoTabla.desdeCedula(
    cedula,
  ).conGoleoIndividual(cedula);
}

List<FilaTabla> calcularPosiciones(
    List<PartidoTabla> partidos,
    ) {
  return MotorTablas.calcular(
    torneo: 'INTERNO',
    categoria: '2016',
    equipos: equipos,
    partidos: partidos,
  );
}

ResultadoGoleo calcularGoleo(
    List<PartidoTabla> partidos,
    ) {
  return MotorGoleo.calcular(
    torneo: 'INTERNO',
    categoria: '2016',
    equipos: equipos,
    partidos: partidos,
  );
}

// ==============================================
// EJECUTAR TODAS LAS PRUEBAS
// ==============================================

void main() {
  stdout.writeln('');
  stdout.writeln('====================================');
  stdout.writeln(' ARENA MOUSTACHE - PRUEBAS DEFAULT');
  stdout.writeln('====================================');
  stdout.writeln('');

  // ============================================
  // PRUEBA 1: DEFAULT A FAVOR DEL LOCAL
  // ============================================

  prueba('Default local 2-0', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_001',
        golesLocal: 2,
        golesVisitante: 0,
        porDefault: true,
      ),
    );

    comprobar(
      partido.porDefault,
      'No se reconoció el default.',
    );

    comprobar(
      partido.puntosLocal == 3 &&
          partido.puntosVisitante == 0,
      'Puntuación incorrecta.',
    );
  });

  // ============================================
  // PRUEBA 2: DEFAULT A FAVOR DEL VISITANTE
  // ============================================

  prueba('Default visitante 0-2', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_002',
        golesLocal: 0,
        golesVisitante: 2,
        porDefault: true,
      ),
    );

    comprobar(
      partido.puntosLocal == 0 &&
          partido.puntosVisitante == 3,
      'Puntuación incorrecta.',
    );
  });

  // ============================================
  // PRUEBA 3: MARCADOR INCORRECTO
  // ============================================

  prueba('Rechazar default 3-0', () {
    debeRechazar(() {
      crearPartido(
        crearCedula(
          id: 'default_003',
          golesLocal: 3,
          golesVisitante: 0,
          porDefault: true,
        ),
      );
    });
  });

  // ============================================
  // PRUEBA 4: DEFAULT EMPATADO
  // ============================================

  prueba('Rechazar default empatado', () {
    debeRechazar(() {
      crearPartido(
        crearCedula(
          id: 'default_004',
          golesLocal: 2,
          golesVisitante: 2,
          porDefault: true,
        ),
      );
    });
  });

  // ============================================
  // PRUEBA 5: DEFAULT CON SHOOTOUTS
  // ============================================

  prueba('Rechazar default con shootouts', () {
    debeRechazar(() {
      crearPartido(
        crearCedula(
          id: 'default_005',
          golesLocal: 2,
          golesVisitante: 0,
          porDefault: true,
          shootoutsLocal: 1,
        ),
      );
    });
  });

  // ============================================
  // PRUEBA 6: DEFAULT CON ANOTADORES
  // ============================================

  prueba('Rechazar default con goles individuales', () {
    debeRechazar(() {
      crearPartido(
        crearCedula(
          id: 'default_006',
          golesLocal: 2,
          golesVisitante: 0,
          porDefault: true,
          eventos: [golLocal(), golLocal()],
        ),
      );
    });
  });

  // ============================================
  // PRUEBA 7: VALIDACIÓN DE PARTIDO NORMAL
  // ============================================

  prueba('Rechazar partido normal sin anotadores', () {
    debeRechazar(() {
      crearPartido(
        crearCedula(
          id: 'normal_001',
          golesLocal: 2,
          golesVisitante: 0,
        ),
      );
    });
  });

  // ============================================
  // PRUEBA 8: ESTADÍSTICAS DE EQUIPOS
  // ============================================

  prueba('Default suma puntos y goles al equipo', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_008',
        golesLocal: 2,
        golesVisitante: 0,
        porDefault: true,
      ),
    );

    final filas = calcularPosiciones([partido]);

    final azul = filas.firstWhere(
          (f) => f.equipoId == 'equipo_azul',
    );

    final verde = filas.firstWhere(
          (f) => f.equipoId == 'equipo_verde',
    );

    comprobar(
      azul.jugados == 1 &&
          azul.ganados == 1 &&
          azul.golesFavor == 2 &&
          azul.golesContra == 0 &&
          azul.diferenciaGoles == 2 &&
          azul.puntos == 3,
      'Estadísticas incorrectas del ganador.',
    );

    comprobar(
      verde.jugados == 1 &&
          verde.perdidos == 1 &&
          verde.golesFavor == 0 &&
          verde.golesContra == 2 &&
          verde.diferenciaGoles == -2 &&
          verde.puntos == 0,
      'Estadísticas incorrectas del perdedor.',
    );
  });

  // ============================================
  // PRUEBA 9: NO SUMAR GOLEO INDIVIDUAL
  // ============================================

  prueba('Default no suma goles a jugadores', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_009',
        golesLocal: 2,
        golesVisitante: 0,
        porDefault: true,
      ),
    );

    final goleo = calcularGoleo([partido]);

    comprobar(
      goleo.filas.isEmpty,
      'Se encontraron anotadores inexistentes.',
    );

    comprobar(
      goleo.partidosSinDetalle == 0,
      'El default se marcó como incompleto.',
    );
  });

  // ============================================
  // PRUEBA 10: COMBINAR NORMAL Y DEFAULT
  // ============================================

  prueba('Combinar partido normal y default', () {
    final normal = crearPartido(
      crearCedula(
        id: 'normal_010',
        golesLocal: 3,
        golesVisitante: 1,
        eventos: [
          golLocal(),
          golLocal(),
          golLocal(),
          golVisitante(),
        ],
      ),
    );

    final administrativo = crearPartido(
      crearCedula(
        id: 'default_010',
        golesLocal: 2,
        golesVisitante: 0,
        porDefault: true,
      ),
    );

    final partidos = [normal, administrativo];

    final filas = calcularPosiciones(partidos);

    final azul = filas.firstWhere(
          (f) => f.equipoId == 'equipo_azul',
    );

    comprobar(
      azul.jugados == 2 &&
          azul.ganados == 2 &&
          azul.golesFavor == 5 &&
          azul.golesContra == 1 &&
          azul.puntos == 6,
      'Estadísticas acumuladas incorrectas.',
    );

    final goleo = calcularGoleo(partidos);

    comprobar(
      goleo.filas.length == 2,
      'Cantidad incorrecta de goleadores.',
    );

    final alberto = goleo.filas.firstWhere(
          (f) => f.jugadorId == 'jugador_001',
    );

    final daniel = goleo.filas.firstWhere(
          (f) => f.jugadorId == 'jugador_003',
    );

    comprobar(
      alberto.goles == 3 && daniel.goles == 1,
      'Los goles administrativos afectaron el goleo.',
    );
  });

  // ============================================
  // PRUEBA 11: SERIALIZACIÓN Y RECUPERACIÓN
  // ============================================

  prueba('Conservar default después de guardar JSON', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_011',
        golesLocal: 0,
        golesVisitante: 2,
        porDefault: true,
      ),
    );

    final texto = jsonEncode(partido.toJson());

    final recuperado = PartidoTabla.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(texto) as Map,
      ),
    );

    comprobar(
      recuperado.porDefault &&
          recuperado.golesLocal == 0 &&
          recuperado.golesVisitante == 2,
      'Se perdió la información del default.',
    );

    comprobar(
      recuperado.goleoIndividual != null &&
          recuperado.goleoIndividual!.isEmpty,
      'Se perdió el detalle vacío del goleo.',
    );
  });

  // ============================================
  // PRUEBA 12: EVITAR DUPLICADOS
  // ============================================

  prueba('No duplicar puntos de un default', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_012',
        golesLocal: 2,
        golesVisitante: 0,
        porDefault: true,
      ),
    );

    final filas = calcularPosiciones([
      partido,
      partido,
    ]);

    final azul = filas.firstWhere(
          (f) => f.equipoId == 'equipo_azul',
    );

    comprobar(
      azul.jugados == 1 &&
          azul.puntos == 3 &&
          azul.golesFavor == 2,
      'Se duplicó el resultado administrativo.',
    );
  });

  // ============================================
  // PRUEBA 13: NO CONTABILIZAR BORRADORES
  // ============================================

  prueba('Rechazar default sin finalizar', () {
    debeRechazar(() {
      crearPartido(
        crearCedula(
          id: 'default_013',
          golesLocal: 2,
          golesVisitante: 0,
          porDefault: true,
          estado: 'borrador',
        ),
      );
    });
  });

  // ============================================
  // PRUEBA 14: COMPATIBILIDAD CON REGISTROS
  // ANTERIORES
  // ============================================

  prueba('Compatibilidad con partidos anteriores', () {
    final cedula = crearCedula(
      id: 'normal_014',
      golesLocal: 2,
      golesVisitante: 0,
      eventos: [golLocal(), golLocal()],
    );

    cedula.remove('porDefault');

    final partido = crearPartido(cedula);

    final json = partido.toJson();

    json.remove('porDefault');

    final recuperado = PartidoTabla.fromJson(json);

    comprobar(
      !recuperado.porDefault,
      'El partido anterior se convirtió en default.',
    );

    final goleo = calcularGoleo([recuperado]);

    comprobar(
      goleo.filas.length == 1 &&
          goleo.filas.first.goles == 2,
      'Se perdieron goles de registros anteriores.',
    );
  });

  // ============================================
  // PRUEBA 15: CONSERVAR DEFAULT AL RETIRAR EQUIPO
  // ============================================

  prueba('Conservar default al retirar un equipo', () {
    final partido = crearPartido(
      crearCedula(
        id: 'default_015',
        golesLocal: 2,
        golesVisitante: 0,
        porDefault: true,
      ),
    );

    final actualizado = partido.retirarEquipo(
      'equipo_verde',
    );

    comprobar(
      actualizado.porDefault,
      'Se perdió el indicador de default.',
    );

    comprobar(
      actualizado.contabilizarLocal &&
          !actualizado.contabilizarVisitante,
      'Se alteraron las estadísticas del rival.',
    );

    final filas = calcularPosiciones([actualizado]);

    final azul = filas.firstWhere(
          (f) => f.equipoId == 'equipo_azul',
    );

    comprobar(
      azul.puntos == 3 && azul.golesFavor == 2,
      'El ganador perdió sus estadísticas.',
    );
  });

  // ============================================
  // RESULTADOS FINALES
  // ============================================

  stdout.writeln('');
  stdout.writeln('====================================');
  stdout.writeln(' RESULTADOS DE LAS PRUEBAS');
  stdout.writeln('====================================');
  stdout.writeln('Total: ${aprobadas + fallidas}');
  stdout.writeln('Aprobadas: $aprobadas');
  stdout.writeln('Fallidas: $fallidas');
  stdout.writeln('====================================');

  if (fallidas == 0) {
    stdout.writeln('TODAS LAS PRUEBAS PASARON.');
  } else {
    stdout.writeln('EXISTEN PRUEBAS FALLIDAS.');
    exitCode = 1;
  }
}