import 'catalogo_firebase.dart';

// El entorno se selecciona en la compilación. Las reglas del proyecto
// son las que autorizan el acceso a los documentos.
class AmbienteResultadosFirebase {
  static const produccion = bool.fromEnvironment('ARENA_PRODUCCION');
  static const piloto = !produccion && bool.fromEnvironment('ARENA_PILOTO');
  static const cedulas = produccion
      ? 'cedulas'
      : piloto
      ? 'cedulas_piloto'
      : 'cedulas_prueba';
  static const firmas = produccion
      ? 'firmas_cedulas'
      : piloto
      ? 'firmas_cedulas_piloto'
      : 'firmas_cedulas_prueba';
  static const asignaciones = produccion
      ? 'asignaciones_sancion'
      : piloto
      ? 'asignaciones_sancion_piloto'
      : 'asignaciones_sancion_prueba';
  static const estado = produccion
      ? 'estado_disciplina'
      : piloto
      ? 'estado_disciplina_piloto'
      : 'estado_disciplina_prueba';
  static const archivos = produccion
      ? 'temporadas_archivadas'
      : piloto
      ? 'temporadas_archivadas_piloto'
      : 'temporadas_archivadas_prueba';
  static const indices = produccion
      ? 'indices_encuentros'
      : piloto
      ? 'indices_encuentros_piloto'
      : 'indices_encuentros_prueba';
  static const seleccion = produccion
      ? 'partido_equipos_firebase_oficial'
      : piloto
      ? 'partido_equipos_firebase_piloto'
      : 'partido_equipos_firebase_prueba';

  static bool admiteTorneo(String torneo) {
    final nombre = CatalogoFirebase.normalizar(torneo);
    return nombre.isNotEmpty &&
        (produccion ||
            piloto ||
            const {'integracion', 'torneo integracion'}.contains(nombre));
  }
}
