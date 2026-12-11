import 'dart:convert';
import 'dart:io';

import 'lib/motor_tablas.dart';
import 'lib/motor_expulsiones.dart';

int aprobadas = 0;
int fallidas = 0;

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
    stdout.writeln('[ERROR] $nombre: $e');
  }
}

void debeRechazar(void Function() ejecutar) {
  try {
    ejecutar();
  } on FormatException {
    return;
  }

  throw StateError('La operación debía ser rechazada.');
}

// ================================================
// EQUIPOS DE PRUEBA
// ================================================

Map<String, dynamic> equipoAzul() => {
  'id': 'azul',
  'nombre': 'AZUL',
  'torneo': 'PRUEBAS',
  'categoria': '2016',
  'jugadores': [
    {
      'id': 'jugador_1',
      'numero': 10,
      'nombre': 'ALBERTO',
    },
    {
      'id': 'jugador_2',
      'numero': 7,
      'nombre': 'CARLOS',
    },
  ],
};

Map<String, dynamic> equipoVerde() => {
  'id': 'verde',
  'nombre': 'VERDE',
  'torneo': 'PRUEBAS',
  'categoria': '2016',
  'jugadores': [
    {
      'id': 'jugador_3',
      'numero': 9,
      'nombre': 'DANIEL',
    },
  ],
};

// ================================================
// GENERAR TARJETAS
// ================================================

Map<String, dynamic> tarjeta(
    String tipo, {
      String lado = 'local',
      String equipoId = 'azul',
      int numero = 10,
      String jugador = 'ALBERTO',
    }) {
  return {
    'tipo': tipo,
    'lado': lado,
    'equipoId': equipoId,
    'numero': numero,
    'jugador': jugador,
    'periodo': 'Primer medio',
    'minuto': 10,
    'causa': 'Conducta antideportiva',
  };
}

// ================================================
// GENERAR CÉDULAS DE PRUEBA
// ================================================

Map<String, dynamic> cedula({
  String id = 'partido_1',
  String torneo = 'PRUEBAS',
  String categoria = '2016',
  String estado = 'definitiva',
  bool porDefault = false,
  List<Map<String, dynamic>> tarjetas = const [],
}) {
  return {
    'id': id,
    'estado': estado,
    'torneo': torneo,
    'categoria': categoria,
    'fecha': '06/12/2026',
    'jornada': '1',

    'equipoLocal': equipoAzul(),
    'equipoVisitante': equipoVerde(),

    'golesLocal': porDefault ? 2 : 1,
    'golesVisitante': 0,

    'shootoutsGolLocal': 0,
    'shootoutsGolVisitante': 0,

    'porDefault': porDefault,

    'eventos': [
      if (!porDefault)
        {
          'tipo': 'gol',
          'lado': 'local',
          'equipoId': 'azul',
          'numero': 10,
          'jugador': 'ALBERTO',
          'periodo': 'Primer medio',
          'minuto': 5,
        },
      ...tarjetas,
    ],
  };
}

List<ExpulsionPartido> detectar(
    List<Map<String, dynamic>> tarjetas,
    ) {
  return MotorExpulsiones.detectar(
    cedula: cedula(tarjetas: tarjetas),
    temporada: 1,
  );
}

SancionArena sancionPendiente() {
  final expulsion = detectar([
    tarjeta('roja'),
  ]).single;

  return SancionArena.pendiente(expulsion);
}

PartidoTabla partidoPosterior(
    String id, {
      bool porDefault = false,
      String torneo = 'PRUEBAS',
    }) {
  return PartidoTabla.desdeCedula(
    cedula(
      id: id,
      porDefault: porDefault,
      torneo: torneo,
    ),
  );
}

// ================================================
// PRUEBAS AUTOMATIZADAS
// ================================================

