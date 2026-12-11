import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'catalogo_firebase.dart';
import 'motor_tablas.dart';
import 'motor_expulsiones.dart';
import 'control_disciplinario.dart';
import 'permisos_arena.dart';
import 'estado_disciplina_firebase.dart';

class _PartidoDisciplina {
  final PartidoTabla partido;
  final Timestamp guardadoEn;
  final List<ExpulsionPartido> expulsiones;
  const _PartidoDisciplina(this.partido, this.guardadoEn, this.expulsiones);
}

class DisciplinaFirebase {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static const temporadaPrueba = EstadoDisciplinaFirebase.temporada;
  static const _coleccion = AmbienteResultadosFirebase.asignaciones;
  static const maxPartidos = 200;
  static const maxSanciones = EstadoDisciplinaFirebase.limiteSanciones;

  static String claveSancion(ExpulsionPartido expulsion) {
    final clave = '${expulsion.partidoId}_${expulsion.jugadorId}';
    if (clave.length > 1400 || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(clave)) {
      throw const FormatException('Identificador de sanción inválido.');
    }
    return clave;
  }

  static _PartidoDisciplina _convertirPartido(
    String id,
    Map<String, dynamic> datos,
  ) {
    final cedula = Map<String, dynamic>.from(
      jsonDecode(datos['datos'] as String) as Map,
    );
    if (cedula['id'] != id ||
        datos['id'] != id ||
        datos['guardadoEn'] is! Timestamp) {
      throw const FormatException('Cédula inconsistente.');
    }
    final partido = PartidoTabla.desdeCedula(cedula).conGoleoIndividual(cedula);
    if (partido.localId != datos['localId'] ||
        partido.visitanteId != datos['visitanteId'] ||
        CatalogoFirebase.claveCategoria(partido.torneo, partido.categoria) !=
            datos['claveCategoria']) {
      throw const FormatException('Clasificación del partido inconsistente.');
    }
    ControlDisciplinario.validarTarjetas(
      (cedula['eventos'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
    return _PartidoDisciplina(
      partido,
      datos['guardadoEn'] as Timestamp,
      MotorExpulsiones.detectar(
        cedula: cedula,
        temporada: (datos['temporada'] ?? 1) as int,
      ),
    );
  }

  // Migración única de los datos ficticios ya aprobados. Las reglas nuevas
  // impiden crear cédulas/asignaciones hasta que exista el estado compartido.
  static Future<List<SancionArena>> _recuperarAnterior(String clave) async {
    final asignaciones = await _db
        .collection(_coleccion)
        .where('claveCategoria', isEqualTo: clave)
        .limit(maxSanciones + 1)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 30));
    final consulta = await _db
        .collection(AmbienteResultadosFirebase.cedulas)
        .where('claveCategoria', isEqualTo: clave)
        .limit(maxPartidos + 1)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 30));
    if (asignaciones.docs.length > maxSanciones ||
        consulta.docs.length > maxPartidos) {
      throw const FormatException('Se excedió el límite de migración.');
    }
    final partidos = consulta.docs
        .map((d) => _convertirPartido(d.id, d.data()))
        .toList();
    partidos.sort((a, b) {
      final orden = a.guardadoEn.compareTo(b.guardadoEn);
      return orden != 0 ? orden : a.partido.id.compareTo(b.partido.id);
    });
    final indice = {for (final d in asignaciones.docs) d.id: d.data()};
    final resultado = <SancionArena>[];
    final procesados = <String>{};
    for (final origen in partidos) {
      for (final e in origen.expulsiones) {
        final id = claveSancion(e);
        if (!procesados.add(id)) {
          throw const FormatException('Identidad disciplinaria duplicada.');
        }
        var s = SancionArena.pendiente(e);
        final a = indice.remove(id);
        if (a != null) {
          if (a['partidoId'] != e.partidoId ||
              a['equipoId'] != e.equipoId ||
              a['jugadorId'] != e.jugadorId ||
              a['temporada'] != temporadaPrueba ||
              a['partidos'] is! int ||
              a['asignadaEn'] is! Timestamp) {
            throw const FormatException(
              'Asignación de suspensión inconsistente.',
            );
          }
          final fecha = a['asignadaEn'] as Timestamp;
          if (fecha.compareTo(origen.guardadoEn) < 0) {
            throw const FormatException('Fecha de asignación inválida.');
          }
          s = s.asignar(a['partidos'] as int);
          for (final p in partidos) {
            if (p.guardadoEn.compareTo(fecha) <= 0) continue;
            s = s.registrarPartidoPosterior(
              partido: p.partido,
              temporada: temporadaPrueba,
              contarDefault: true,
            );
          }
        }
        resultado.add(s);
      }
    }
    if (indice.isNotEmpty) {
      throw const FormatException('Asignaciones sin expulsión verificable.');
    }
    return resultado;
  }

  static Future<List<SancionArena>> cargarSanciones({
    required String torneo,
    required String categoria,
    bool soloActivas = true,
  }) async {
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
    final ref = EstadoDisciplinaFirebase.referencia(clave);
    final snap = await ref
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    List<SancionArena> resultado;
    if (snap.exists) {
      resultado = EstadoDisciplinaFirebase.decodificar(snap.data(), clave);
    } else {
      if (AmbienteResultadosFirebase.produccion) {
        throw const FormatException(
          'Falta el estado disciplinario de la categoría. Contacta al administrador.',
        );
      }
      final anteriores = await _recuperarAnterior(clave);
      // Si otro administrador inicializó entretanto, utilizar su estado.
      resultado = await _db.runTransaction<List<SancionArena>>((tx) async {
        final actual = await tx.get(ref);
        if (FirebaseAuth.instance.currentUser?.uid != uid) {
          throw const FormatException('La sesión cambió.');
        }
        if (actual.exists) {
          return EstadoDisciplinaFirebase.decodificar(actual.data(), clave);
        }
        tx.set(
          ref,
          EstadoDisciplinaFirebase.documento(
            claveCategoria: clave,
            version: 1,
            sanciones: anteriores,
            accion: 'inicio',
            referenciaId: clave,
            uid: uid,
          ),
        );
        return anteriores;
      });
    }
    await PermisosArena.exigirAdministrador();
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw const FormatException('La sesión cambió.');
    }
    return soloActivas
        ? resultado.where((s) => s.bloqueado).toList()
        : resultado;
  }

  static Future<void> asignar({
    required SancionArena sancion,
    required int partidos,
  }) async {
    await PermisosArena.exigirAdministrador();
    if (!sancion.pendienteAsignacion || partidos < 1 || partidos > 99) {
      throw const FormatException(
        'Sanción no disponible o cantidad inválida (1 a 99).',
      );
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    final e = sancion.expulsion;
    final clave = EstadoDisciplinaFirebase.clave(e.torneo, e.categoria);
    final id = claveSancion(e);
    final ref = _db.collection(_coleccion).doc(id);
    final refPartido = _db
        .collection(AmbienteResultadosFirebase.cedulas)
        .doc(e.partidoId);
    final refEstado = EstadoDisciplinaFirebase.referencia(clave);
    await _db.runTransaction<void>((tx) async {
      final documento = await tx.get(refPartido);
      final existente = await tx.get(ref);
      final estado = (await tx.get(refEstado)).data();
      final lista = EstadoDisciplinaFirebase.decodificar(estado, clave);
      if (estado!['temporada'] != e.temporada) {
        throw const FormatException(
          'La temporada cambió. Actualiza las sanciones.',
        );
      }
      final i = lista.indexWhere((s) => s.id == sancion.id);
      final datos = documento.data();
      if (existente.exists || i < 0 || !lista[i].pendienteAsignacion) {
        throw const FormatException('La sanción cambió. Actualiza la tabla.');
      }
      if (datos == null || datos['claveCategoria'] != clave) {
        throw const FormatException('La cédula original no existe.');
      }
      final origen = _convertirPartido(documento.id, datos);
      if (origen.expulsiones
              .where(
                (x) =>
                    x.id == e.id &&
                    x.equipoId == e.equipoId &&
                    x.jugadorId == e.jugadorId,
              )
              .length !=
          1) {
        throw const FormatException('La expulsión no pudo verificarse.');
      }
      lista[i] = lista[i].asignar(partidos);
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      tx.set(ref, {
        'id': id,
        'partidoId': e.partidoId,
        'equipoId': e.equipoId,
        'jugadorId': e.jugadorId,
        'claveCategoria': clave,
        'temporada': e.temporada,
        'partidos': partidos,
        'usuario': uid,
        'asignadaEn': FieldValue.serverTimestamp(),
      });
      tx.set(
        refEstado,
        EstadoDisciplinaFirebase.documento(
          claveCategoria: clave,
          version: (estado['version'] as int) + 1,
          numeroTemporada: e.temporada,
          sanciones: lista,
          accion: 'asignacion',
          referenciaId: id,
          uid: uid,
        ),
      );
    });
  }
}
