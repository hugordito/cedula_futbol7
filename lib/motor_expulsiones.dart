import 'dart:convert';

import 'motor_tablas.dart';

// ================================================
// MOTOR DE EXPULSIONES Y SUSPENSIONES
// ARENA MOUSTACHE
// ================================================

String _textoObligatorio(dynamic valor, String campo) {
  final texto = MotorTablas.texto(valor);

  if (texto.isEmpty) {
    throw FormatException('Falta el campo: $campo.');
  }

  return texto;
}

List<String> _listaTextos(dynamic valor) {
  if (valor is! List || valor.any((elemento) => elemento is! String)) {
    throw const FormatException('Lista disciplinaria inválida.');
  }

  return List<String>.unmodifiable(valor.cast<String>());
}

enum TipoExpulsion { rojaDirecta, dobleAmarilla }

// ================================================
// REGISTRO INDIVIDUAL DE UNA EXPULSIÓN
// ================================================

class ExpulsionPartido {
  final String partidoId;
  final String jugadorId;
  final String nombre;
  final String equipoId;
  final String equipo;

  final String torneo;
  final String categoria;
  final String jornada;
  final String fecha;

  final int temporada;
  final int numero;

  final int amarillas;
  final int rojas;

  final List<String> causas;

  const ExpulsionPartido._({
    required this.partidoId,
    required this.jugadorId,
    required this.nombre,
    required this.equipoId,
    required this.equipo,
    required this.torneo,
    required this.categoria,
    required this.jornada,
    required this.fecha,
    required this.temporada,
    required this.numero,
    required this.amarillas,
    required this.rojas,
    required this.causas,
  });

  // Identificador único de la expulsión.
  // Un jugador solo genera una expulsión por partido.

  String get id => jsonEncode([partidoId, equipoId, jugadorId]);

  TipoExpulsion get tipo =>
      amarillas >= 2 ? TipoExpulsion.dobleAmarilla : TipoExpulsion.rojaDirecta;

  String get motivo =>
      tipo == TipoExpulsion.dobleAmarilla ? 'DOBLE AMARILLA' : 'ROJA DIRECTA';

  Map<String, dynamic> toJson() => {
    'partidoId': partidoId,
    'jugadorId': jugadorId,
    'nombre': nombre,
    'equipoId': equipoId,
    'equipo': equipo,
    'torneo': torneo,
    'categoria': categoria,
    'jornada': jornada,
    'fecha': fecha,
    'temporada': temporada,
    'numero': numero,
    'amarillas': amarillas,
    'rojas': rojas,
    'causas': causas,
  };

  factory ExpulsionPartido.fromJson(Map<String, dynamic> json) {
    final amarillas = MotorTablas.leerMarcador(
      json['amarillas'],
      'Tarjetas amarillas',
    );

    final rojas = MotorTablas.leerMarcador(json['rojas'], 'Tarjetas rojas');

    if (amarillas < 2 && rojas == 0) {
      throw const FormatException('El registro no representa una expulsión.');
    }

    final numero = MotorTablas.leerMarcador(
      json['numero'],
      'Número de jugador',
    );

    final temporada = MotorTablas.leerMarcador(json['temporada'], 'Temporada');

    if (numero < 1 || numero > 99 || temporada < 1) {
      throw const FormatException('Datos disciplinarios inválidos.');
    }

    return ExpulsionPartido._(
      partidoId: _textoObligatorio(json['partidoId'], 'Partido'),
      jugadorId: _textoObligatorio(json['jugadorId'], 'Jugador'),
      nombre: _textoObligatorio(json['nombre'], 'Nombre'),
      equipoId: _textoObligatorio(json['equipoId'], 'Equipo ID'),
      equipo: _textoObligatorio(json['equipo'], 'Equipo'),
      torneo: _textoObligatorio(json['torneo'], 'Torneo'),
      categoria: _textoObligatorio(json['categoria'], 'Categoría'),
      jornada: MotorTablas.texto(json['jornada']),
      fecha: _textoObligatorio(json['fecha'], 'Fecha'),
      temporada: temporada,
      numero: numero,
      amarillas: amarillas,
      rojas: rojas,
      causas: _listaTextos(json['causas'] ?? []),
    );
  }
}

// ================================================
// ACUMULADOR DE TARJETAS POR JUGADOR
// ================================================

class _TarjetasJugador {
  final String jugadorId;
  final String nombre;
  final String equipoId;
  final String equipo;
  final int numero;

  int amarillas = 0;
  int rojas = 0;

  final Set<String> causas = {};

  _TarjetasJugador({
    required this.jugadorId,
    required this.nombre,
    required this.equipoId,
    required this.equipo,
    required this.numero,
  });

  bool get expulsado => rojas > 0 || amarillas >= 2;
}