void main() {
  stdout.writeln(
    '========================================',
  );

  stdout.writeln(
    'PRUEBAS DEL MOTOR DE EXPULSIONES',
  );

  stdout.writeln(
    '========================================',
  );

  prueba('1. Una amarilla no genera expulsión', () {
    final resultado = detectar([
      tarjeta('amarilla'),
    ]);

    comprobar(
      resultado.isEmpty,
      'Una amarilla no debe expulsar.',
    );
  });

  prueba('2. Roja directa genera expulsión', () {
    final resultado = detectar([
      tarjeta('roja'),
    ]);

    comprobar(
      resultado.length == 1 &&
          resultado.single.tipo ==
              TipoExpulsion.rojaDirecta,
      'No se detectó la roja directa.',
    );
  });

  prueba('3. Doble amarilla genera expulsión', () {
    final resultado = detectar([
      tarjeta('amarilla'),
      tarjeta('amarilla'),
    ]);

    comprobar(
      resultado.length == 1 &&
          resultado.single.tipo ==
              TipoExpulsion.dobleAmarilla,
      'No se detectó la doble amarilla.',
    );
  });

  prueba('4. Doble amarilla y roja no duplican', () {
    final resultado = detectar([
      tarjeta('amarilla'),
      tarjeta('amarilla'),
      tarjeta('roja'),
    ]);

    comprobar(
      resultado.length == 1,
      'Se duplicó la expulsión.',
    );
  });

  prueba('5. Expulsiones en ambos equipos', () {
    final resultado = detectar([
      tarjeta('roja'),
      tarjeta(
        'roja',
        lado: 'visitante',
        equipoId: 'verde',
        numero: 9,
        jugador: 'DANIEL',
      ),
    ]);

    comprobar(
      resultado.length == 2,
      'Deben existir dos expulsiones.',
    );
  });

  prueba('6. Identidad permanente del jugador', () {
    final resultado = detectar([
      tarjeta('roja'),
    ]).single;

    comprobar(
      resultado.jugadorId == 'jugador_1' &&
          resultado.equipoId == 'azul' &&
          resultado.numero == 10,
      'Identidad incorrecta.',
    );
  });

  prueba('7. Rechazar tarjeta de otro equipo', () {
    debeRechazar(() {
      detectar([
        tarjeta(
          'roja',
          equipoId: 'equipo_incorrecto',
        ),
      ]);
    });
  });

  prueba('8. Rechazar jugador inexistente', () {
    debeRechazar(() {
      detectar([
        tarjeta('roja', numero: 99),
      ]);
    });
  });

  prueba('9. Rechazar cédulas no definitivas', () {
    debeRechazar(() {
      MotorExpulsiones.detectar(
        cedula: cedula(
          estado: 'borrador',
          tarjetas: [tarjeta('roja')],
        ),
        temporada: 1,
      );
    });
  });

  prueba('10. Expulsión pendiente de sanción', () {
    final sancion = sancionPendiente();

    comprobar(
      sancion.pendienteAsignacion &&
          sancion.bloqueado &&
          sancion.partidosPendientes == null,
      'Estado pendiente incorrecto.',
    );
  });

  prueba('11. Asignar tres partidos', () {
    final sancion = sancionPendiente().asignar(3);

    comprobar(
      sancion.partidosPendientes == 3 &&
          sancion.bloqueado &&
          !sancion.pendienteAsignacion,
      'Suspensión incorrecta.',
    );
  });

  prueba('12. Rechazar duraciones inválidas', () {
    debeRechazar(() {
      sancionPendiente().asignar(0);
    });

    debeRechazar(() {
      sancionPendiente().asignar(-1);
    });
  });

  prueba('13. Descontar partido posterior', () {
    final sancion = sancionPendiente()
        .asignar(3)
        .registrarPartidoPosterior(
      partido: partidoPosterior('partido_2'),
      temporada: 1,
      contarDefault: true,
    );

    comprobar(
      sancion.partidosPendientes == 2,
      'No se descontó el partido.',
    );
  });

  prueba('14. Impedir descuentos duplicados', () {
    final partido = partidoPosterior('partido_2');

    var sancion = sancionPendiente().asignar(3);

    for (int i = 0; i < 2; i++) {
      sancion = sancion.registrarPartidoPosterior(
        partido: partido,
        temporada: 1,
        contarDefault: true,
      );
    }

    comprobar(
      sancion.partidosPendientes == 2,
      'Se descontó dos veces.',
    );
  });

  prueba('15. No descontar el partido de expulsión', () {
    final sancion = sancionPendiente()
        .asignar(3)
        .registrarPartidoPosterior(
      partido: partidoPosterior('partido_1'),
      temporada: 1,
      contarDefault: true,
    );

    comprobar(
      sancion.partidosPendientes == 3,
      'Se descontó el partido de origen.',
    );
  });

  prueba('16. No descontar partidos de otro torneo', () {
    final sancion = sancionPendiente()
        .asignar(3)
        .registrarPartidoPosterior(
      partido: partidoPosterior(
        'partido_2',
        torneo: 'OTRO TORNEO',
      ),
      temporada: 1,
      contarDefault: true,
    );

    comprobar(
      sancion.partidosPendientes == 3,
      'Se descontó un partido ajeno.',
    );
  });

  prueba('17. No mezclar temporadas', () {
    final sancion = sancionPendiente()
        .asignar(3)
        .registrarPartidoPosterior(
      partido: partidoPosterior('partido_2'),
      temporada: 2,
      contarDefault: true,
    );

    comprobar(
      sancion.partidosPendientes == 3,
      'Se mezclaron temporadas.',
    );
  });

  prueba('18. Habilitar jugador al cumplir sanción', () {
    var sancion = sancionPendiente().asignar(3);

    for (int i = 2; i <= 4; i++) {
      sancion = sancion.registrarPartidoPosterior(
        partido: partidoPosterior('partido_$i'),
        temporada: 1,
        contarDefault: true,
      );
    }

    comprobar(
      sancion.partidosPendientes == 0 &&
          sancion.cumplida &&
          !sancion.bloqueado,
      'El jugador debería estar habilitado.',
    );
  });

  prueba('19. Nunca descontar por debajo de cero', () {
    var sancion = sancionPendiente().asignar(1);

    for (int i = 2; i <= 4; i++) {
      sancion = sancion.registrarPartidoPosterior(
        partido: partidoPosterior('partido_$i'),
        temporada: 1,
        contarDefault: true,
      );
    }

    comprobar(
      sancion.partidosPendientes == 0,
      'La sanción no puede ser negativa.',
    );
  });

  prueba('20. Guardar y recuperar suspensión JSON', () {
    final original = sancionPendiente()
        .asignar(3)
        .registrarPartidoPosterior(
      partido: partidoPosterior('partido_2'),
      temporada: 1,
      contarDefault: true,
    );

    final recuperada = SancionArena.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(
          jsonEncode(original.toJson()),
        ) as Map,
      ),
    );

    comprobar(
      recuperada.id == original.id &&
          recuperada.partidosPendientes == 2 &&
          recuperada.partidosCumplidos.length == 1,
      'La suspensión no se recuperó correctamente.',
    );
  });

  prueba('21. Default según regla configurable', () {
    final partido = partidoPosterior(
      'partido_2',
      porDefault: true,
    );

    final sancion = sancionPendiente().asignar(3);

    final contando = sancion.registrarPartidoPosterior(
      partido: partido,
      temporada: 1,
      contarDefault: true,
    );

    final sinContar = sancion.registrarPartidoPosterior(
      partido: partido,
      temporada: 1,
      contarDefault: false,
    );

    comprobar(
      contando.partidosPendientes == 2 &&
          sinContar.partidosPendientes == 3,
      'Regla de default incorrecta.',
    );
  });

  prueba('22. No descontar si falta asignar sanción', () {
    final sancion = sancionPendiente()
        .registrarPartidoPosterior(
      partido: partidoPosterior('partido_2'),
      temporada: 1,
      contarDefault: true,
    );

    comprobar(
      sancion.pendienteAsignacion &&
          sancion.partidosCumplidos.isEmpty,
      'Se descontó una sanción no asignada.',
    );
  });

  prueba('23. No descontar partidos de otros equipos', () {
    final datos = cedula(id: 'partido_2');

    datos['equipoLocal'] = {
      ...equipoAzul(),
      'id': 'otro_equipo',
    };

    final partido = PartidoTabla.desdeCedula(datos);

    final sancion = sancionPendiente()
        .asignar(3)
        .registrarPartidoPosterior(
      partido: partido,
      temporada: 1,
      contarDefault: true,
    );

    comprobar(
      sancion.partidosPendientes == 3,
      'Se descontó un partido de otro equipo.',
    );
  });

  stdout.writeln('');
  stdout.writeln('========================================');
  stdout.writeln('PRUEBAS APROBADAS: $aprobadas');
  stdout.writeln('PRUEBAS FALLIDAS: $fallidas');
  stdout.writeln('TOTAL: ${aprobadas + fallidas}');
  stdout.writeln('========================================');

  if (fallidas > 0) {
    exitCode = 1;
  }
}