import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'catalogo_firebase.dart';
import 'motor_expulsiones.dart';
import 'motor_tablas.dart';
import 'permisos_arena.dart';

class EstadoDisciplinaLeido {
  final int temporada;
  final List<SancionArena> sanciones;
  const EstadoDisciplinaLeido(this.temporada, this.sanciones);
}

// Estado compartido exclusivamente para torneos ficticios.
class EstadoDisciplinaFirebase {
  static const coleccion = AmbienteResultadosFirebase.estado;
  static const temporada = 1;
  static const limiteBytes = 300000;
  static const limiteSanciones = 1000;

  static DocumentReference<Map<String, dynamic>> referencia(String clave) =>
      FirebaseFirestore.instance.collection(coleccion).doc(clave);

  static String clave(String torneo, String categoria) {
    if (!AmbienteResultadosFirebase.admiteTorneo(torneo) ||
        categoria.trim().isEmpty) {
      throw const FormatException(
        'Selecciona una clasificación habilitada en este entorno.',
      );
    }
    return CatalogoFirebase.claveCategoria(torneo, categoria);
  }

  static List<SancionArena> decodificar(
    Map<String, dynamic>? datos,
    String claveCategoria,
  ) {
    if (datos == null) {
      throw const FormatException(
        AmbienteResultadosFirebase.produccion
            ? 'Falta el estado disciplinario de la categoría. Contacta al administrador.'
            : 'El administrador debe inicializar la disciplina de esta categoría.',
      );
    }
    if (datos['claveCategoria'] != claveCategoria ||
        datos['temporada'] is! int ||
        (datos['temporada'] as int) < 1 ||
        datos['version'] is! int ||
        (datos['version'] as int) < 1 ||
        datos['datos'] is! String) {
      throw const FormatException('Estado disciplinario inconsistente.');
    }
    final lista = jsonDecode(datos['datos'] as String);
    if (lista is! List || lista.length > limiteSanciones) {
      throw const FormatException('Lista disciplinaria inválida.');
    }
    final ids = <String>{};
    final sanciones = <SancionArena>[];
    for (final item in lista) {
      final s = SancionArena.fromJson(Map<String, dynamic>.from(item as Map));
      if (s.expulsion.temporada != datos['temporada'] ||
          clave(s.expulsion.torneo, s.expulsion.categoria) != claveCategoria ||
          !ids.add(s.id)) {
        throw const FormatException('Sanción inconsistente.');
      }
      sanciones.add(s);
    }
    return sanciones;
  }

  static Map<String, dynamic> documento({
    required String claveCategoria,
    required int version,
    int numeroTemporada = 1,
    required List<SancionArena> sanciones,
    required String accion,
    required String referenciaId,
    required String uid,
  }) {
    final json = jsonEncode(sanciones.map((s) => s.toJson()).toList());
    if (sanciones.length > limiteSanciones ||
        utf8.encode(json).length > limiteBytes) {
      throw const FormatException('Se excedió el límite disciplinario.');
    }
    final datos = <String, dynamic>{
      'claveCategoria': claveCategoria,
      'temporada': numeroTemporada,
      'version': version,
      'datos': json,
      'accion': accion,
      'referencia': referenciaId,
      'usuario': uid,
      'actualizadoEn': FieldValue.serverTimestamp(),
    };
    decodificar(datos, claveCategoria);
    return datos;
  }

  static Future<EstadoDisciplinaLeido> cargarEstado({
    required String torneo,
    required String categoria,
  }) async {
    await PermisosArena.verificar();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final k = clave(torneo, categoria);
    final snap = await referencia(k)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final lista = decodificar(snap.data(), k);
    if (uid == null || FirebaseAuth.instance.currentUser?.uid != uid) {
      throw const FormatException('La sesión cambió.');
    }
    return EstadoDisciplinaLeido(snap.data()!['temporada'] as int, lista);
  }

  static Future<List<SancionArena>> cargarSuspendidos({
    required String torneo,
    required String categoria,
  }) async {
    final estado = await cargarEstado(torneo: torneo, categoria: categoria);
    return estado.sanciones.where((s) => s.bloqueado).toList();
  }

  // Repetir la comprobación con el estado leído dentro de la transacción.
  static void validarSuspendidos(
    Map<String, dynamic> cedula,
    PartidoTabla partido,
    List<SancionArena> sanciones,
  ) {
    for (final lado in ['local', 'visitante']) {
      final equipoId = lado == 'local' ? partido.localId : partido.visitanteId;
      final equipo =
          cedula[lado == 'local' ? 'equipoLocal' : 'equipoVisitante'] as Map;
      final bloqueados = sanciones
          .where((s) => s.bloqueado && s.expulsion.equipoId == equipoId)
          .map((s) => s.expulsion.jugadorId)
          .toSet();
      final numeros = <int, String>{};
      for (final j in (equipo['jugadores'] as List).whereType<Map>()) {
        if (!bloqueados.contains('${j['id']}')) continue;
        final n = int.tryParse('${j['numero']}');
        if (n != null) numeros[n] = '${j['nombre']}';
      }
      for (final campo in ['eventos', 'shootouts', 'faltasBloques']) {
        final registros = cedula[campo];
        if (registros is! List) {
          throw const FormatException('Registro de acontecimientos inválido.');
        }
        for (final item in registros) {
          if (item is! Map) {
            throw const FormatException('Acontecimiento inválido.');
          }
          if (item['lado'] != lado) continue;
          final n = int.tryParse('${item['numero']}');
          if (numeros.containsKey(n)) {
            throw FormatException(
              'Jugador suspendido: ${numeros[n]}. Actualiza las suspensiones y corrige el registro.',
            );
          }
        }
      }
    }
  }

  static List<SancionArena> registrarPartido({
    required List<SancionArena> anteriores,
    required Map<String, dynamic> cedula,
    required PartidoTabla partido,
    required int numeroTemporada,
  }) {
    validarSuspendidos(cedula, partido, anteriores);
    final nuevas = MotorExpulsiones.detectar(
      cedula: cedula,
      temporada: numeroTemporada,
    );
    final resultado = anteriores
        .map(
          (s) => s.registrarPartidoPosterior(
            partido: partido,
            temporada: numeroTemporada,
            contarDefault: true,
          ),
        )
        .toList();
    final ids = resultado.map((s) => s.id).toSet();
    for (final e in nuevas) {
      if (!ids.add(e.id)) {
        throw const FormatException('La expulsión ya fue registrada.');
      }
      resultado.add(SancionArena.pendiente(e));
    }
    return resultado;
  }
}