// ================================================
// SUSPENSIÓN INDIVIDUAL
// ================================================

class SancionArena {
  final ExpulsionPartido expulsion;

  // null significa que el administrador
  // todavía no ha asignado la duración.

  final int? partidosAsignados;

  // IDs de partidos utilizados para cumplir la sanción.
  // Permite impedir descuentos duplicados.

  final List<String> partidosCumplidos;

  const SancionArena._({
    required this.expulsion,
    required this.partidosAsignados,
    required this.partidosCumplidos,
  });

  factory SancionArena.pendiente(ExpulsionPartido expulsion) {
    return SancionArena._(
      expulsion: expulsion,
      partidosAsignados: null,
      partidosCumplidos: const [],
    );
  }

  String get id => expulsion.id;

  bool get pendienteAsignacion => partidosAsignados == null;

  int? get partidosPendientes {
    final asignados = partidosAsignados;

    if (asignados == null) return null;

    return asignados - partidosCumplidos.length;
  }

  bool get cumplida => partidosPendientes == 0;

  // Protección preventiva:
  // una expulsión sin resolución también
  // permanece bloqueada.

  bool get bloqueado => pendienteAsignacion || !cumplida;

  String get estado {
    if (pendienteAsignacion) {
      return 'PENDIENTE DE SANCIÓN';
    }

    if (cumplida) {
      return 'CUMPLIDA';
    }

    return 'SUSPENDIDO';
  }

  // ==============================================
  // ASIGNAR DURACIÓN DE LA SUSPENSIÓN
  // ==============================================

  SancionArena asignar(int cantidad) {
    if (!pendienteAsignacion) {
      throw const FormatException('La suspensión ya fue asignada.');
    }

    if (cantidad < 1) {
      throw const FormatException(
        'La suspensión debe ser de al menos un partido.',
      );
    }

    return SancionArena._(
      expulsion: expulsion,
      partidosAsignados: cantidad,
      partidosCumplidos: const [],
    );
  }

  // ==============================================
  // DESCONTAR UN PARTIDO DE SUSPENSIÓN
  // ==============================================

  // Este método debe invocarse exclusivamente
  // al registrar un partido definitivo posterior.
  // El almacenamiento verificará ese orden.
  //
  // contarDefault será definido por la regla
  // oficial de Arena Moustache.

  SancionArena registrarPartidoPosterior({
    required PartidoTabla partido,
    required int temporada,
    required bool contarDefault,
  }) {
    if (pendienteAsignacion || cumplida) {
      return this;
    }

    if (temporada != expulsion.temporada) {
      return this;
    }

    if (partido.id == expulsion.partidoId ||
        partidosCumplidos.contains(partido.id)) {
      return this;
    }

    if (!MotorTablas.mismaClasificacion(
      torneoA: partido.torneo,
      categoriaA: partido.categoria,
      torneoB: expulsion.torneo,
      categoriaB: expulsion.categoria,
    )) {
      return this;
    }

    final participaLocal =
        partido.contabilizarLocal && partido.localId == expulsion.equipoId;

    final participaVisitante =
        partido.contabilizarVisitante &&
        partido.visitanteId == expulsion.equipoId;

    if (!participaLocal && !participaVisitante) {
      return this;
    }

    if (partido.porDefault && !contarDefault) {
      return this;
    }

    return SancionArena._(
      expulsion: expulsion,
      partidosAsignados: partidosAsignados,
      partidosCumplidos: List<String>.unmodifiable([
        ...partidosCumplidos,
        partido.id,
      ]),
    );
  }

  // ==============================================
  // PERSISTENCIA DE LA SUSPENSIÓN
  // ==============================================

  Map<String, dynamic> toJson() => {
    'expulsion': expulsion.toJson(),
    'partidosAsignados': partidosAsignados,
    'partidosCumplidos': partidosCumplidos,
  };

  factory SancionArena.fromJson(Map<String, dynamic> json) {
    final datoExpulsion = json['expulsion'];

    if (datoExpulsion is! Map) {
      throw const FormatException('Expulsión almacenada inválida.');
    }

    final expulsion = ExpulsionPartido.fromJson(
      Map<String, dynamic>.from(datoExpulsion),
    );

    final asignados = json['partidosAsignados'] == null
        ? null
        : MotorTablas.leerMarcador(
            json['partidosAsignados'],
            'Partidos asignados',
          );

    final cumplidos = _listaTextos(json['partidosCumplidos'] ?? []);

    if (cumplidos.any((id) => id.trim().isEmpty) ||
        cumplidos.toSet().length != cumplidos.length ||
        cumplidos.contains(expulsion.partidoId)) {
      throw const FormatException('Historial de cumplimiento inválido.');
    }

    if (asignados == null && cumplidos.isNotEmpty) {
      throw const FormatException('No existe una suspensión asignada.');
    }

    if (asignados != null && (asignados < 1 || cumplidos.length > asignados)) {
      throw const FormatException(
        'Cantidad de partidos de suspensión inválida.',
      );
    }

    return SancionArena._(
      expulsion: expulsion,
      partidosAsignados: asignados,
      partidosCumplidos: cumplidos,
    );
  }
}

