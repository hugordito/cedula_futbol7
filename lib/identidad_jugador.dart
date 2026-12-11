import 'dart:math';

/// Identidad de una inscripción de jugador en una plantilla.
/// No depende de su nombre, dorsal ni posición en la tabla.
class IdentidadJugador {
  static final Random _azar = Random.secure();

  static String nueva() {
    final bytes = List<int>.generate(16, (_) => _azar.nextInt(256));
    return 'jug_${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
  }

  static String leer(dynamic valor) => valor?.toString().trim() ?? '';

  /// Completa solo los IDs que faltan. Nunca cambia uno existente.
  /// Si los datos ya tienen IDs duplicados, no los repara silenciosamente.
  /// Devuelve true si se modificó alguna plantilla.
  static bool completarPlantillas(List<Map<String, dynamic>> equipos) {
    final usados = <String>{};
    for (final equipo in equipos) {
      final plantilla = equipo['jugadores'];
      if (plantilla == null) continue;
      if (plantilla is! List) {
        throw const FormatException('Plantilla de jugadores inválida.');
      }
      for (final jugador in plantilla) {
        if (jugador is! Map) {
          throw const FormatException('Registro de jugador inválido.');
        }
        final id = leer(jugador['id']);
        if (id.isNotEmpty && !usados.add(id)) {
          throw const FormatException(
            'Hay identificadores de jugadores duplicados.',
          );
        }
      }
    }
    var cambio = false;
    for (final equipo in equipos) {
      final plantilla = equipo['jugadores'];
      if (plantilla == null) continue;
      final jugadores = <Map<String, dynamic>>[];
      var cambioEquipo = false;
      for (final dato in plantilla as List) {
        final jugador = Map<String, dynamic>.from(dato as Map);
        if (leer(jugador['id']).isEmpty) {
          String id;
          do {
            id = nueva();
          } while (!usados.add(id));
          jugador['id'] = id;
          cambioEquipo = true;
        }
        jugadores.add(jugador);
      }
      if (cambioEquipo) {
        equipo['jugadores'] = jugadores;
        cambio = true;
      }
    }
    return cambio;
  }
}
