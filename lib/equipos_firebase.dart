import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'catalogo_firebase.dart';
import 'identidad_jugador.dart';
import 'permisos_arena.dart';

class EquiposFirebase {
  static const int maxJugadores = 20;
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _equipos =>
      _db.collection('equipos');
  static CollectionReference<Map<String, dynamic>> get _nombres =>
      _db.collection('nombres_equipos');

  static String limpiar(String texto) => CatalogoFirebase.limpiar(texto);
  static String normalizar(String texto) => CatalogoFirebase.normalizar(texto);
  static String texto(dynamic valor) => valor?.toString().trim() ?? '';

  static String claveNombre({
    required String torneo,
    required String categoria,
    required String nombre,
    String? generacion,
  }) {
    final contenido = jsonEncode([
      normalizar(torneo),
      normalizar(categoria),
      normalizar(nombre),
    ]);
    final base = base64UrlEncode(utf8.encode(contenido)).replaceAll('=', '');
    final clave = generacion == null ? base : '${generacion}_$base';
    if (clave.length > 1400) {
      throw const FormatException(
        'El nombre o la clasificación del equipo son demasiado largos.',
      );
    }
    return clave;
  }

  static List<Map<String, dynamic>> validarJugadores(
    List<Map<String, dynamic>> jugadores,
  ) {
    if (jugadores.isEmpty) {
      throw const FormatException('Registra al menos un jugador.');
    }
    if (jugadores.length > maxJugadores) {
      throw const FormatException('Solo se permiten 20 jugadores por equipo.');
    }
    final numeros = <int>{};
    final ids = <String>{};
    final resultado = <Map<String, dynamic>>[];
    for (final jugador in jugadores) {
      final numero = int.tryParse(texto(jugador['numero']));
      final nombre = limpiar(texto(jugador['nombre']));
      if (numero == null || numero < 1 || numero > 99) {
        throw const FormatException('Los números deben estar entre 1 y 99.');
      }
      if (nombre.isEmpty || nombre.length > 120) {
        throw const FormatException('Nombre de jugador inválido.');
      }
      if (!numeros.add(numero)) {
        throw FormatException('El número $numero está repetido.');
      }
      var id = IdentidadJugador.leer(jugador['id']);
      if (id.isEmpty) id = IdentidadJugador.nueva();
      if (id.length > 150) {
        throw const FormatException('Identificador de jugador inválido.');
      }
      if (!ids.add(id)) {
        throw const FormatException(
          'Hay identificadores de jugadores duplicados.',
        );
      }
      resultado.add({'id': id, 'numero': numero, 'nombre': nombre});
    }
    return resultado;
  }

  static Map<String, dynamic> formatoEquipo(Map<String, dynamic> datos) {
    return {
      'id': datos['id'],
      'nombre': datos['nombre'],
      'torneo': datos['torneo'],
      'categoria': datos['categoria'],
      'categoriaId': datos['categoriaId'],
      'jugadores': (datos['jugadores'] as List)
          .map((j) => Map<String, dynamic>.from(j as Map))
          .toList(),
    };
  }

  // La lista de categorías activas se obtiene del servidor. No se borran equipos.
  static Future<Map<String, dynamic>> categoriasActivas() async {
    final categorias = await CatalogoFirebase.cargarCategorias();
    return {
      for (final c in categorias)
        CatalogoFirebase.claveCategoria(
          texto(c['torneo']),
          texto(c['categoria']),
        ): c['id'],
    };
  }

  static Future<List<Map<String, dynamic>>> cargarEquipos({
    String? torneo,
    String? categoria,
  }) async {
    await PermisosArena.verificar();
    if ((torneo == null) != (categoria == null)) {
      throw const FormatException('Selecciona torneo y categoría.');
    }
    Query<Map<String, dynamic>> consulta = _equipos;
    if (torneo != null && categoria != null) {
      consulta = consulta.where(
        'claveCategoria',
        isEqualTo: CatalogoFirebase.claveCategoria(torneo, categoria),
      );
    }
    final respuesta = await consulta
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final activas = await categoriasActivas();
    final equipos = respuesta.docs
        .where((doc) {
          final d = doc.data();
          return activas.containsKey(d['claveCategoria']) &&
              activas[d['claveCategoria']] == d['categoriaId'];
        })
        .map((doc) => formatoEquipo(doc.data()))
        .toList();
    equipos.sort((a, b) {
      final porTorneo = normalizar(texto(a['torneo']))
          .compareTo(normalizar(texto(b['torneo'])));
      if (porTorneo != 0) return porTorneo;
      final porCategoria = normalizar(texto(a['categoria']))
          .compareTo(normalizar(texto(b['categoria'])));
      if (porCategoria != 0) return porCategoria;
      return normalizar(texto(a['nombre']))
          .compareTo(normalizar(texto(b['nombre'])));
    });
    return equipos;
  }

  static Future<Map<String, dynamic>> agregarEquipo({
    required String nombre,
    required String torneo,
    required String categoria,
    required String categoriaId,
    required List<Map<String, dynamic>> jugadores,
    String? idExistente,
  }) async {
    final rol = await PermisosArena.verificar();
    if (idExistente != null && rol != RolArena.administrador) {
      throw const FormatException(PermisosArena.mensaje);
    }
    final nombreFinal = limpiar(nombre);
    if (nombreFinal.isEmpty || nombreFinal.length > 100) {
      throw const FormatException('El nombre del equipo no es válido.');
    }
    CatalogoFirebase.validarClasificacion(torneo, categoria);
    final plantilla = validarJugadores(jugadores);
    final claveCategoria = CatalogoFirebase.claveCategoria(torneo, categoria);
    final id = idExistente ?? _equipos.doc().id;
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id) || id.length > 150) {
      throw const FormatException('Identificador de equipo inválido.');
    }
    final referenciaEquipo = _equipos.doc(id);
    final referenciaCategoria = _db
        .collection('categorias')
        .doc(claveCategoria);
    return _db.runTransaction<Map<String, dynamic>>((transaccion) async {
      final categoriaGuardada = await transaccion.get(referenciaCategoria);
      final equipoGuardado = await transaccion.get(referenciaEquipo);
      final datosCategoria = categoriaGuardada.data();
      if (!categoriaGuardada.exists ||
          datosCategoria == null ||
          datosCategoria['archivada'] == true ||
          datosCategoria['id'] != categoriaId) {
        throw const FormatException('La categoría ya no está disponible.');
      }
      final claveEquipo = claveNombre(
        torneo: torneo,
        categoria: categoria,
        nombre: nombreFinal,
        generacion: datosCategoria['reutilizada'] == true ? categoriaId : null,
      );
      final referenciaNombre = _nombres.doc(claveEquipo);
      final nombreGuardado = await transaccion.get(referenciaNombre);
      if (nombreGuardado.exists) {
        throw FormatException(
          'Ya existe "$nombreFinal" en este torneo y categoría.',
        );
      }
      if (equipoGuardado.exists) {
        throw const FormatException(
          'El identificador del equipo ya está registrado.',
        );
      }
      final nuevoEquipo = <String, dynamic>{
        'id': id,
        'nombre': nombreFinal,
        'torneo': datosCategoria['torneo'],
        'categoria': datosCategoria['categoria'],
        'categoriaId': categoriaId,
        'claveCategoria': claveCategoria,
        'claveNombre': claveEquipo,
        'jugadores': plantilla,
        'version': 1,
      };
      transaccion.set(referenciaEquipo, nuevoEquipo);
      transaccion.set(referenciaNombre, {'equipoId': id});
      return formatoEquipo(nuevoEquipo);
    });
  }
}
