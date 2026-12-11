import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'catalogo_firebase.dart';
import 'ambiente_resultados_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'equipos_firebase.dart';
import 'permisos_arena.dart';
import 'motor_expulsiones.dart';

class ModoCatalogoFirebase {
  // Solo se activa desde la entrada de pruebas.
  static bool activo = false;
  static const torneoPrueba = 'TORNEO INTEGRACION';

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static Future<List<Map<String, dynamic>>> cargarEquiposEdicion() async {
    await PermisosArena.verificar();
    final consulta = await _db
        .collection('equipos')
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final activas = await EquiposFirebase.categoriasActivas();
    return consulta.docs
        .where((doc) {
          final d = doc.data();
          return activas.containsKey(d['claveCategoria']) &&
              activas[d['claveCategoria']] == d['categoriaId'];
        })
        .map((doc) {
          final datos = doc.data();
          return <String, dynamic>{
            ...EquiposFirebase.formatoEquipo(datos),
            'version': datos['version'],
          };
        })
        .toList();
  }

  static Future<void> actualizarPlantilla({
    required Map<String, dynamic> original,
    required String nombre,
    required List<Map<String, dynamic>> jugadores,
    Map<String, dynamic>? destino,
  }) async {
    await PermisosArena.verificar();
    final id = EquiposFirebase.texto(original['id']);
    final version = original['version'];
    final nombreFinal = CatalogoFirebase.limpiar(nombre);
    if (id.isEmpty || version is! int || version < 1) {
      throw const FormatException('Vuelve a cargar el equipo.');
    }
    if (nombreFinal.isEmpty || nombreFinal.length > 100) {
      throw const FormatException('Nombre de equipo inválido.');
    }
    final plantilla = EquiposFirebase.validarJugadores(jugadores);
    final ref = _db.collection('equipos').doc(id);
    final indice = _db.collection('nombres_equipos');
    final claveOrigen = _claveOriginal(original);
    final claveDestino = destino == null
        ? claveOrigen
        : CatalogoFirebase.claveCategoria(
            EquiposFirebase.texto(destino['torneo']),
            EquiposFirebase.texto(destino['categoria']),
          );
    final cambia = claveDestino != claveOrigen;
    final guardas = cambia
        ? await _comprobarTraslado(original)
        : <DocumentReference<Map<String, dynamic>>, int?>{};

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');

    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      final actual = snap.data();
      if (actual == null || actual['version'] != version) {
        throw const FormatException(
          'El equipo cambió. Regresa y vuelve a cargarlo.',
        );
      }
      if (actual['claveCategoria'] != claveOrigen) {
        throw const FormatException(
          'La clasificación cambió. Recarga el equipo.',
        );
      }
      final origen = (await tx.get(
        _db.collection('categorias').doc(claveOrigen),
      )).data();
      if (origen == null ||
          origen['archivada'] == true ||
          origen['id'] != actual['categoriaId']) {
        throw const FormatException(
          'La categoría de origen ya no está disponible.',
        );
      }
      await _verificarGuardas(tx, guardas);
      Map<String, dynamic> clasificacion = origen;
      if (cambia) {
        final categoriaDestino = (await tx.get(
          _db.collection('categorias').doc(claveDestino),
        )).data();
        if (categoriaDestino == null ||
            categoriaDestino['archivada'] == true ||
            categoriaDestino['id'] != destino!['id'] ||
            categoriaDestino['clave'] != claveDestino) {
          throw const FormatException(
            'La categoría destino ya no está disponible.',
          );
        }
        clasificacion = categoriaDestino;
      }
      final anterior = EquiposFirebase.texto(actual['claveNombre']);
      final nueva = EquiposFirebase.claveNombre(
        torneo: clasificacion['torneo'].toString(),
        categoria: clasificacion['categoria'].toString(),
        nombre: nombreFinal,
        generacion: clasificacion['reutilizada'] == true
            ? clasificacion['id'] as String
            : null,
      );
      final refAnterior = indice.doc(anterior);
      final reservaAnterior = await tx.get(refAnterior);
      if (reservaAnterior.data()?['equipoId'] != id) {
        throw const FormatException('Índice de equipo inconsistente.');
      }
      final refNueva = indice.doc(nueva);
      if (anterior != nueva) {
        final reservaNueva = await tx.get(refNueva);
        if (reservaNueva.exists) {
          throw const FormatException('Ya existe un equipo con ese nombre.');
        }
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      // Guardar la plantilla y clasificación anteriores de forma atómica.
      if (cambia) {
        _archivar(tx, actual, 'traslado', claveDestino, uid);
      }
      // Leer todo antes de escribir. Conservar ID del equipo y jugadores.
      tx.update(ref, {
        'nombre': nombreFinal,
        'jugadores': plantilla,
        'claveNombre': nueva,
        'version': version + 1,
        if (cambia) ...{
          'torneo': clasificacion['torneo'],
          'categoria': clasificacion['categoria'],
          'categoriaId': clasificacion['id'],
          'claveCategoria': claveDestino,
        },
      });
      if (anterior != nueva) {
        tx.set(refNueva, {'equipoId': id});
        tx.delete(refAnterior);
      }
    });
  }

  static String _claveOriginal(Map<String, dynamic> equipo) =>
      CatalogoFirebase.claveCategoria(
        EquiposFirebase.texto(equipo['torneo']),
        EquiposFirebase.texto(equipo['categoria']),
      );

  // No trasladar sanciones activas entre categorías sin una regla deportiva
  // explícita. Las dos colecciones de pruebas comparten el catálogo.
  static Future<Map<DocumentReference<Map<String, dynamic>>, int?>>
  _comprobarTraslado(Map<String, dynamic> original) async {
    await PermisosArena.exigirAdministrador();
    final id = EquiposFirebase.texto(original['id']);
    final clave = _claveOriginal(original);
    final torneo = CatalogoFirebase.normalizar(
      EquiposFirebase.texto(original['torneo']),
    );
    if (AmbienteResultadosFirebase.produccion) {
      final ref = EstadoDisciplinaFirebase.referencia(clave);
      final snap = await ref
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      final sanciones = EstadoDisciplinaFirebase.decodificar(
        snap.data(),
        clave,
      );
      if (sanciones.any((s) => s.expulsion.equipoId == id && s.bloqueado)) {
        throw const FormatException(
          'El equipo tiene sanciones pendientes. No puede cambiar de clasificación hasta cumplirlas.',
        );
      }
      return {ref: snap.data()!['version'] as int};
    }
    final ambientes = [
      'piloto',
      if (torneo == 'integracion' || torneo == 'torneo integracion') 'prueba',
    ];
    final guardas = <DocumentReference<Map<String, dynamic>>, int?>{};
    for (final ambiente in ambientes) {
      final ref = _db.collection('estado_disciplina_$ambiente').doc(clave);
      final snap = await ref
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      final datos = snap.data();
      if (datos == null) {
        // Los primeros documentos de prueba pueden preceder al estado
        // disciplinario compartido. No ignorar ese historial.
        for (final campo in ['localId', 'visitanteId']) {
          final consulta = await _db
              .collection('cedulas_$ambiente')
              .where(campo, isEqualTo: id)
              .where('claveCategoria', isEqualTo: clave)
              .limit(1)
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 15));
          if (consulta.docs.isNotEmpty) {
            throw const FormatException(
              'Inicializa primero la disciplina de la categoría de origen.',
            );
          }
        }
        guardas[ref] = null;
        continue;
      }
      final version = datos['version'];
      final temporada = datos['temporada'];
      if (datos['claveCategoria'] != clave ||
          version is! int ||
          version < 1 ||
          temporada is! int ||
          temporada < 1 ||
          datos['datos'] is! String) {
        throw const FormatException('Estado disciplinario inconsistente.');
      }
      final lista = jsonDecode(datos['datos'] as String);
      if (lista is! List) {
        throw const FormatException('Lista de sanciones inválida.');
      }
      for (final item in lista) {
        final sancion = SancionArena.fromJson(
          Map<String, dynamic>.from(item as Map),
        );
        if (sancion.expulsion.equipoId == id && sancion.bloqueado) {
          throw const FormatException(
            'El equipo tiene sanciones pendientes. No puede cambiar de '
            'clasificación hasta cumplirlas.',
          );
        }
      }
      guardas[ref] = version;
    }
    return guardas;
  }

  // Una baja retira el documento del catálogo activo, pero conserva
  // una copia íntegra e inmutable en movimientos_equipos.
  static void _archivar(
    Transaction tx,
    Map<String, dynamic> equipo,
    String accion,
    String destino,
    String uid,
  ) {
    final id = EquiposFirebase.texto(equipo['id']);
    final version = equipo['version'];
    final clave = accion == 'baja' ? 'baja_$id' : 'traslado_${id}_v$version';
    tx.set(_db.collection('movimientos_equipos').doc(clave), {
      'equipoId': id,
      'equipo': equipo,
      'accion': accion,
      'destino': destino,
      'usuario': uid,
      'creadoEn': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> _verificarGuardas(
    Transaction tx,
    Map<DocumentReference<Map<String, dynamic>>, int?> guardas,
  ) async {
    for (final entrada in guardas.entries) {
      final actual = (await tx.get(entrada.key)).data();
      if ((actual == null) != (entrada.value == null) ||
          actual?['version'] != entrada.value) {
        throw const FormatException(
          'Se actualizó la categoría durante la operación. Vuelve a intentarlo.',
        );
      }
    }
  }

  static Future<void> darDeBaja({
    required Map<String, dynamic> original,
  }) async {
    await PermisosArena.exigirAdministrador();
    final id = EquiposFirebase.texto(original['id']);
    final version = original['version'];
    if (id.isEmpty || version is! int || version < 1) {
      throw const FormatException('Vuelve a cargar el equipo.');
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    final ref = _db.collection('equipos').doc(id);
    await _db.runTransaction<void>((tx) async {
      final actual = (await tx.get(ref)).data();
      if (actual == null ||
          actual['version'] != version ||
          actual['claveCategoria'] != _claveOriginal(original)) {
        throw const FormatException('El equipo cambió. Recarga los datos.');
      }
      final categoria = (await tx.get(
        _db.collection('categorias').doc(_claveOriginal(original)),
      )).data();
      if (categoria == null ||
          categoria['archivada'] == true ||
          categoria['id'] != actual['categoriaId']) {
        throw const FormatException('La categoría ya no está disponible.');
      }
      final reserva = _db
          .collection('nombres_equipos')
          .doc(EquiposFirebase.texto(actual['claveNombre']));
      if ((await tx.get(reserva)).data()?['equipoId'] != id) {
        throw const FormatException('Índice de equipo inconsistente.');
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      _archivar(tx, actual, 'baja', '', uid);
      tx.delete(ref);
      tx.delete(reserva);
    });
  }
}
