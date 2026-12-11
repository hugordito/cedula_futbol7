import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'catalogo_firebase.dart';
import 'equipos_firebase.dart';

// ==============================================
// MIGRACION DEL CATALOGO A FIREBASE
// ARENA MOUSTACHE
// ==============================================

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const MigracionArenaApp());
}

class MigracionArenaApp extends StatelessWidget {
  const MigracionArenaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Migración Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaMigracionArena(rol: rol),
      ),
    );
  }
}

// ==============================================
// PLAN DE MIGRACION
// ==============================================

class PlanMigracionArena {
  final List<Map<String, dynamic>> categorias;
  final List<Map<String, dynamic>> equipos;
  final String resumen;
  final String huella;

  const PlanMigracionArena({
    required this.categorias,
    required this.equipos,
    required this.resumen,
    required this.huella,
  });
}

// ==============================================
// MOTOR DE MIGRACION
// ==============================================

class MigracionCatalogoArena {
  static String texto(dynamic valor) => valor?.toString().trim() ?? '';

  static Future<List<Map<String, dynamic>>> leerLocal(String clave) async {
    final prefs = SharedPreferencesAsync();

    final contenido = await prefs.getString(clave);

    final datos = jsonDecode(contenido ?? '[]');

    if (datos is! List) {
      throw FormatException('Datos locales inválidos: $clave');
    }

    return datos.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  // ============================================
  // VALIDAR CATEGORIAS
  // ============================================

  static Map<String, dynamic> categoriaValida(Map<String, dynamic> datos) {
    final id = texto(datos['id']);

    final torneo = CatalogoFirebase.limpiar(texto(datos['torneo']));

    final categoria = CatalogoFirebase.limpiar(texto(datos['categoria']));

    final creadaEn = texto(datos['creadaEn']);

    CatalogoFirebase.validarClasificacion(torneo, categoria);

    if (id.isEmpty || id.length > 150) {
      throw const FormatException('Categoría sin identificador válido.');
    }

    if (creadaEn.isEmpty || creadaEn.length > 40) {
      throw FormatException('Fecha de registro inválida: $categoria');
    }

    return {
      'id': id,
      'torneo': torneo,
      'categoria': categoria,
      'creadaEn': creadaEn,
    };
  }

  static String claveCategoria(Map<String, dynamic> datos) {
    return CatalogoFirebase.claveCategoria(
      texto(datos['torneo']),
      texto(datos['categoria']),
    );
  }

  // ============================================
  // VALIDAR EQUIPOS
  // ============================================

  static Map<String, dynamic> equipoValido(
    Map<String, dynamic> datos,
    Map<String, Map<String, dynamic>> catalogo,
  ) {
    final id = texto(datos['id']);

    final nombre = CatalogoFirebase.limpiar(texto(datos['nombre']));

    final clave = claveCategoria(datos);

    final categoria = catalogo[clave];

    if (categoria == null || categoria['id'] != texto(datos['categoriaId'])) {
      throw FormatException('Clasificación incompatible: $nombre');
    }

    if (id.isEmpty ||
        id.length > 150 ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      throw FormatException('Identificador inválido: $nombre');
    }

    if (nombre.isEmpty || nombre.length > 100) {
      throw const FormatException('Nombre de equipo inválido.');
    }

    final jugadores = (datos['jugadores'] as List)
        .map((j) => Map<String, dynamic>.from(j as Map))
        .toList();

    // No generar IDs durante la migracion.

    for (final jugador in jugadores) {
      final idJugador = texto(jugador['id']);

      if (idJugador.isEmpty || jugador['id'] != idJugador) {
        throw FormatException('Jugador sin ID válido en $nombre.');
      }
    }

    return {
      'id': id,
      'nombre': nombre,
      'torneo': categoria['torneo'],
      'categoria': categoria['categoria'],
      'categoriaId': categoria['id'],
      'jugadores': EquiposFirebase.validarJugadores(jugadores),
    };
  }

  static String claveEquipo(Map<String, dynamic> equipo) {
    return EquiposFirebase.claveNombre(
      torneo: texto(equipo['torneo']),
      categoria: texto(equipo['categoria']),
      nombre: texto(equipo['nombre']),
    );
  }

  // ============================================
  // INDEXAR SIN PERMITIR DUPLICADOS
  // ============================================

  static Map<String, Map<String, dynamic>> indexar(
    List<Map<String, dynamic>> datos,
    String Function(Map<String, dynamic>) obtenerClave,
  ) {
    final resultado = <String, Map<String, dynamic>>{};

    final ids = <String>{};

    for (final registro in datos) {
      final clave = obtenerClave(registro);

      final id = texto(registro['id']);

      if (resultado.containsKey(clave) || !ids.add(id)) {
        throw FormatException('Registro duplicado: $registro');
      }

      resultado[clave] = registro;
    }

    return resultado;
  }

  // ============================================
  // COMPARAR DATOS LOCALES Y FIREBASE
  // ============================================

  static List<Map<String, dynamic>> pendientes(
    Map<String, Map<String, dynamic>> locales,
    Map<String, Map<String, dynamic>> remotos,
  ) {
    final resultado = <Map<String, dynamic>>[];

    for (final entrada in locales.entries) {
      final remoto = remotos[entrada.key];

      if (remoto != null) {
        if (jsonEncode(remoto) != jsonEncode(entrada.value)) {
          throw FormatException(
            'Conflicto con Firebase: '
            '${entrada.value['nombre'] ?? entrada.value['categoria']}',
          );
        }

        continue;
      }

      if (remotos.values.any((r) => r['id'] == entrada.value['id'])) {
        throw const FormatException(
          'Un identificador ya existe con otra '
          'clasificación o nombre.',
        );
      }

      resultado.add(entrada.value);
    }

    return resultado;
  }

  // ============================================
  // REVISAR MIGRACION SIN ESCRIBIR
  // ============================================

  static Future<PlanMigracionArena> revisar() async {
    await PermisosArena.exigirAdministrador();

    final categoriasLocales = indexar(
      (await leerLocal('torneos_categorias')).map(categoriaValida).toList(),
      claveCategoria,
    );

    final categoriasFirebase = indexar(
      (await CatalogoFirebase.cargarCategorias()).map(categoriaValida).toList(),
      claveCategoria,
    );

    final nuevasCategorias = pendientes(categoriasLocales, categoriasFirebase);

    final equiposLocales = indexar(
      (await leerLocal('equipos'))
          .map((e) => equipoValido(e, categoriasLocales))
          .toList(),
      claveEquipo,
    );

    final equiposRemotos = indexar(
      (await EquiposFirebase.cargarEquipos())
          .map((e) => equipoValido(e, categoriasFirebase))
          .toList(),
      claveEquipo,
    );

    final nuevosEquipos = pendientes(equiposLocales, equiposRemotos);

    // Validar IDs de jugadores en el catalogo
    // combinado sin duplicar equipos coincidentes.

    final combinados = {...equiposRemotos, ...equiposLocales};

    final idsJugadores = <String>{};

    for (final equipo in combinados.values) {
      for (final jugador in equipo['jugadores'] as List) {
        final id = texto(jugador['id']);

        if (!idsJugadores.add(id)) {
          throw FormatException(
            'ID de jugador duplicado: '
            '${equipo['nombre']}',
          );
        }
      }
    }

    final extrasCategorias = categoriasFirebase.keys
        .where((k) => !categoriasLocales.containsKey(k))
        .length;

    final extrasEquipos = equiposRemotos.keys
        .where((k) => !equiposLocales.containsKey(k))
        .length;

    final resumen = StringBuffer();

    resumen.writeln('REVISIÓN COMPLETADA\n');

    resumen.writeln('Categorías locales: ${categoriasLocales.length}');

    resumen.writeln('Equipos locales: ${equiposLocales.length}');

    resumen.writeln('Categorías pendientes: ${nuevasCategorias.length}');

    resumen.writeln('Equipos pendientes: ${nuevosEquipos.length}');

    resumen.writeln('Categorías solo en Firebase: $extrasCategorias');

    resumen.writeln('Equipos solo en Firebase: $extrasEquipos');

    resumen.writeln('\nCATEGORÍAS POR MIGRAR:');

    for (final categoria in nuevasCategorias) {
      resumen.writeln(
        '- ${categoria['torneo']} / '
        '${categoria['categoria']}',
      );
    }

    resumen.writeln('\nEQUIPOS POR MIGRAR:');

    for (final equipo in nuevosEquipos) {
      resumen.writeln(
        '- ${equipo['nombre']} '
        '(${(equipo['jugadores'] as List).length} jugadores)',
      );
    }

    return PlanMigracionArena(
      categorias: nuevasCategorias,
      equipos: nuevosEquipos,
      resumen: resumen.toString(),
      huella: jsonEncode([
        categoriasLocales,
        categoriasFirebase,
        equiposLocales,
        equiposRemotos,
      ]),
    );
  }

  // ============================================
  // EJECUTAR MIGRACION
  // ============================================

  static Future<void> migrar(PlanMigracionArena aprobado) async {
    await PermisosArena.exigirAdministrador();

    final actual = await revisar();

    if (actual.huella != aprobado.huella) {
      throw const FormatException(
        'Los datos cambiaron. '
        'Realiza nuevamente la revisión.',
      );
    }

    // Primero categorias.

    for (final categoria in actual.categorias) {
      await CatalogoFirebase.agregarCategoria(
        torneo: texto(categoria['torneo']),
        categoria: texto(categoria['categoria']),
        idExistente: texto(categoria['id']),
        creadaEnExistente: texto(categoria['creadaEn']),
      );
    }

    // Despues equipos y jugadores.

    for (final equipo in actual.equipos) {
      await EquiposFirebase.agregarEquipo(
        nombre: texto(equipo['nombre']),
        torneo: texto(equipo['torneo']),
        categoria: texto(equipo['categoria']),
        categoriaId: texto(equipo['categoriaId']),
        idExistente: texto(equipo['id']),
        jugadores: (equipo['jugadores'] as List)
            .map((j) => Map<String, dynamic>.from(j as Map))
            .toList(),
      );
    }
  }
}

// ==============================================
// PANTALLA DE MIGRACION
// ==============================================

class PantallaMigracionArena extends StatefulWidget {
  final RolArena rol;