// ================================================
// MOTOR PRINCIPAL DE EXPULSIONES
// ================================================

class MotorExpulsiones {
  static List<ExpulsionPartido> detectar({
    required Map<String, dynamic> cedula,
    required int temporada,
  }) {
    if (temporada < 1) {
      throw const FormatException('Temporada inválida.');
    }

    // Reutilizar las validaciones del motor oficial.

    final partido = PartidoTabla.desdeCedula(cedula);

    final eventos = cedula['eventos'];

    if (eventos is! List) {
      throw const FormatException(
        'La cédula no contiene eventos verificables.',
      );
    }

    final acumulados = <String, _TarjetasJugador>{};

    for (final evento in eventos) {
      if (evento is! Map) {
        throw const FormatException('Evento disciplinario inválido.');
      }

      final tipo = evento['tipo'];

      // No contabilizar goles, faltas
      // ni otros acontecimientos.

      if (tipo != 'amarilla' && tipo != 'roja') {
        continue;
      }

      final lado = evento['lado'];

      if (lado != 'local' && lado != 'visitante') {
        throw const FormatException('Tarjeta sin equipo válido.');
      }

      final esLocal = lado == 'local';

      final equipoId = esLocal ? partido.localId : partido.visitanteId;

      if (MotorTablas.texto(evento['equipoId']) != equipoId) {
        throw const FormatException('La tarjeta no corresponde al equipo.');
      }

      final equipo = cedula[esLocal ? 'equipoLocal' : 'equipoVisitante'] as Map;

      final plantilla = equipo['jugadores'];

      final numero = int.tryParse(MotorTablas.texto(evento['numero']));

      if (numero == null || numero < 1 || numero > 99 || plantilla is! List) {
        throw const FormatException('Tarjeta sin jugador identificable.');
      }

      // Buscar dentro de la plantilla original
      // que quedó registrada en la cédula.

      final coincidencias = plantilla
          .whereType<Map>()
          .where(
            (jugador) =>
                int.tryParse(MotorTablas.texto(jugador['numero'])) == numero,
          )
          .toList();

      if (coincidencias.length != 1) {
        throw const FormatException(
          'No se pudo identificar al jugador sancionado.',
        );
      }

      final jugador = coincidencias.single;

      final jugadorId = _textoObligatorio(
        jugador['id'],
        'Identidad del jugador',
      );

      final nombre = _textoObligatorio(jugador['nombre'], 'Nombre del jugador');

      final nombreEquipo = _textoObligatorio(
        equipo['nombre'],
        'Nombre del equipo',
      );

      if (MotorTablas.normalizar(MotorTablas.texto(evento['jugador'])) !=
          MotorTablas.normalizar(nombre)) {
        throw const FormatException('La identidad del jugador no coincide.');
      }

      final anterior = acumulados[jugadorId];

      if (anterior != null && anterior.equipoId != equipoId) {
        throw const FormatException('Jugador registrado en ambos equipos.');
      }

      final acumulado = acumulados.putIfAbsent(
        jugadorId,
        () => _TarjetasJugador(
          jugadorId: jugadorId,
          nombre: nombre,
          equipoId: equipoId,
          equipo: nombreEquipo,
          numero: numero,
        ),
      );

      if (tipo == 'amarilla') {
        acumulado.amarillas++;
      } else {
        acumulado.rojas++;
      }

      final causa = MotorTablas.texto(evento['causa']);

      if (causa.isNotEmpty) {
        acumulado.causas.add(causa);
      }
    }

    final expulsiones = <ExpulsionPartido>[];

    for (final jugador in acumulados.values) {
      if (!jugador.expulsado) continue;

      expulsiones.add(
        ExpulsionPartido.fromJson({
          'partidoId': partido.id,
          'jugadorId': jugador.jugadorId,
          'nombre': jugador.nombre,
          'equipoId': jugador.equipoId,
          'equipo': jugador.equipo,
          'torneo': partido.torneo,
          'categoria': partido.categoria,
          'jornada': partido.jornada,
          'fecha': partido.fecha,
          'temporada': temporada,
          'numero': jugador.numero,
          'amarillas': jugador.amarillas,
          'rojas': jugador.rojas,
          'causas': jugador.causas.toList(),
        }),
      );
    }

    return List<ExpulsionPartido>.unmodifiable(expulsiones);
  }
}
