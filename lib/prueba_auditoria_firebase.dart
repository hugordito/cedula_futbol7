import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'ambiente_resultados_firebase.dart';
import 'arena_estilo.dart';
import 'catalogo_firebase.dart';
import 'control_disciplinario.dart';
import 'disciplina_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'firebase_options.dart';
import 'indice_encuentros_firebase.dart';
import 'inicio_sesion.dart';
import 'modo_catalogo_firebase.dart';
import 'motor_expulsiones.dart';
import 'motor_tablas.dart';
import 'permisos_arena.dart';
import 'selector_torneo_categoria.dart';

// Auditoría de lectura: no modifica ni repara documentos.
class AuditoriaFirebase {
  static Map<String, dynamic> _mapa(dynamic v) =>
      Map<String, dynamic>.from(v as Map);

  static dynamic _ordenar(dynamic v) {
    if (v is Map) {
      final m = _mapa(v);
      final claves = m.keys.toList()..sort();
      return {for (final k in claves) k: _ordenar(m[k])};
    }
    if (v is List) return v.map(_ordenar).toList();
    return v;
  }

  static String _canonico(dynamic v) => jsonEncode(_ordenar(v));

  static Map<String, dynamic> _sanciones(List<SancionArena> lista) => {
    for (final s in lista) s.id: s.toJson(),
  };