  const PantallaMigracionArena({super.key, required this.rol});

  @override
  State<PantallaMigracionArena> createState() => _PantallaMigracionArenaState();
}

class _PantallaMigracionArenaState extends State<PantallaMigracionArena> {
  bool procesando = false;

  String mensaje = 'Realiza primero la revisión.';

  PlanMigracionArena? plan;

  Future<void> revisar() async {
    setState(() {
      procesando = true;
      plan = null;
    });

    try {
      final resultado = await MigracionCatalogoArena.revisar();

      if (!mounted) return;

      setState(() {
        plan = resultado;
        mensaje = resultado.resumen;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        mensaje = 'REVISIÓN RECHAZADA:\n$e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  Future<void> migrar() async {
    final aprobado = plan;

    if (procesando || aprobado == null) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: const Text('Confirmar migración'),
        content: Text(
          'Se registrarán '
          '${aprobado.categorias.length} categorías y '
          '${aprobado.equipos.length} equipos en Firebase.\n\n'
          'Los datos locales no serán eliminados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogo, false),
            child: const Text('CANCELAR'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogo, true),
            child: const Text('MIGRAR'),
          ),
        ],
      ),
    );

    if (confirmar != true || !mounted) return;

    setState(() {
      procesando = true;
      plan = null;
    });

    try {
      await MigracionCatalogoArena.migrar(aprobado);

      final comprobacion = await MigracionCatalogoArena.revisar();

      if (!mounted) return;

      setState(() {
        plan = comprobacion;

        final completo =
            comprobacion.categorias.isEmpty && comprobacion.equipos.isEmpty;

        mensaje = completo
            ? 'MIGRACIÓN CORRECTA\n\n'
                  '${comprobacion.resumen}'
            : 'QUEDAN REGISTROS PENDIENTES\n\n'
                  '${comprobacion.resumen}';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        mensaje =
            'MIGRACIÓN INTERRUMPIDA:\n$e\n\n'
            'Realiza nuevamente la revisión. '
            'Los registros ya guardados se conservarán.';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = widget.rol == RolArena.administrador;

    final hayPendientes =
        plan != null &&
        (plan!.categorias.isNotEmpty || plan!.equipos.isNotEmpty);

    return Scaffold(
      backgroundColor: const Color(0xFF24191B),

      appBar: AppBar(
        title: const Text('MIGRACIÓN ARENA'),
        backgroundColor: const Color(0xFF1B0505),
        foregroundColor: Colors.white,
      ),

      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 750),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Icon(
                Icons.cloud_upload_outlined,
                size: 65,
                color: Color(0xFFFFD36B),
              ),

              const SizedBox(height: 20),

              const Text(
                'ARENA MOUSTACHE',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFFFD36B),
                ),
              ),

              const SizedBox(height: 25),

              if (admin) ...[
                ElevatedButton(
                  onPressed: procesando ? null : revisar,
                  child: const Text('REVISAR DATOS LOCALES'),
                ),

                ElevatedButton(
                  onPressed: procesando || !hayPendientes ? null : migrar,
                  child: const Text('MIGRAR A FIREBASE'),
                ),
              ],

              if (!admin)
                const Text(
                  'ACCESO EXCLUSIVO DEL ADMINISTRADOR',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFFFD36B)),
                ),

              const SizedBox(height: 20),

              if (procesando) const Center(child: CircularProgressIndicator()),

              const SizedBox(height: 15),

              SelectableText(
                mensaje,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
