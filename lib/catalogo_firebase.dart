import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'ambiente_resultados_firebase.dart';
import 'permisos_arena.dart';
import 'resultados_firebase.dart';

class CatalogoFirebase {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static const _coleccion = 'categorias';

  static String limpiar(String texto) =>
      texto.trim().replaceAll(RegExp(r'\s+'), ' ');
  static String normalizar(String texto) => limpiar(texto).toLowerCase();

  static String claveCategoria(String torneo, String categoria) =>
      base64UrlEncode(
        utf8.encode(jsonEncode([normalizar(torneo), normalizar(categoria)])),
      ).replaceAll('=', '');

  static void validarClasificacion(String torneo, String categoria) {
    final t = limpiar(torneo);
    final c = limpiar(categoria);
    if (t.isEmpty || c.isEmpty) {
      throw const FormatException('Completa el torneo y la categoría.');
    }
    if (t.length > 80 || c.length > 80) {
      throw const FormatException(
        'El torneo y la categoría deben tener un máximo de 80 caracteres.',
      );
    }
  }

  static void _verificarEntorno() {
    final proyecto = Firebase.app().options.projectId;
    final esperado = AmbienteResultadosFirebase.produccion
        ? 'arena-moustache-produccion'
        : 'arena-moustache';
    if (proyecto != esperado) {
      throw StateError(
        'La configuración de conexión no corresponde al entorno seleccionado.',
      );
    }
  }

  static Future<List<Map<String, dynamic>>> cargarCategorias() async {
    _verificarEntorno();
    await PermisosArena.verificar();
    final consulta = await _db
        .collection(_coleccion)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final resultado = <Map<String, dynamic>>[];
    for (final documento in consulta.docs) {
      final datos = documento.data();
      if (datos['archivada'] == true) continue;
      resultado.add({
        'id': datos['id'],
        'torneo': datos['torneo'],
        'categoria': datos['categoria'],
        'creadaEn': datos['creadaEn'],
      });
    }
    resultado.sort((a, b) {
      final orden = normalizar(a['torneo'].toString())
          .compareTo(normalizar(b['torneo'].toString()));
      if (orden != 0) {
        return orden;
      }
      return normalizar(a['categoria'].toString())
          .compareTo(normalizar(b['categoria'].toString()));
    });
    return resultado;
  }

