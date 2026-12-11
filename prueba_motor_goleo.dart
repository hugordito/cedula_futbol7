import 'lib/motor_tablas.dart';

import 'dart:io';

void comprobar(bool condicion, String prueba) {
  if (!condicion) throw StateError('FALLO: $prueba');
  stdout.writeln('OK: $prueba');
}

void main() {
  final equipos = <Map<String, dynamic>>[
    {
      'id': 'L',
      'nombre': 'Leones',
      'torneo': 'Interno',
      'categoria': '2016',
      'jugadores': List.generate(
        6,
        (i) => {
          'id': 'j$i',
          'numero': i + 1,
          'nombre': 'Jugador ${String.fromCharCode(65 + i)}',
        },
      ),
    },
    {
      'id': 'V',
      'nombre': 'Tigres',
      'torneo': 'Interno',
      'categoria': '2016',
      'jugadores': [
        {'id': 'v1', 'numero': 1, 'nombre': 'Visitante'},
      ],
    },
  ];
  final eventos = <Map<String, dynamic>>[
    for (var i = 0; i < 6; i++)
      {
        'tipo': 'gol',
        'lado': 'local',
        'equipoId': 'L',
        'numero': i + 1,
        'jugador': 'Jugador ${String.fromCharCode(65 + i)}',
      },
    {
      'tipo': 'gol',
      'lado': 'local',
      'equipoId': 'L',
      'numero': 1,
      'jugador': 'Jugador A',
    },
    {
      'tipo': 'amarilla',
      'lado': 'local',
      'equipoId': 'L',
      'numero': 2,
      'jugador': 'Jugador B',
    },
  ];
  final cedula = <String, dynamic>{
    'id': 'p1',
    'estado': 'definitiva',
    'torneo': 'Interno',
    'categoria': '2016',
    'fecha': '04/12/2026',
    'jornada': '1',
    'equipoLocal': equipos[0],
    'equipoVisitante': equipos[1],
    'eventos': eventos,
    'golesLocal': 7,
    'golesVisitante': 0,
    'shootoutsGolLocal': 0,
    'shootoutsGolVisitante': 0,
    'shootouts': [
      {'lado': 'local', 'numero': 2, 'resultado': 'gol'},
    ],
  };
  final p = PartidoTabla.desdeCedula(cedula).conGoleoIndividual(cedula);
  ResultadoGoleo calcular(
    List<PartidoTabla> partidos, {
    String categoria = '2016',
  }) => MotorGoleo.calcular(
    torneo: 'Interno',
    categoria: categoria,
    partidos: partidos,
    equipos: equipos,
  );
  final inicial = calcular([p]);
  comprobar(
    inicial.filas.length == 5 && p.goleoIndividual!.length == 6,
    'Top 5 sin perder los demás anotadores',
  );
  comprobar(
    inicial.filas.first.goles == 2 && inicial.filas[1].goles == 1,
    'Goles regulares únicamente',
  );
  comprobar(inicial.filas.last.nombre == 'Jugador E', 'Desempate alfabético');
  comprobar(
    calcular([p, p]).filas.first.goles == 2,
    'No duplicar partido por ID',
  );
  final p2 = PartidoTabla.fromJson({...p.toJson(), 'id': 'p2'});
  comprobar(
    calcular([p, p2]).filas.first.goles == 4,
    'Acumulación de partidos distintos',
  );
  comprobar(
    calcular([PartidoTabla.fromJson(p.toJson())]).filas.first.goles == 2,
    'Detalle conservado en el resultado serializado, sin cédula',
  );
  final j = (equipos[0]['jugadores'] as List).first as Map;
  j['nombre'] = 'Nombre editado';
  j['numero'] = 19;
  comprobar(
    calcular([p]).filas.first.nombre == 'Nombre editado' &&
        calcular([p]).filas.first.goles == 2,
    'Conservar identidad al cambiar nombre y dorsal',
  );
  comprobar(
    calcular([p.retirarEquipo('L')]).filas.isEmpty,
    'Excluir equipo retirado',
  );
  comprobar(calcular([p], categoria: '2015').filas.isEmpty, 'Aislar categoría');
  comprobar(calcular([]).filas.isEmpty, 'Temporada sin partidos');
  comprobar(
    calcular([PartidoTabla.desdeCedula(cedula)]).partidosSinDetalle == 1,
    'Detectar partido anterior sin detalle',
  );
  var rechazo = false;
  try {
    PartidoTabla.desdeCedula(cedula).conGoleoIndividual(cedula);
  } on FormatException {
    rechazo = true;
  }
  comprobar(
    rechazo,
    'Rechazar detalle que no coincide con la plantilla de la cédula',
  );
  stdout.writeln('Todas las pruebas del motor de goleo pasaron.');
}
