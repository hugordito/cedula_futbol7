import 'dart:io';
import 'lib/control_disciplinario.dart';

Map<String, dynamic> tarjeta(String tipo, {int numero = 10, String lado = 'local', int minuto = 5}) => {
  'tipo': tipo, 'lado': lado, 'numero': numero, 'jugador': 'J$numero',
  'periodo': 'Primer medio', 'minuto': minuto, 'causa': 'Prueba',
};

List<Map<String, dynamic>> reconciliar(List<Map<String, dynamic>> lista) =>
    ControlDisciplinario.reconciliarTarjetas(lista);

void comprobar(bool condicion) {
  if (!condicion) throw StateError('Resultado inesperado');
}

void rechazar(void Function() accion) {
  try { accion(); } on FormatException { return; }
  throw StateError('Debía rechazarse');
}

void main() {
  var aprobadas = 0;
  var fallidas = 0;
  void prueba(String nombre, void Function() accion) {
    try { accion(); aprobadas++; stdout.writeln('[OK] $nombre'); }
    catch (e) { fallidas++; stderr.writeln('[ERROR] $nombre: $e'); }
  }
  prueba('Primera amarilla', () {
    comprobar(reconciliar([tarjeta('amarilla')]).length == 1);
  });
  prueba('Segunda amarilla crea una roja derivada', () {
    final lista = reconciliar([tarjeta('amarilla'), tarjeta('amarilla', minuto: 9)]);
    comprobar(lista.length == 3 && ControlDisciplinario.rojaDerivada(lista.last) && lista.last['minuto'] == 9);
  });
  prueba('Roja sin motivo impide guardar', () {
    final lista = reconciliar([tarjeta('amarilla'), tarjeta('amarilla')]);
    rechazar(() => ControlDisciplinario.validarTarjetas(lista));
    lista.last['causa'] = 'Doble amonestación';
    ControlDisciplinario.validarTarjetas(lista);
  });
  prueba('Tercera amarilla rechazada', () {
    rechazar(() => reconciliar(List.generate(3, (_) => tarjeta('amarilla'))));
  });
  prueba('Segunda roja rechazada', () {
    rechazar(() => reconciliar([tarjeta('roja'), tarjeta('roja')]));
  });
  prueba('Reasignar amarilla retira la roja derivada', () {
    final lista = reconciliar([tarjeta('amarilla'), tarjeta('amarilla')]);
    lista[1] = tarjeta('amarilla', numero: 11);
    final corregida = reconciliar(lista);
    comprobar(corregida.length == 2 && !corregida.any(ControlDisciplinario.rojaDerivada));
  });
  prueba('Borrar una amarilla retira la roja derivada', () {
    final lista = reconciliar([tarjeta('amarilla'), tarjeta('amarilla')])..removeAt(0);
    comprobar(reconciliar(lista).length == 1);
  });
  prueba('Roja directa independiente se conserva', () {
    final lista = reconciliar([tarjeta('amarilla'), tarjeta('amarilla'), tarjeta('roja')]);
    lista.removeAt(0);
    comprobar(reconciliar(lista).any((e) => e['tipo'] == 'roja' && !ControlDisciplinario.rojaDerivada(e)));
  });
  prueba('Mismo número en equipos diferentes', () {
    comprobar(reconciliar([tarjeta('amarilla'), tarjeta('amarilla', lado: 'visitante')]).length == 2);
  });
  prueba('Editar motivo de roja no duplica registros', () {
    final lista = reconciliar([tarjeta('amarilla'), tarjeta('amarilla')]);
    lista.last['causa'] = 'Motivo corregido';
    final corregida = reconciliar(lista);
    comprobar(corregida.length == 3 && corregida.last['causa'] == 'Motivo corregido');
  });
  stdout.writeln('APROBADAS: $aprobadas / ${aprobadas + fallidas}');
  if (fallidas > 0) exitCode = 1;
}
