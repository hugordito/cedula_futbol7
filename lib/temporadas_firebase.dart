import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'indice_encuentros_firebase.dart';
import 'resultados_firebase.dart';
import 'permisos_arena.dart';

class TemporadasFirebase {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static const coleccion = AmbienteResultadosFirebase.archivos;

  // La confirmación del administrador se refiere a una versión concreta.
  static Future<int> cerrar({
    required String torneo,
    required String categoria,
    required ResultadoConsultaFirebase esperado,
  }) async {
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
    // Volver a calcular para evitar archivar resultados de una consulta antigua.
    final resultado = await ResultadosFirebase.consultar(
      torneo: torneo,
      categoria: categoria,
    );
    final resumen = jsonEncode(resultado.resumen());
    if (esperado.claveCategoria != clave ||
        esperado.temporada != resultado.temporada ||
        esperado.versionEstado != resultado.versionEstado ||
        jsonEncode(esperado.resumen()) != resumen) {
      throw const FormatException(
        'Los resultados cambiaron. Actualiza y confirma nuevamente.',
      );
    }
    if (resultado.posiblesDuplicados > 0) {
      throw const FormatException(
        'Hay posibles encuentros repetidos. Revisa antes de cerrar.',
      );
    }
    if (resultado.partidos.isEmpty) {
      throw const FormatException('No hay partidos en la temporada actual.');
    }
    if (utf8.encode(resumen).length > 300000) {
      throw const FormatException(
        'El resumen excede el límite de almacenamiento.',
      );
    }
    final ref = EstadoDisciplinaFirebase.referencia(clave);
    final archivo = _db.collection(coleccion).doc();
    final refIndiceSiguiente = IndiceEncuentrosFirebase.referencia(
      clave,
      resultado.temporada + 1,
    );
    return _db.runTransaction<int>((tx) async {
      final estado = (await tx.get(ref)).data();
      EstadoDisciplinaFirebase.decodificar(estado, clave);
      if (estado!['version'] != resultado.versionEstado ||
          estado['temporada'] != resultado.temporada) {
        throw const FormatException(
          'Hubo un cambio simultáneo. Actualiza antes de cerrar.',
        );
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      final siguiente = resultado.temporada + 1;
      final indiceSiguiente = await tx.get(refIndiceSiguiente);
      if (indiceSiguiente.exists) {
        throw const FormatException(
          'Ya existe un índice para la temporada siguiente. No se cerró.',
        );
      }
      tx.set(
        refIndiceSiguiente,
        IndiceEncuentrosFirebase.documento(
          clave: clave,
          temporada: siguiente,
          versionEstado: resultado.versionEstado + 1,
          encuentros: {},
          accion: 'cierre',
          referenciaId: archivo.id,
          uid: uid,
        ),
      );
      tx.set(archivo, {
        'id': archivo.id,
        'claveCategoria': clave,
        'temporada': resultado.temporada,
        'versionEstado': resultado.versionEstado,
        'sanciones': estado['datos'],
        'resultados': resumen,
        'usuario': uid,
        'cerradaEn': FieldValue.serverTimestamp(),
      });
      tx.set(
        ref,
        EstadoDisciplinaFirebase.documento(
          claveCategoria: clave,
          version: resultado.versionEstado + 1,
          numeroTemporada: siguiente,
          sanciones: [],
          accion: 'cierre',
          referenciaId: archivo.id,
          uid: uid,
        ),
      );
      return siguiente;
    });
  }

  static Future<List<Map<String, dynamic>>> cargarArchivadas({
    required String torneo,
    required String categoria,
  }) async {
    await PermisosArena.exigirAdministrador();
    final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
    final consulta = await _db
        .collection(coleccion)
        .where('claveCategoria', isEqualTo: clave)
        .limit(101)
        .get(const GetOptions(source: Source.server));
    if (consulta.docs.length > 100) {
      throw const FormatException(
        'Se excedió el límite de temporadas archivadas.',
      );
    }
    final archivos = <Map<String, dynamic>>[];
    final numeros = <int>{};
    for (final doc in consulta.docs) {
      final d = doc.data();
      final numero = d['temporada'];
      if (d['id'] != doc.id ||
          numero is! int ||
          numero < 1 ||
          !numeros.add(numero)) {
        throw const FormatException('Archivo de temporada inconsistente.');
      }
      final resultados = Map<String, dynamic>.from(
        jsonDecode(d['resultados'] as String) as Map,
      );
      final sanciones = EstadoDisciplinaFirebase.decodificar({
        'claveCategoria': clave,
        'temporada': numero,
        'version': d['versionEstado'],
        'datos': d['sanciones'],
      }, clave);
      archivos.add({
        'temporada': numero,
        'resultados': resultados,
        'sanciones': sanciones.length,
      });
    }
    archivos.sort(
      (a, b) => (b['temporada'] as int).compareTo(a['temporada'] as int),
    );
    await PermisosArena.exigirAdministrador();
    return archivos;
  }
}
