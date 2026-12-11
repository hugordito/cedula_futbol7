import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'catalogo_firebase.dart';
import 'equipos_firebase.dart';
import 'control_disciplinario.dart';
import 'motor_tablas.dart';
import 'permisos_arena.dart';
import 'estado_disciplina_firebase.dart';
import 'indice_encuentros_firebase.dart';

// Almacenamiento aislado. NO registra resultados oficiales.
class CedulasFirebase {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static const _coleccion = AmbienteResultadosFirebase.cedulas;
  static const _firmas = AmbienteResultadosFirebase.firmas;
  static const _limite = 700000;
  static const _clavesFirmas = {
    'firmaLocal',
    'firmaArbitro1',
    'firmaArbitro2',
    'firmaAsistente',
    'firmaCronometrista',
    'firmaVisitante',
  };

  static String nuevoId() => _db.collection(_coleccion).doc().id;

  static bool esTorneoPrueba(String torneo) =>
      AmbienteResultadosFirebase.admiteTorneo(torneo);

  static Map<String, dynamic> _mapa(dynamic valor) {
    if (valor is! Map) {
      throw const FormatException('Formato de cédula inválido.');
    }
    return Map<String, dynamic>.from(valor);
  }

  static String _codificar(Map<String, dynamic> datos) {
    final json = jsonEncode(datos);
    if (utf8.encode(json).length > _limite) {
      throw const FormatException(
        'El documento excede el límite de almacenamiento. No se guardó.',
      );
    }
    return json;
  }

  static Map<String, dynamic> _validarFirmas(dynamic valor) {
    final firmas = _mapa(valor);
    final resultado = <String, dynamic>{};
    for (final entrada in firmas.entries) {
      final imagen = entrada.value;
      if (!_clavesFirmas.contains(entrada.key) || imagen is! String) {
        throw const FormatException('Firma inválida.');
      }
      if (imagen.isEmpty) continue;
      if (imagen.length > _limite) {
        throw const FormatException(
          'Una firma excede el límite de almacenamiento.',
        );
      }
      final bytes = base64Decode(imagen);
      const cabecera = [137, 80, 78, 71, 13, 10, 26, 10];
      if (bytes.length < cabecera.length ||
          List.generate(
            cabecera.length,
            (i) => bytes[i] == cabecera[i],
          ).contains(false)) {
        throw const FormatException('La firma no es PNG.');
      }
      resultado[entrada.key] = imagen;
    }
    return resultado;
  }