  static Future<String> revisar({
    required String torneo,
    required String categoria,
  }) async {
    if (!AmbienteResultadosFirebase.piloto) {
      throw const FormatException('Ejecuta únicamente en el piloto.');
    }
    await PermisosArena.exigirAdministrador();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw const FormatException('Inicia sesión.');
    final db = FirebaseFirestore.instance;
    const opciones = GetOptions(source: Source.server);
    const espera = Duration(seconds: 30);
    final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
    final refEstado = EstadoDisciplinaFirebase.referencia(clave);
    final inicio = (await refEstado.get(opciones).timeout(espera)).data();
    final sancionesGuardadas = EstadoDisciplinaFirebase.decodificar(
      inicio,
      clave,
    );
    final temporada = inicio!['temporada'] as int;
    final version = inicio['version'] as int;
    final refIndice = IndiceEncuentrosFirebase.referencia(clave, temporada);
    final indice = (await refIndice.get(opciones).timeout(espera)).data();
    final encuentrosGuardados = IndiceEncuentrosFirebase.leer(
      indice,
      clave,
      temporada,
    );
    final partidos = await db
        .collection(AmbienteResultadosFirebase.cedulas)
        .where('claveCategoria', isEqualTo: clave)
        .where('temporada', isEqualTo: temporada)
        .limit(IndiceEncuentrosFirebase.limite + 1)
        .get(opciones)
        .timeout(espera);
    final asignaciones = await db
        .collection(AmbienteResultadosFirebase.asignaciones)
        .where('claveCategoria', isEqualTo: clave)
        .where('temporada', isEqualTo: temporada)
        .limit(EstadoDisciplinaFirebase.limiteSanciones + 1)
        .get(opciones)
        .timeout(espera);
    if (partidos.docs.length > IndiceEncuentrosFirebase.limite ||
        asignaciones.docs.length > EstadoDisciplinaFirebase.limiteSanciones) {
      throw const FormatException(
        'Se excedió el límite de auditoría. No se certificó la categoría.',
      );
    }
    final eventos = <_EventoAuditoria>[];
    final encuentros = <String, String>{};
    final problemas = <String>[];
    for (final doc in partidos.docs) {
      final d = doc.data();
      final c = _mapa(jsonDecode(d['datos'] as String));
      final p = PartidoTabla.desdeCedula(c).conGoleoIndividual(c);
      final k = IndiceEncuentrosFirebase.clavePartido(p);
      if (p.id != doc.id ||
          d['id'] != doc.id ||
          c['id'] != doc.id ||
          c['temporada'] != temporada ||
          d['temporada'] != temporada ||
          d['claveCategoria'] != clave ||
          CatalogoFirebase.claveCategoria(p.torneo, p.categoria) != clave ||
          d['torneo'] != CatalogoFirebase.normalizar(p.torneo) ||
          d['localId'] != p.localId ||
          d['visitanteId'] != p.visitanteId ||
          d['fechaClave'] != IndiceEncuentrosFirebase.datoClave(p.fecha) ||
          d['jornadaClave'] !=
              IndiceEncuentrosFirebase.datoClave(
                p.jornada,
                permitirVacio: true,
              ) ||
          d['claveEncuentro'] != k ||
          d['guardadoEn'] is! Timestamp) {
        throw FormatException('Cabecera o contenido inconsistente: ${doc.id}.');
      }
      ControlDisciplinario.validarTarjetas(
        (c['eventos'] as List).map(_mapa).toList(),
      );
      if (encuentros.containsKey(k)) {
        problemas.add('Encuentro duplicado: ${encuentros[k]} y ${doc.id}.');
      } else {
        encuentros[k] = doc.id;
      }
      eventos.add(_EventoAuditoria(d['guardadoEn'] as Timestamp, doc.id, c, p));
    }
    for (final doc in asignaciones.docs) {
      final d = doc.data();
      final n = d['partidos'];
      if (d['id'] != doc.id ||
          d['claveCategoria'] != clave ||
          d['temporada'] != temporada ||
          n is! int ||
          n < 1 ||
          n > 99 ||
          d['asignadaEn'] is! Timestamp) {
        throw FormatException('Asignación inconsistente: ${doc.id}.');
      }
      eventos.add(
        _EventoAuditoria(d['asignadaEn'] as Timestamp, doc.id, d, null),
      );
    }
    eventos.sort((a, b) => a.fecha.compareTo(b.fecha));
    for (var i = 1; i < eventos.length; i++) {
      if (eventos[i - 1].fecha.compareTo(eventos[i].fecha) == 0) {
        throw const FormatException(
          'Hay operaciones con la misma marca temporal. No se pudo determinar su orden.',
        );
      }
    }
    var reconstruidas = <SancionArena>[];
    for (final e in eventos) {
      final partido = e.partido;
      if (partido != null) {
        // Comprueba también que no participen jugadores suspendidos.
        reconstruidas = EstadoDisciplinaFirebase.registrarPartido(
          anteriores: reconstruidas,
          cedula: e.datos,
          partido: partido,
          numeroTemporada: temporada,
        );
      } else {
        final i = reconstruidas.indexWhere(
          (s) =>
              DisciplinaFirebase.claveSancion(s.expulsion) == e.id &&
              s.expulsion.partidoId == e.datos['partidoId'] &&
              s.expulsion.equipoId == e.datos['equipoId'] &&
              s.expulsion.jugadorId == e.datos['jugadorId'],
        );
        if (i < 0 || !reconstruidas[i].pendienteAsignacion) {
          throw FormatException('Asignación sin expulsión pendiente: ${e.id}.');
        }
        reconstruidas[i] = reconstruidas[i].asignar(e.datos['partidos'] as int);
      }
    }
    if (_canonico(encuentros) != _canonico(encuentrosGuardados)) {
      problemas.add('El índice de encuentros no coincide con las cédulas.');
    }
    if (_canonico(_sanciones(reconstruidas)) !=
        _canonico(_sanciones(sancionesGuardadas))) {
      problemas.add(
        'El estado disciplinario no coincide con los partidos y asignaciones.',
      );
    }
    final fin = (await refEstado.get(opciones).timeout(espera)).data();
    final indiceFin = (await refIndice.get(opciones).timeout(espera)).data();
    await PermisosArena.exigirAdministrador();
    if (FirebaseAuth.instance.currentUser?.uid != uid ||
        fin == null ||
        fin['version'] != version ||
        fin['temporada'] != temporada ||
        fin['datos'] != inicio['datos'] ||
        indiceFin == null ||
        indiceFin['versionEstado'] != indice!['versionEstado'] ||
        _canonico(indiceFin['encuentros']) != _canonico(encuentrosGuardados)) {
      throw const FormatException(
        'Cambió el estado o la sesión durante la auditoría. Repite la consulta.',
      );
    }
    return [
      problemas.isEmpty
          ? 'SIN DISCREPANCIAS EN LAS COMPROBACIONES'
          : 'DISCREPANCIAS DETECTADAS',
      'Temporada: $temporada · Versión: $version',
      'Cédulas revisadas: ${partidos.docs.length}',
      'Asignaciones revisadas: ${asignaciones.docs.length}',
      'Sanciones reconstruidas: ${reconstruidas.length}',
      'Sanciones activas: ${reconstruidas.where((s) => s.bloqueado).length}',
      'Encuentros reconstruidos: ${encuentros.length}',
      ...problemas,
      'Sin escrituras. Solo temporada actual. No acredita la veracidad de los datos originales ni sustituye la validación en servidor.',
    ].join('\n');
  }
}

