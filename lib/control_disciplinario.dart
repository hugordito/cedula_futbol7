// Reglas compartidas por la cédula y el almacenamiento.
class ControlDisciplinario {
  static bool rojaDerivada(Map<String, dynamic> e) =>
      e['tipo'] == 'roja' && e['dobleAmarilla'] == true;

  static String clave(Map<String, dynamic> e) =>
      '${e['lado']}:${int.tryParse('${e['numero']}')}';

  static bool esTarjeta(Map<String, dynamic> e) =>
      e['tipo'] == 'amarilla' || e['tipo'] == 'roja';

  static Map<String, List<Map<String, dynamic>>> _grupos(
    List<Map<String, dynamic>> eventos,
  ) {
    final grupos = <String, List<Map<String, dynamic>>>{};
    for (final e in eventos.where(esTarjeta)) {
      grupos.putIfAbsent(clave(e), () => []).add(e);
    }
    return grupos;
  }

  static void _validarLimites(List<Map<String, dynamic>> grupo) {
    final amarillas = grupo.where((e) => e['tipo'] == 'amarilla').length;
    final rojas = grupo.where((e) => e['tipo'] == 'roja').length;
    final nombre = grupo.first['jugador'];
    if (amarillas > 2) {
      throw FormatException('$nombre ya tiene dos tarjetas amarillas.');
    }
    if (rojas > 1) {
      throw FormatException('$nombre ya tiene una tarjeta roja.');
    }
  }

  static List<Map<String, dynamic>> reconciliarTarjetas(
    List<Map<String, dynamic>> eventos,
  ) {
    final resultado = eventos.map((e) => Map<String, dynamic>.from(e)).toList();
    final grupos = _grupos(resultado);
    for (final grupo in grupos.values) {
      final amarillas = grupo.where((e) => e['tipo'] == 'amarilla').toList();
      final derivadas = grupo.where(rojaDerivada).toList();
      if (amarillas.length < 2) {
        resultado.removeWhere((e) => derivadas.contains(e));
        grupo.removeWhere(rojaDerivada);
      }
      if (grupo.isEmpty) continue;
      _validarLimites(grupo);
      if (amarillas.length != 2) continue;
      // Elegir la segunda amonestación en orden de periodo y minuto.
      amarillas.sort((a, b) {
        final periodo = (a['periodo'] == 'Segundo medio' ? 2 : 1).compareTo(
          b['periodo'] == 'Segundo medio' ? 2 : 1,
        );
        if (periodo != 0) return periodo;
        return (int.tryParse('${a['minuto']}') ?? 0).compareTo(
          int.tryParse('${b['minuto']}') ?? 0,
        );
      });
      final segunda = amarillas.last;
      if (derivadas.isNotEmpty) {
        final roja = derivadas.single;
        roja['periodo'] = segunda['periodo'];
        roja['minuto'] = segunda['minuto'];
      } else if (!grupo.any((e) => e['tipo'] == 'roja')) {
        resultado.add({
          ...segunda,
          'tipo': 'roja',
          'dobleAmarilla': true,
          'causa': '',
        });
      }
    }
    return resultado;
  }

  static void validarTarjetas(List<Map<String, dynamic>> eventos) {
    for (final grupo in _grupos(eventos).values) {
      _validarLimites(grupo);
      final amarillas = grupo.where((e) => e['tipo'] == 'amarilla').length;
      final rojas = grupo.where((e) => e['tipo'] == 'roja').toList();
      if (amarillas == 2 && rojas.isEmpty) {
        throw const FormatException(
          'Falta registrar la roja por doble amarilla.',
        );
      }
      if (rojas.any(rojaDerivada) && amarillas != 2) {
        throw const FormatException('Roja derivada sin dos amonestaciones.');
      }
      for (final e in grupo) {
        if ((e['causa'] ?? '').toString().trim().isEmpty) {
          throw FormatException(
            'Completa el motivo de la tarjeta de ${e['jugador']}.',
          );
        }
      }
    }
  }
}
