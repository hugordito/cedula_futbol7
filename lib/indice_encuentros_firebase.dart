import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'catalogo_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'motor_tablas.dart';
import 'permisos_arena.dart';

// Índice de encuentros de prueba. No contiene firmas ni acontecimientos.
class IndiceEncuentrosFirebase {
  static const coleccion = AmbienteResultadosFirebase.indices;
  static const limite = AmbienteResultadosFirebase.produccion ? 500 : 200;
  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> referencia(
    String clave,
    int temporada,
  ) => _db.collection(coleccion).doc('$clave--$temporada');

  static String datoClave(String valor, {bool permitirVacio = false}) {
    final texto = CatalogoFirebase.normalizar(valor);
    if ((!permitirVacio && texto.isEmpty) ||
        utf8.encode(texto).length > 80 ||
        texto.contains('|')) {
      throw const FormatException(
        'Fecha o jornada inválida para el índice (máximo 80 bytes, sin |).',
      );
    }
    return texto;
  }

  static String clavePartido(PartidoTabla partido) {
    final fecha = datoClave(partido.fecha);
    final jornada = datoClave(partido.jornada, permitirVacio: true);
    final equipos = [partido.localId, partido.visitanteId]..sort();
    if (equipos[0] == equipos[1] ||
        equipos.any(
          (id) => id.length > 150 || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id),
        )) {
      throw const FormatException('Identidad de los equipos inválida.');
    }
    return '$fecha|$jornada|${equipos[0]}|${equipos[1]}';
  }

  static Map<String, String> leer(
    Map<String, dynamic>? datos,
    String clave,
    int temporada,
  ) {
    if (datos == null) {
      throw const FormatException(
        AmbienteResultadosFirebase.produccion
            ? 'Falta el índice de encuentros de esta temporada. Contacta al administrador.'
            : 'El administrador debe inicializar el índice de encuentros de esta temporada.',
      );
    }
    if (datos['claveCategoria'] != clave ||
        datos['temporada'] != temporada ||
        datos['versionEstado'] is! int ||
        (datos['versionEstado'] as int) < 1 ||
        datos['encuentros'] is! Map) {
      throw const FormatException('Índice de encuentros inconsistente.');
    }
    final mapa = Map<String, String>.from(datos['encuentros'] as Map);
    if (mapa.length > limite ||
        mapa.values.toSet().length != mapa.length ||
        mapa.values.any((id) => !RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(id))) {
      throw const FormatException('Índice de encuentros inválido.');
    }
    return mapa;
  }

  static Map<String, dynamic> documento({
    required String clave,
    required int temporada,
    required int versionEstado,
    required Map<String, String> encuentros,
    required String accion,
    required String referenciaId,
    required String uid,
  }) {
    final datos = <String, dynamic>{
      'claveCategoria': clave,
      'temporada': temporada,
      'versionEstado': versionEstado,
      'encuentros': encuentros,
      'accion': accion,
      'referencia': referenciaId,
      'usuario': uid,
      'actualizadoEn': FieldValue.serverTimestamp(),
    };
    leer(datos, clave, temporada);
    return datos;
  }

  // Recuperación de la temporada activa. Si hay coincidencias, no escribe nada.
  static Future<int> inicializar({
    required String torneo,
    required String categoria,
  }) async {
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
    final refEstado = EstadoDisciplinaFirebase.referencia(clave);
    final estado = (await refEstado.get(
      const GetOptions(source: Source.server),
    )).data();
    EstadoDisciplinaFirebase.decodificar(estado, clave);
    final temporada = estado!['temporada'] as int;
    final version = estado['version'] as int;
    Query<Map<String, dynamic>> query = _db
        .collection(AmbienteResultadosFirebase.cedulas)
        .where('claveCategoria', isEqualTo: clave);
    if (AmbienteResultadosFirebase.produccion || temporada > 1) {
      query = query.where('temporada', isEqualTo: temporada);
    }
    final consulta = await query
        .limit(limite + 1)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 30));
    if (consulta.docs.length > limite) {
      throw const FormatException(
        'Se excedió el límite de partidos por temporada.',
      );
    }
    final encuentros = <String, String>{};
    final conflictos = <String>[];
    for (final doc in consulta.docs) {
      final d = doc.data();
      if ((d['temporada'] ?? 1) != temporada) continue;
      final cedula = Map<String, dynamic>.from(
        jsonDecode(d['datos'] as String) as Map,
      );
      final p = PartidoTabla.desdeCedula(cedula).conGoleoIndividual(cedula);
      if (p.id != doc.id ||
          d['id'] != doc.id ||
          (cedula['temporada'] ?? 1) != temporada ||
          p.localId != d['localId'] ||
          p.visitanteId != d['visitanteId'] ||
          CatalogoFirebase.claveCategoria(p.torneo, p.categoria) != clave) {
        throw const FormatException('Cédula inconsistente.');
      }
      final k = clavePartido(p);
      final anterior = encuentros[k];
      if (anterior != null) {
        conflictos.add(
          '${p.fecha} / jornada ${p.jornada}: $anterior y ${doc.id}',
        );
      } else {
        encuentros[k] = doc.id;
      }
    }
    if (conflictos.isNotEmpty) {
      throw FormatException(
        'Posibles duplicados existentes. No se modificó nada.\n${conflictos.join('\n')}',
      );
    }
    final ref = referencia(clave, temporada);
    return _db.runTransaction<int>((tx) async {
      final actual = (await tx.get(refEstado)).data();
      final previo = (await tx.get(ref)).data();
      EstadoDisciplinaFirebase.decodificar(actual, clave);
      if (actual!['version'] != version ||
          actual['temporada'] != temporada ||
          FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException(
          'Cambió el estado. Actualiza e inicializa nuevamente.',
        );
      }
      if (previo != null) {
        final existente = leer(previo, clave, temporada);
        if (existente.length != encuentros.length ||
            encuentros.entries.any((e) => existente[e.key] != e.value)) {
          throw const FormatException(
            'El índice no coincide con los partidos. No se sobrescribió.',
          );
        }
        return existente.length;
      }
      tx.set(
        ref,
        documento(
          clave: clave,
          temporada: temporada,
          versionEstado: version,
          encuentros: encuentros,
          accion: 'inicio',
          referenciaId: clave,
          uid: uid,
        ),
      );
      return encuentros.length;
    });
  }
}