class _EventoAuditoria {
  final Timestamp fecha;
  final String id;
  final Map<String, dynamic> datos;
  final PartidoTabla? partido;
  const _EventoAuditoria(this.fecha, this.id, this.datos, this.partido);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  ModoCatalogoFirebase.activo = true;
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Auditoría de resultados',
      home: ControlSesion(
        pantallaPrincipal: (rol) => _PantallaAuditoria(rol: rol),
      ),
    ),
  );
}

class _PantallaAuditoria extends StatefulWidget {
  final RolArena rol;
  const _PantallaAuditoria({required this.rol});
  @override
  State<_PantallaAuditoria> createState() => _PantallaAuditoriaState();
}

class _PantallaAuditoriaState extends State<_PantallaAuditoria> {
  final campos = <String, TextEditingController>{
    'torneo': TextEditingController(),
    'categoria': TextEditingController(),
  };
  bool ocupado = false;
  String? informe;
  String get torneo => campos['torneo']!.text.trim();
  String get categoria => campos['categoria']!.text.trim();

  Future<void> seleccionar(bool desdeCategoria) async {
    if (ocupado) return;
    await SelectorTorneoCategoria.seleccionar(
      context: context,
      campos: campos,
      desdeCategoria: desdeCategoria,
      onCamposActualizados: () {
        if (mounted) setState(() => informe = null);
      },
    );
  }

  Future<void> revisar() async {
    if (ocupado || torneo.isEmpty || categoria.isEmpty) return;
    setState(() {
      ocupado = true;
      informe = null;
    });
    try {
      final r = await AuditoriaFirebase.revisar(
        torneo: torneo,
        categoria: categoria,
      );
      if (mounted) setState(() => informe = r);
    } catch (e) {
      if (mounted) setState(() => informe = 'AUDITORÍA NO COMPLETADA\n$e');
    } finally {
      if (mounted) setState(() => ocupado = false);
    }
  }

  @override
  void dispose() {
    for (final c in campos.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const ArenaBarraSuperior(titulo: 'AUDITORÍA FIREBASE'),
    body: ArenaFondo(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 850),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const ArenaPanel(
                child: Text(
                  'PILOTO · SOLO LECTURA',
                  textAlign: TextAlign.center,
                ),
              ),
              if (widget.rol != RolArena.administrador)
                const ArenaPanel(child: Text('ACCESO RESTRINGIDO'))
              else if (!AmbienteResultadosFirebase.piloto)
                const ArenaPanel(
                  child: Text('Ejecuta con --dart-define=ARENA_PILOTO=true'),
                )
              else ...[
                ElevatedButton(
                  onPressed: ocupado ? null : () => seleccionar(false),
                  child: const Text('SELECCIONAR TORNEO'),
                ),
                ElevatedButton(
                  onPressed: ocupado ? null : () => seleccionar(true),
                  child: const Text('SELECCIONAR CATEGORÍA'),
                ),
                ArenaPanel(child: Text('$torneo / $categoria')),
                ElevatedButton(
                  onPressed: ocupado || torneo.isEmpty || categoria.isEmpty
                      ? null
                      : revisar,
                  child: const Text('COMPROBAR INTEGRIDAD'),
                ),
                if (ocupado) const Center(child: CircularProgressIndicator()),
                if (informe != null)
                  ArenaPanel(child: SelectableText(informe!)),
              ],
              TextButton(
                onPressed: ocupado
                    ? null
                    : () async {
                        await FirebaseAuth.instance.signOut();
                      },
                child: const Text(
                  'CERRAR SESIÓN',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
