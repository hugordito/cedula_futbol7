import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'ambiente_resultados_firebase.dart';
import 'catalogo_firebase.dart';
import 'equipos_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'indice_encuentros_firebase.dart';
import 'motor_tablas.dart';
import 'control_disciplinario.dart';
import 'permisos_arena.dart';

class ResultadoConsultaFirebase {
  final List<PartidoTabla> partidos;
  final List<FilaTabla> posiciones;
  final ResultadoGoleo goleo;
  final int defaults;
  final int posiblesDuplicados;
  final int temporada;
  final int versionEstado;
  final String claveCategoria;

  const ResultadoConsultaFirebase({
    required this.partidos,
    required this.posiciones,
    required this.goleo,
    required this.defaults,
    required this.posiblesDuplicados,
    required this.temporada,
    required this.versionEstado,
    required this.claveCategoria,
  });

  Map<String, dynamic> resumen() => {
    'partidos': partidos.length,
    'idsPartidos': partidos.map((p) => p.id).toList(),
    'defaults': defaults,
    'posiblesDuplicados': posiblesDuplicados,
    'posiciones': posiciones.map((f) => f.toJson()).toList(),
    'goleo': goleo.filas.take(5).map((f) => f.toJson()).toList(),
    'partidosSinDetalle': goleo.partidosSinDetalle,
  };
}

class ResultadosFirebase {
  static Future<ResultadoConsultaFirebase> consultar({
    required String torneo,
    required String categoria,
    String? categoriaArchivadaId,
  }) async {
    await PermisosArena.exigirAdministrador();
    final clave = EstadoDisciplinaFirebase.clave(torneo, categoria);
    final ref = EstadoDisciplinaFirebase.referencia(clave);
    final inicio = (await ref.get(const GetOptions(source: Source.server)))
        .data();
    EstadoDisciplinaFirebase.decodificar(inicio, clave);
    final temporada = inicio!['temporada'] as int;
    final version = inicio['version'] as int;
    final refCategoria = FirebaseFirestore.instance
        .collection('categorias')
        .doc(clave);
    final datosCategoria = (await refCategoria.get(
      const GetOptions(source: Source.server),
    )).data();
    if (datosCategoria == null ||
        (categoriaArchivadaId == null
            ? datosCategoria['archivada'] == true
            : datosCategoria['archivada'] != true ||
                  datosCategoria['id'] != categoriaArchivadaId)) {
      throw const FormatException('La categoría cambió o no está disponible.');
    }
    final List<Map<String, dynamic>> equipos;
    if (categoriaArchivadaId != null) {
      final consultaEquipos = await FirebaseFirestore.instance
          .collection('equipos')
          .where('claveCategoria', isEqualTo: clave)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      equipos = consultaEquipos.docs
          .where((d) => d.data()['categoriaId'] == categoriaArchivadaId)
          .map((d) => EquiposFirebase.formatoEquipo(d.data()))
          .toList();
    } else {
      equipos = await EquiposFirebase.cargarEquipos(
        torneo: torneo,
        categoria: categoria,
      );
    }
    Query<Map<String, dynamic>> query = FirebaseFirestore.instance
        .collection(AmbienteResultadosFirebase.cedulas)
        .where('claveCategoria', isEqualTo: clave);
    // Los documentos anteriores sin campo temporada pertenecen a la 1.
    if (AmbienteResultadosFirebase.produccion || temporada > 1) {
      query = query.where('temporada', isEqualTo: temporada);
    }
    final consulta = await query
        .limit(IndiceEncuentrosFirebase.limite + 1)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 30));
    if (consulta.docs.length > IndiceEncuentrosFirebase.limite) {
      throw const FormatException(
        'Se excedió el límite de ${IndiceEncuentrosFirebase.limite} partidos por temporada. Contacta al administrador.',
      );
    }
    final partidos = <PartidoTabla>[];
    final ids = <String>{};
    final encuentros = <String>{};
    var defaults = 0;
    var duplicados = 0;
    for (final doc in consulta.docs) {
      final d = doc.data();
      if ((d['temporada'] ?? 1) != temporada) continue;
      final c = Map<String, dynamic>.from(
        jsonDecode(d['datos'] as String) as Map,
      );
      if (c['id'] != doc.id ||
          d['id'] != doc.id ||
          (c['temporada'] ?? 1) != temporada ||
          !ids.add(doc.id)) {
        throw const FormatException('Identidad del resultado inconsistente.');
      }
      final p = PartidoTabla.desdeCedula(c).conGoleoIndividual(c);
      if (CatalogoFirebase.claveCategoria(p.torneo, p.categoria) != clave ||
          p.localId != d['localId'] ||
          p.visitanteId != d['visitanteId']) {
        throw const FormatException(
          'Clasificación del resultado inconsistente.',
        );
      }
      ControlDisciplinario.validarTarjetas(
        (c['eventos'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
      );
      final pareja = [p.localId, p.visitanteId]..sort();
      final encuentro = jsonEncode([
        CatalogoFirebase.normalizar(p.fecha),
        CatalogoFirebase.normalizar(p.jornada),
        pareja,
      ]);
      if (!encuentros.add(encuentro)) duplicados++;
      if (p.porDefault) defaults++;
      partidos.add(p);
    }
    final posiciones = MotorTablas.calcular(
      torneo: torneo,
      categoria: categoria,
      equipos: equipos,
      partidos: partidos,
    );
    final goleo = MotorGoleo.calcular(
      torneo: torneo,
      categoria: categoria,
      equipos: equipos,
      partidos: partidos,
    );
    final fin = (await ref.get(const GetOptions(source: Source.server))).data();
    final categoriaFin = (await refCategoria.get(
      const GetOptions(source: Source.server),
    )).data();
    if (fin == null ||
        fin['version'] != version ||
        fin['temporada'] != temporada ||
        categoriaFin == null ||
        categoriaFin['id'] != datosCategoria['id'] ||
        categoriaFin['archivada'] != datosCategoria['archivada']) {
      throw const FormatException(
        'Cambió el estado durante la consulta. Actualiza los resultados.',
      );
    }
    await PermisosArena.exigirAdministrador();
    return ResultadoConsultaFirebase(
      partidos: partidos,
      posiciones: posiciones,
      goleo: goleo,
      defaults: defaults,
      posiblesDuplicados: duplicados,
      temporada: temporada,
      versionEstado: version,
      claveCategoria: clave,
    );
  }
}