  static Future<bool> guardarPrueba(
    Map<String, dynamic> cedula, {
    required int temporadaEsperada,
    Map<String, List<Map<String, dynamic>>>? jugadoresNuevos,
  }) async {
    await PermisosArena.verificar();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');

    final copia = _mapa(jsonDecode(jsonEncode(cedula)));
    final altas = _mapa(jsonDecode(jsonEncode(jugadoresNuevos ?? {})));
    final partido = PartidoTabla.desdeCedula(copia).conGoleoIndividual(copia);
    ControlDisciplinario.validarTarjetas(
      (copia['eventos'] as List).map((e) => _mapa(e)).toList(),
    );
    final id = partido.id;
    final torneo = CatalogoFirebase.normalizar(partido.torneo);
    if (!esTorneoPrueba(torneo) || !RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(id)) {
      throw const FormatException(
        'El torneo no está habilitado en este entorno o el ID es inválido.',
      );
    }
    final clave = CatalogoFirebase.claveCategoria(
      partido.torneo,
      partido.categoria,
    );
    final firmas = _validarFirmas(copia.remove('firmas'));
    if (temporadaEsperada < 1) {
      throw const FormatException(
        'Temporada inválida. Vuelve a abrir la cédula.',
      );
    }
    copia['temporada'] = temporadaEsperada;
    final datos = _codificar(copia);
    final imagenes = _codificar(firmas);

    final ref = _db.collection(_coleccion).doc(id);
    final refFirmas = _db.collection(_firmas).doc(id);
    final refCategoria = _db.collection('categorias').doc(clave);
    final refLocal = _db.collection('equipos').doc(partido.localId);
    final refVisitante = _db.collection('equipos').doc(partido.visitanteId);

    final refEstado = EstadoDisciplinaFirebase.referencia(clave);
    final refIndice = IndiceEncuentrosFirebase.referencia(
      clave,
      temporadaEsperada,
    );
    final claveEncuentro = IndiceEncuentrosFirebase.clavePartido(partido);
    final fechaClave = IndiceEncuentrosFirebase.datoClave(partido.fecha);
    final jornadaClave = IndiceEncuentrosFirebase.datoClave(
      partido.jornada,
      permitirVacio: true,
    );

    // Hoja, firmas y disciplina se guardan en la misma transacción.
    await _db.runTransaction<void>((tx) async {
      final categoria = (await tx.get(refCategoria)).data();
      final local = (await tx.get(refLocal)).data();
      final visitante = (await tx.get(refVisitante)).data();
      final estado = (await tx.get(refEstado)).data();
      final indice = (await tx.get(refIndice)).data();
      if (categoria == null ||
          local == null ||
          visitante == null ||
          CatalogoFirebase.normalizar(categoria['torneo'].toString()) !=
              torneo ||
          categoria['archivada'] == true ||
          local['claveCategoria'] != clave ||
          visitante['claveCategoria'] != clave ||
          local['categoriaId'] != categoria['id'] ||
          visitante['categoriaId'] != categoria['id']) {
        throw const FormatException('Los equipos o la categoría cambiaron.');
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      _validarPlantilla(copia['equipoLocal'], local);
      _validarPlantilla(copia['equipoVisitante'], visitante);
      final plantillaLocal = AmbienteResultadosFirebase.produccion
          ? _prepararAltas(copia['equipoLocal'], local, altas['local'])
          : null;
      final plantillaVisitante = AmbienteResultadosFirebase.produccion
          ? _prepararAltas(
              copia['equipoVisitante'],
              visitante,
              altas['visitante'],
            )
          : null;
      final sanciones = EstadoDisciplinaFirebase.decodificar(estado, clave);
      if (estado!['temporada'] != temporadaEsperada) {
        throw const FormatException(
          'La temporada cambió. No se guardó el partido. Abre una nueva cédula.',
        );
      }
      final encuentros = IndiceEncuentrosFirebase.leer(
        indice,
        clave,
        temporadaEsperada,
      );
      if ((indice!['versionEstado'] as int) > (estado['version'] as int)) {
        throw const FormatException('Versión del índice inconsistente.');
      }
      if (encuentros.containsKey(claveEncuentro)) {
        throw const FormatException(
          'Este encuentro ya fue registrado en esta temporada. No se guardó otra cédula.',
        );
      }
      if (encuentros.length >= IndiceEncuentrosFirebase.limite) {
        throw const FormatException(
          'Se alcanzó el límite de partidos por temporada.',
        );
      }
      encuentros[claveEncuentro] = id;
      final actualizadas = EstadoDisciplinaFirebase.registrarPartido(
        anteriores: sanciones,
        cedula: copia,
        partido: partido,
        numeroTemporada: temporadaEsperada,
      );
      if (plantillaLocal != null) {
        tx.update(refLocal, {
          'jugadores': plantillaLocal,
          'version': (local['version'] as int) + 1,
        });
      }
      if (plantillaVisitante != null) {
        tx.update(refVisitante, {
          'jugadores': plantillaVisitante,
          'version': (visitante['version'] as int) + 1,
        });
      }
      tx.set(
        refIndice,
        IndiceEncuentrosFirebase.documento(
          clave: clave,
          temporada: temporadaEsperada,
          versionEstado: (estado['version'] as int) + 1,
          encuentros: encuentros,
          accion: 'partido',
          referenciaId: id,
          uid: uid,
        ),
      );
      tx.set(
        refEstado,
        EstadoDisciplinaFirebase.documento(
          claveCategoria: clave,
          version: (estado['version'] as int) + 1,
          numeroTemporada: temporadaEsperada,
          sanciones: actualizadas,
          accion: 'partido',
          referenciaId: id,
          uid: uid,
        ),
      );
      tx.set(ref, {
        'id': id,
        'usuario': uid,
        'torneo': torneo,
        'temporada': temporadaEsperada,
        'fechaClave': fechaClave,
        'jornadaClave': jornadaClave,
        'claveEncuentro': claveEncuentro,
        'claveCategoria': clave,
        'localId': partido.localId,
        'visitanteId': partido.visitanteId,
        'cantidadFirmas': firmas.length,
        'datos': datos,
        'guardadoEn': FieldValue.serverTimestamp(),
      });
      tx.set(refFirmas, {
        'id': id,
        'usuario': uid,
        'cantidadFirmas': firmas.length,
        'datos': imagenes,
        'guardadoEn': FieldValue.serverTimestamp(),
      });
    });
    return true;
  }

  static void _validarPlantilla(dynamic valor, Map<String, dynamic> equipo) {
    final hoja = _mapa(valor);
    if (hoja['id'] != equipo['id']) {
      throw const FormatException('Identidad del equipo inconsistente.');
    }
    final actuales = (equipo['jugadores'] as List).map(_mapa).toList();
    final jugadores = (hoja['jugadores'] as List).map(_mapa).toList();
    if (jugadores.length > 20 || jugadores.isEmpty) {
      throw const FormatException('Plantilla inválida.');
    }
    final ids = <String>{};
    final numeros = <int>{};
    for (final j in jugadores) {
      final id = MotorTablas.texto(j['id']);
      final numero = int.tryParse('${j['numero']}');
      if (id.isEmpty ||
          !ids.add(id) ||
          numero == null ||
          numero < 1 ||
          numero > 99 ||
          !numeros.add(numero)) {
        throw const FormatException('Identidad o dorsal de jugador inválido.');
      }
    }
    for (final j in actuales) {
      if (!jugadores.any(
        (x) => x['id'] == j['id'] && '${x['numero']}' == '${j['numero']}',
      )) {
        throw const FormatException(
          'La plantilla cambió. Vuelve a cargar los equipos antes de guardar.',
        );
      }
    }
  }

  // Solo incorporar las altas explícitas de la cédula; nunca sustituir
  // jugadores existentes ni modificar sus identidades o dorsales.
  static List<Map<String, dynamic>>? _prepararAltas(
    dynamic valor,
    Map<String, dynamic> equipo,
    dynamic pendientes,
  ) {
    final hoja = _mapa(valor);
    final actuales = (equipo['jugadores'] as List).map(_mapa).toList();
    final registrados = (hoja['jugadores'] as List).map(_mapa).toList();
    final nuevas = ((pendientes as List?) ?? []).map(_mapa).toList();
    final version = equipo['version'];
    if (version is! int || version < 1) {
      throw const FormatException('Versión de equipo inválida.');
    }
    if (CatalogoFirebase.limpiar('${hoja['nombre']}') !=
        CatalogoFirebase.limpiar('${equipo['nombre']}')) {
      throw const FormatException('El equipo cambió. Vuelve a cargarlo.');
    }
    final ids = <String>{};
    final dorsales = <int>{};
    final esperados = <String, Map<String, dynamic>>{};
    for (final jugador in [...actuales, ...nuevas]) {
      final id = MotorTablas.texto(jugador['id']);
      final numero = int.tryParse('${jugador['numero']}');
      final nombre = CatalogoFirebase.limpiar(
        MotorTablas.texto(jugador['nombre']),
      );
      if (id.isEmpty ||
          id.length > 150 ||
          !ids.add(id) ||
          numero == null ||
          numero < 1 ||
          numero > 99 ||
          !dorsales.add(numero) ||
          nombre.isEmpty ||
          nombre.length > 120) {
        throw const FormatException(
          'La plantilla cambió o contiene un jugador inválido. Recarga los equipos.',
        );
      }
      esperados[id] = jugador;
    }
    if (esperados.length != registrados.length || esperados.length > 20) {
      throw const FormatException(
        'La plantilla cambió o supera los 20 jugadores. Recarga los equipos.',
      );
    }
    for (final jugador in registrados) {
      final esperado = esperados[MotorTablas.texto(jugador['id'])];
      if (esperado == null ||
          '${esperado['numero']}' != '${jugador['numero']}' ||
          CatalogoFirebase.limpiar(MotorTablas.texto(esperado['nombre'])) !=
              CatalogoFirebase.limpiar(MotorTablas.texto(jugador['nombre']))) {
        throw const FormatException(
          'La plantilla cambió. Vuelve a cargar los equipos.',
        );
      }
    }
    if (nuevas.isEmpty) return null;
    return EquiposFirebase.validarJugadores([...actuales, ...nuevas]);
  }

  // El registro deportivo se conserva; solo se elimina del historial
  // y se libera el documento de firmas. Las dos operaciones son atómicas.
  static Future<void> eliminarDelHistorial(String id) async {
    if (!AmbienteResultadosFirebase.produccion) {
      throw const FormatException('Operación no disponible en este entorno.');
    }
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(id)) {
      throw const FormatException('Sesión o identificador inválido.');
    }
    final ref = _db.collection(_coleccion).doc(id);
    final refFirmas = _db.collection(_firmas).doc(id);
    await _db.runTransaction<void>((tx) async {
      final documento = await tx.get(ref);
      final datos = documento.data();
      if (datos == null) {
        throw const FormatException('La cédula no existe.');
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      if (datos['historialEliminado'] == true) return;
      final firmas = (await tx.get(refFirmas)).data();
      if (firmas == null ||
          firmas['id'] != id ||
          firmas['usuario'] != datos['usuario'] ||
          firmas['cantidadFirmas'] != datos['cantidadFirmas']) {
        throw const FormatException('Registro de firmas incompleto.');
      }
      tx.update(ref, {
        'historialEliminado': true,
        'eliminadoPor': uid,
        'eliminadoEn': FieldValue.serverTimestamp(),
      });
      tx.delete(refFirmas);
    });
  }

  static Future<List<Map<String, dynamic>>> cargarHistorialPrueba() async {
    await PermisosArena.exigirAdministrador();
    final base = _db
        .collection(_coleccion)
        .orderBy('guardadoEn', descending: true);
    final resultado = <Map<String, dynamic>>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    // Se omiten las cédulas retiradas antes de consultar sus firmas.
    // Paginar permite recuperar 30 visibles incluso si hay eliminadas
    // entre las más recientes; también admite documentos antiguos sin marca.
    while (resultado.length < 30) {
      final pagina = cursor == null ? base : base.startAfterDocument(cursor);
      final consulta = await pagina
          .limit(30)
          .get(const GetOptions(source: Source.server));
      if (consulta.docs.isEmpty) break;
      for (final doc in consulta.docs) {
        final datos = doc.data();
        if (datos['historialEliminado'] == true) continue;
        final imagenes =
            (await _db
                    .collection(_firmas)
                    .doc(doc.id)
                    .get(const GetOptions(source: Source.server)))
                .data();
        if (imagenes == null) {
          // Otro administrador pudo retirarla durante la consulta.
          final actual = (await doc.reference.get(
            const GetOptions(source: Source.server),
          )).data();
          if (actual?['historialEliminado'] == true) continue;
        }
        if (imagenes == null ||
            imagenes['usuario'] != datos['usuario'] ||
            imagenes['id'] != doc.id ||
            imagenes['cantidadFirmas'] != datos['cantidadFirmas']) {
          throw const FormatException('Registro incompleto.');
        }
        final hoja = _mapa(jsonDecode(datos['datos'] as String));
        final firmas = _validarFirmas(jsonDecode(imagenes['datos'] as String));
        if (hoja['id'] != doc.id || firmas.length != datos['cantidadFirmas']) {
          throw const FormatException('No coinciden los datos o las firmas.');
        }
        resultado.add({...hoja, 'firmas': firmas});
        if (resultado.length == 30) break;
      }
      if (consulta.docs.length < 30) break;
      cursor = consulta.docs.last;
    }
    return resultado;
  }
}