  static Future<Map<String, dynamic>> agregarCategoria({
    required String torneo,
    required String categoria,
    String? idExistente,
    String? creadaEnExistente,
  }) async {
    _verificarEntorno();
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      throw const FormatException('Inicia sesión.');
    }
    final torneoFinal = limpiar(torneo);
    final categoriaFinal = limpiar(categoria);
    validarClasificacion(torneoFinal, categoriaFinal);
    final clave = claveCategoria(torneoFinal, categoriaFinal);
    if (clave.length > 1400) {
      throw const FormatException(
        'El identificador de categoría es demasiado largo.',
      );
    }
    final referencia = _db.collection(_coleccion).doc(clave);
    final id = idExistente ?? _db.collection(_coleccion).doc().id;
    final creadaEn =
        creadaEnExistente ?? DateTime.now().toUtc().toIso8601String();
    if (id.trim().isEmpty || id.length > 150) {
      throw const FormatException('Identificador de categoría inválido.');
    }
    if (creadaEn.trim().isEmpty || creadaEn.length > 40) {
      throw const FormatException('Fecha de creación inválida.');
    }
    final nueva = <String, dynamic>{
      'id': id,
      'torneo': torneoFinal,
      'categoria': categoriaFinal,
      'creadaEn': creadaEn,
    };
    // Conservar el archivo deportivo de la inscripción retirada. La nueva
    // inscripción tendrá otro ID y una temporada nunca usada anteriormente.
    final previo = (await referencia.get(
      const GetOptions(source: Source.server),
    )).data();
    ResultadoConsultaFirebase? consultaAnterior;
    if (previo != null) {
      if (previo['archivada'] != true) {
        throw const FormatException('Esta categoría ya existe en el torneo.');
      }
      if (!AmbienteResultadosFirebase.produccion || idExistente != null) {
        throw const FormatException(
          'Solo se permite reutilizar nombres con un alta nueva de producción.',
        );
      }
      // Mantener los nombres canónicos, incluyendo mayúsculas/minúsculas.
      nueva['torneo'] = previo['torneo'];
      nueva['categoria'] = previo['categoria'];
      final resultado = await ResultadosFirebase.consultar(
        torneo: torneoFinal,
        categoria: categoriaFinal,
        categoriaArchivadaId: previo['id'] as String,
      );
      consultaAnterior = resultado;
      if (resultado.posiblesDuplicados > 0) {
        throw const FormatException(
          'Hay encuentros duplicados en la categoría archivada.',
        );
      }
    }
    final anterior = consultaAnterior;
    final resumenAnterior = anterior == null
        ? null
        : jsonEncode(anterior.resumen());
    if (resumenAnterior != null &&
        utf8.encode(resumenAnterior).length > 300000) {
      throw const FormatException(
        'El resumen archivado excede el límite de almacenamiento.',
      );
    }
    final refEstado = _db
        .collection(AmbienteResultadosFirebase.estado)
        .doc(clave);
    final refArchivo = _db
        .collection(AmbienteResultadosFirebase.archivos)
        .doc(id);
    await _db.runTransaction<void>((tx) async {
      final existente = await tx.get(referencia);
      final actual = existente.data();
      if (anterior != null) {
        final estado = (await tx.get(refEstado)).data();
        final siguiente = anterior.temporada + 1;
        final version = anterior.versionEstado + 1;
        final refIndice = _db
            .collection(AmbienteResultadosFirebase.indices)
            .doc('$clave--$siguiente');
        final archivo = await tx.get(refArchivo);
        final indice = await tx.get(refIndice);
        if (actual == null ||
            actual['archivada'] != true ||
            actual['id'] != previo!['id'] ||
            estado == null ||
            estado['temporada'] != anterior.temporada ||
            estado['version'] != anterior.versionEstado ||
            archivo.exists ||
            indice.exists) {
          throw const FormatException(
            'La categoría cambió. Vuelve a intentarlo.',
          );
        }
        if (FirebaseAuth.instance.currentUser?.uid != uid) {
          throw const FormatException('La sesión cambió.');
        }
        tx.set(referencia, {...nueva, 'clave': clave, 'reutilizada': true});
        tx.set(refArchivo, {
          'id': id,
          'claveCategoria': clave,
          'temporada': anterior.temporada,
          'versionEstado': anterior.versionEstado,
          'sanciones': estado['datos'],
          'resultados': resumenAnterior!,
          'usuario': uid,
          'cerradaEn': FieldValue.serverTimestamp(),
        });
        tx.set(refEstado, {
          'claveCategoria': clave,
          'temporada': siguiente,
          'version': version,
          'datos': '[]',
          'accion': 'cierre',
          'referencia': id,
          'usuario': uid,
          'actualizadoEn': FieldValue.serverTimestamp(),
        });
        tx.set(refIndice, {
          'claveCategoria': clave,
          'temporada': siguiente,
          'versionEstado': version,
          'encuentros': <String, String>{},
          'accion': 'cierre',
          'referencia': id,
          'usuario': uid,
          'actualizadoEn': FieldValue.serverTimestamp(),
        });
        return;
      }
      if (existente.exists) {
        throw const FormatException(
          'Esta categoría ya existe o cambió. Vuelve a intentarlo.',
        );
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      tx.set(referencia, {...nueva, 'clave': clave});
      if (AmbienteResultadosFirebase.produccion) {
        // Las tres escrituras se confirman juntas o ninguna se confirma.
        tx.set(_db.collection(AmbienteResultadosFirebase.estado).doc(clave), {
          'claveCategoria': clave,
          'temporada': 1,
          'version': 1,
          'datos': '[]',
          'accion': 'inicio',
          'referencia': clave,
          'usuario': uid,
          'actualizadoEn': FieldValue.serverTimestamp(),
        });
        tx.set(
          _db.collection(AmbienteResultadosFirebase.indices).doc('$clave--1'),
          {
            'claveCategoria': clave,
            'temporada': 1,
            'versionEstado': 1,
            'encuentros': <String, String>{},
            'accion': 'inicio',
            'referencia': clave,
            'usuario': uid,
            'actualizadoEn': FieldValue.serverTimestamp(),
          },
        );
      }
    });
    return nueva;
  }

  // Retirar del catálogo sin destruir resultados ni identidades.
  static Future<int> archivarClasificacion({
    required String torneo,
    String? categoria,
  }) async {
    _verificarEntorno();
    if (!AmbienteResultadosFirebase.produccion) {
      throw const FormatException('Operación disponible en producción.');
    }
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    if (normalizar(torneo).isEmpty ||
        (categoria != null && normalizar(categoria).isEmpty)) {
      throw const FormatException('Clasificación inválida.');
    }
    final consulta = await _db
        .collection(_coleccion)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final seleccion = consulta.docs.where((doc) {
      final d = doc.data();
      return d['archivada'] != true &&
          normalizar(d['torneo'].toString()) == normalizar(torneo) &&
          (categoria == null ||
              normalizar(d['categoria'].toString()) == normalizar(categoria));
    }).toList();
    if (seleccion.isEmpty) {
      throw const FormatException('La clasificación ya no está disponible.');
    }
    // Límite conservador por operación para las reglas de Firestore.
    if (seleccion.length > 10) {
      throw const FormatException('Retira las categorías individualmente.');
    }
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw const FormatException('La sesión cambió.');
    }
    await _db.runTransaction<void>((tx) async {
      for (final doc in seleccion) {
        final actual = (await tx.get(doc.reference)).data();
        if (actual == null ||
            actual['id'] != doc.data()['id'] ||
            actual['archivada'] == true) {
          throw const FormatException(
            'La clasificación cambió. Actualiza antes de retirar.',
          );
        }
      }
      if (FirebaseAuth.instance.currentUser?.uid != uid) {
        throw const FormatException('La sesión cambió.');
      }
      for (final doc in seleccion) {
        tx.update(doc.reference, {
          'archivada': true,
          'archivadaPor': uid,
          'archivadaEn': FieldValue.serverTimestamp(),
        });
      }
    });
    return seleccion.length;
  }
}
