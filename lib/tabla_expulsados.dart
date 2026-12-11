import 'package:material_ui/material_ui.dart';

import 'arena_estilo.dart';
import 'almacen_tablas.dart';
import 'exportar_tabla_png.dart';
import 'motor_expulsiones.dart';
import 'motor_tablas.dart';
import 'permisos_arena.dart';

// ================================================
// TABLA DE EXPULSIONES Y SUSPENSIONES
// ARENA MOUSTACHE
// ================================================

class TablaExpulsados extends StatefulWidget {
  final String torneo;
  final String categoria;

  const TablaExpulsados({
    super.key,
    required this.torneo,
    required this.categoria,
  });

  @override
  State<TablaExpulsados> createState() => _TablaExpulsadosState();
}

class _TablaExpulsadosState extends State<TablaExpulsados> {
  static const Color dorado = Color(0xFFE8BD62);
  static const Color rojo = Color(0xFFFF9B91);
  static const Color verde = Color(0xFF7FD8A1);

  List<SancionArena> sanciones = [];

  bool cargando = true;
  bool procesando = false;

  String? error;
  String? jornadaSeleccionada;

  @override
  void initState() {
    super.initState();
    cargarSanciones();
  }

  // ================================================
  // CARGAR SANCIONES OFICIALES
  // ================================================

  Future<void> cargarSanciones() async {
    if (!mounted) return;

    setState(() {
      cargando = true;
      error = null;
    });

    try {
      final resultado = await AlmacenTablas.cargarSanciones(
        torneo: widget.torneo,
        categoria: widget.categoria,
      );

      if (!mounted) return;

      resultado.sort((a, b) {
        final jornada = compararJornadas(
          a.expulsion.jornada,
          b.expulsion.jornada,
        );

        if (jornada != 0) return jornada;

        final nombre = MotorTablas.normalizar(a.expulsion.nombre)
            .compareTo(MotorTablas.normalizar(b.expulsion.nombre));

        if (nombre != 0) return nombre;

        final equipo = MotorTablas.normalizar(a.expulsion.equipo)
            .compareTo(MotorTablas.normalizar(b.expulsion.equipo));

        if (equipo != 0) return equipo;

        return a.id.compareTo(b.id);
      });

      setState(() {
        // Mostrar únicamente sanciones activas.
        //
        // Las sanciones cumplidas permanecen
        // almacenadas, pero no aparecen en la
        // pantalla ni en las exportaciones.

        sanciones = resultado.where((s) => !s.cumplida).toList();

        cargando = false;

        if (jornadaSeleccionada != null &&
            !jornadas.contains(jornadaSeleccionada)) {
          jornadaSeleccionada = null;
        }
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        sanciones = [];
        cargando = false;
        error = 'No se pudieron cargar las sanciones: $e';
      });

      if (e is FormatException && e.message == PermisosArena.mensaje) {
        await PermisosArena.aviso(context);

        if (mounted) {
          Navigator.of(context).maybePop();
        }
      }
    }
  }

  // ================================================
  // FILTRO POR JORNADA
  // ================================================

  int compararJornadas(String a, String b) {
    if (a.isEmpty && b.isNotEmpty) return 1;
    if (b.isEmpty && a.isNotEmpty) return -1;

    final numeroA = int.tryParse(a);
    final numeroB = int.tryParse(b);

    if (numeroA != null && numeroB != null) {
      final comparacion = numeroA.compareTo(numeroB);

      if (comparacion != 0) return comparacion;
    }

    if (numeroA != null && numeroB == null) return -1;
    if (numeroA == null && numeroB != null) return 1;

    return MotorTablas.normalizar(a).compareTo(MotorTablas.normalizar(b));
  }

  List<String> get jornadas {
    return sanciones.map((s) => s.expulsion.jornada).toSet().toList()
      ..sort(compararJornadas);
  }

  List<SancionArena> get filas {
    if (jornadaSeleccionada == null) {
      return List<SancionArena>.of(sanciones);
    }

    return sanciones
        .where((s) => s.expulsion.jornada == jornadaSeleccionada)
        .toList();
  }

  void mensaje(String texto) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: ArenaColores.negro, content: Text(texto)),
    );
  }

  // ================================================
  // EXPORTAR EXPULSADOS A PNG E IMPRIMIR
  // ================================================

  Future<void> exportarExpulsados() async {
    if (!mounted || cargando || procesando || error != null) {
      return;
    }

    setState(() => procesando = true);

    try {
      await PermisosArena.exigirAdministrador();

      if (!mounted) return;

      // Utilizar únicamente las sanciones visibles
      // y respetar el filtro de jornada seleccionado.

      final datos = List<SancionArena>.unmodifiable(filas);

      final jornada = jornadaSeleccionada;

      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ExportarTablaPng.expulsados(
            torneo: widget.torneo,
            categoria: widget.categoria,
            sanciones: datos,
            jornadaExpulsados: jornada,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      if (e is FormatException && e.message == PermisosArena.mensaje) {
        await PermisosArena.aviso(context);
      } else {
        mensaje('No se pudo exportar: $e');
      }
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  // ================================================
  // COLORES DEL ESTADO DISCIPLINARIO
  // ================================================

  Color colorEstado(SancionArena sancion) {
    if (sancion.pendienteAsignacion) return dorado;
    if (sancion.cumplida) return verde;

    return rojo;
  }

  // ================================================
  // BOTONES CORPORATIVOS
  // ================================================

  Widget botonMetalico({
    required String texto,
    required IconData icono,
    required VoidCallback? onPressed,
    Color acento = dorado,
  }) {
    return SizedBox(
      height: 48,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: ArenaColores.negro,
          foregroundColor: acento,
          disabledBackgroundColor: const Color(0xFF625858),
          disabledForegroundColor: Colors.white54,
          elevation: 4,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: acento, width: 1.3),
          ),
        ),
        icon: Icon(icono, size: 19),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            texto,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
    );
  }

  // ================================================
  // ASIGNAR SUSPENSIÓN
  // ================================================

  Future<void> asignarSuspension(SancionArena sancion) async {
    if (!mounted || cargando || procesando || !sancion.pendienteAsignacion) {
      return;
    }

    setState(() => procesando = true);

    try {
      await PermisosArena.exigirAdministrador();

      if (!mounted) return;

      final cantidad = await dialogoSuspension(sancion);

      if (!mounted || cantidad == null) return;

      await AlmacenTablas.asignarSuspension(
        sancionId: sancion.id,
        partidos: cantidad,
        temporadaEsperada: sancion.expulsion.temporada,
      );

      if (!mounted) return;

      await cargarSanciones();

      if (!mounted) return;

      mensaje(
        'Suspensión asignada correctamente: '
        '$cantidad ${cantidad == 1 ? 'partido' : 'partidos'}.',
      );
    } catch (e) {
      if (!mounted) return;

      if (e is FormatException && e.message == PermisosArena.mensaje) {
        await PermisosArena.aviso(context);
      } else {
        mensaje('No se pudo asignar la suspensión: $e');
      }
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  // ================================================
  // DIÁLOGO DE ASIGNACIÓN
  // ================================================

  Future<int?> dialogoSuspension(SancionArena sancion) {
    final form = GlobalKey<FormState>();
    final expulsion = sancion.expulsion;

    String cantidadTexto = '';

    return showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (dialogo) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: dorado, width: 1.5),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF5C141B), Color(0xFF150B10)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.gavel, color: dorado, size: 42),

                  const SizedBox(height: 10),

                  const ArenaTextoMetalico(
                    texto: 'ASIGNAR SUSPENSIÓN',
                    tamano: 23,
                    dorado: true,
                  ),

                  const SizedBox(height: 18),

                  Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: const Color(0xFF181519),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF806747)),
                    ),
                    child: Column(
                      children: [
                        Text(
                          expulsion.nombre.toUpperCase(),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 19,
                          ),
                        ),

                        const SizedBox(height: 6),

                        Text(
                          '${expulsion.equipo.toUpperCase()}'
                          ' · #${expulsion.numero}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: dorado,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Text(
                          expulsion.motivo,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: rojo,
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),

                        const SizedBox(height: 8),

                        Text(
                          'Jornada: '
                          '${expulsion.jornada.isEmpty ? 'SIN JORNADA' : expulsion.jornada}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),

                        if (expulsion.causas.isNotEmpty) ...[
                          const SizedBox(height: 10),

                          const Divider(color: dorado),

                          const Text(
                            'CAUSA DE EXPULSIÓN',
                            style: TextStyle(
                              color: dorado,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),

                          const SizedBox(height: 6),

                          Text(
                            expulsion.causas.join('\n'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  const Text(
                    'PARTIDOS DE SUSPENSIÓN',
                    style: TextStyle(
                      color: dorado,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),

                  const SizedBox(height: 10),

                  TextFormField(
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    cursorColor: dorado,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                    ),
                    decoration: InputDecoration(
                      hintText: '0',
                      hintStyle: const TextStyle(color: Colors.white38),
                      filled: true,
                      fillColor: const Color(0xFF171316),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: dorado),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: dorado, width: 2),
                      ),
                      errorStyle: const TextStyle(color: rojo),
                    ),
                    onChanged: (valor) {
                      cantidadTexto = valor.trim();
                    },
                    validator: (valor) {
                      final cantidad = int.tryParse(valor?.trim() ?? '');

                      if (cantidad == null || cantidad < 1) {
                        return 'Introduce al menos un partido.';
                      }

                      return null;
                    },
                  ),

                  const SizedBox(height: 16),

                  const Text(
                    'La cantidad asignada será definitiva. '
                    'Los partidos normales y por default '
                    'descontarán automáticamente la suspensión.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),

                  const SizedBox(height: 22),

                  Row(
                    children: [
                      Expanded(
                        child: botonMetalico(
                          texto: 'CANCELAR',
                          icono: Icons.close,
                          acento: ArenaColores.plateado,
                          onPressed: () {
                            Navigator.pop(dialogo);
                          },
                        ),
                      ),

                      const SizedBox(width: 10),

                      Expanded(
                        child: botonMetalico(
                          texto: 'CONFIRMAR',
                          icono: Icons.check,
                          onPressed: () {
                            if (!(form.currentState?.validate() ?? false)) {
                              return;
                            }

                            Navigator.pop(dialogo, int.parse(cantidadTexto));
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ================================================
  // CONSULTAR DETALLE DE UNA EXPULSIÓN
  // ================================================

  Future<void> verDetalle(SancionArena sancion) async {
    final e = sancion.expulsion;

    await showDialog<void>(
      context: context,
      builder: (dialogo) => Dialog(
        backgroundColor: const Color(0xFF21161A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: dorado, width: 1.5),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ArenaTextoMetalico(
                  texto: 'DETALLE DISCIPLINARIO',
                  tamano: 22,
                  dorado: true,
                ),

                const SizedBox(height: 20),

                Text(
                  e.nombre.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),

                const SizedBox(height: 16),

                datoDetalle('Equipo', e.equipo),

                datoDetalle('Número', '${e.numero}'),

                datoDetalle('Torneo', e.torneo),

                datoDetalle('Categoría', e.categoria),

                datoDetalle('Fecha', e.fecha),

                datoDetalle(
                  'Jornada',
                  e.jornada.isEmpty ? 'SIN JORNADA' : e.jornada,
                ),

                datoDetalle('Expulsión', e.motivo),

                datoDetalle('Amarillas', '${e.amarillas}'),

                datoDetalle('Rojas', '${e.rojas}'),

                datoDetalle(
                  'Causa',
                  e.causas.isEmpty ? 'Sin información' : e.causas.join('\n'),
                ),

                const Divider(color: dorado),

                datoDetalle('Asignados', '${sancion.partidosAsignados ?? '—'}'),

                datoDetalle('Cumplidos', '${sancion.partidosCumplidos.length}'),

                datoDetalle(
                  'Pendientes',
                  '${sancion.partidosPendientes ?? '—'}',
                ),

                const SizedBox(height: 12),

                Text(
                  sancion.estado,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorEstado(sancion),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),

                const SizedBox(height: 20),

                botonMetalico(
                  texto: 'CERRAR',
                  icono: Icons.close,
                  onPressed: () => Navigator.pop(dialogo),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget datoDetalle(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              etiqueta,
              style: const TextStyle(
                color: dorado,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            flex: 2,
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  // ================================================
  // ENCABEZADO CON LOGOTIPOS ORIGINALES
  // ================================================

  Widget encabezado() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: dorado, width: 1.5),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4B1416), Color(0xFF100D10)],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Image.asset(
              'assets/ui/logo_arena.png',
              height: 92,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),

          const SizedBox(width: 8),

          const Expanded(
            flex: 4,
            child: Column(
              children: [
                ArenaTextoMetalico(
                  texto: 'EXPULSIONES Y SUSPENSIONES',
                  tamano: 23,
                  dorado: true,
                ),

                SizedBox(height: 8),

                ArenaTextoMetalico(
                  texto: 'ARENA MOUSTACHE',
                  tamano: 13,
                  dorado: false,
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          Expanded(
            child: Image.asset(
              'assets/ui/logo_arbitros.png',
              height: 92,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
        ],
      ),
    );
  }

  // ================================================
  // TORNEO Y CATEGORÍA
  // ================================================

  Widget datoClasificacion(String etiqueta, String valor) {
    return Expanded(
      child: Column(
        children: [
          Text(
            etiqueta,
            style: const TextStyle(
              color: dorado,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            valor.toUpperCase(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget clasificacion() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dorado),
        color: const Color(0xFF21161A),
      ),
      child: Row(
        children: [
          datoClasificacion('TORNEO', widget.torneo),

          const SizedBox(width: 10),

          datoClasificacion('CATEGORÍA', widget.categoria),
        ],
      ),
    );
  }

  // ================================================
  // RESUMEN DISCIPLINARIO
  // ================================================

  Widget indicador(String titulo, int cantidad, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF18191D),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF806747)),
        ),
        child: Column(
          children: [
            Text(
              '$cantidad',
              style: TextStyle(
                color: color,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),

            const SizedBox(height: 5),

            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                titulo,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget resumen() {
    final jugadoresBloqueados = sanciones
        .where((s) => s.bloqueado)
        .map((s) => s.expulsion.jugadorId)
        .toSet()
        .length;

    // Contabilizar únicamente las expulsiones
    // que todavía necesitan una resolución.

    final pendientesAsignacion = sanciones
        .where((s) => s.pendienteAsignacion)
        .length;

    return Row(
      children: [
        indicador('EXPULSIONES', sanciones.length, dorado),

        const SizedBox(width: 8),

        indicador('BLOQUEADOS', jugadoresBloqueados, rojo),

        const SizedBox(width: 8),

        indicador('SIN ASIGNAR', pendientesAsignacion, dorado),
      ],
    );
  }

  // ================================================
  // SELECTOR DE JORNADA
  // ================================================

  Widget filtroJornada() {
    final opciones = jornadas;

    final seleccionado = jornadaSeleccionada == null
        ? 0
        : opciones.indexOf(jornadaSeleccionada!) + 1;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF21161A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dorado),
      ),
      child: Row(
        children: [
          const Icon(Icons.filter_list, color: dorado),

          const SizedBox(width: 10),

          const Text(
            'JORNADA',
            style: TextStyle(
              color: dorado,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: seleccionado,
                isExpanded: true,
                dropdownColor: const Color(0xFF21161A),
                iconEnabledColor: dorado,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
                items: [
                  const DropdownMenuItem<int>(value: 0, child: Text('TODAS')),

                  for (var i = 0; i < opciones.length; i++)
                    DropdownMenuItem<int>(
                      value: i + 1,
                      child: Text(
                        opciones[i].isEmpty
                            ? 'SIN JORNADA'
                            : opciones[i].toUpperCase(),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: procesando
                    ? null
                    : (valor) {
                        if (valor == null) return;

                        setState(() {
                          jornadaSeleccionada = valor == 0
                              ? null
                              : opciones[valor - 1];
                        });
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ================================================
  // CELDAS DE LA TABLA
  // ================================================

  Widget celda(
    String texto, {
    Color color = Colors.white,
    bool negrita = false,
    bool izquierda = false,
    double tamano = 13,
  }) {
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      alignment: izquierda ? Alignment.centerLeft : Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Text(
        texto,
        textAlign: izquierda ? TextAlign.left : TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: tamano,
          fontWeight: negrita ? FontWeight.w900 : FontWeight.w600,
        ),
      ),
    );
  }

  // ================================================
  // ACCIONES DISCIPLINARIAS
  // ================================================

  Widget acciones(SancionArena sancion) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Consultar detalle',
            onPressed: procesando ? null : () => verDetalle(sancion),
            icon: const Icon(Icons.visibility, color: dorado, size: 21),
          ),

          const SizedBox(width: 4),

          Expanded(
            child: sancion.pendienteAsignacion
                ? botonMetalico(
                    texto: 'ASIGNAR',
                    icono: Icons.gavel,
                    onPressed: procesando
                        ? null
                        : () => asignarSuspension(sancion),
                  )
                : Text(
                    sancion.cumplida ? 'FINALIZADA' : 'ASIGNADA',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: colorEstado(sancion),
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ================================================
  // TABLA DE EXPULSADOS
  // ================================================

  Widget tabla() {
    final visibles = filas;

    if (visibles.isEmpty) {
      return ArenaPanel(
        child: Column(
          children: [
            const Icon(
              Icons.verified_outlined,
              color: ArenaColores.rojo,
              size: 46,
            ),

            const SizedBox(height: 12),

            Text(
              sanciones.isEmpty
                  ? 'No hay suspensiones activas '
                        'en la temporada actual.'
                  : 'No hay suspensiones activas '
                        'en la jornada seleccionada.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: ArenaColores.negro,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dorado, width: 1.4),
        color: const Color(0xFF18191D),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: 1370,
          child: Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            columnWidths: const {
              0: FixedColumnWidth(85),
              1: FixedColumnWidth(220),
              2: FixedColumnWidth(180),
              3: FixedColumnWidth(155),
              4: FixedColumnWidth(110),
              5: FixedColumnWidth(110),
              6: FixedColumnWidth(110),
              7: FixedColumnWidth(185),
              8: FixedColumnWidth(215),
            },
            border: const TableBorder(
              horizontalInside: BorderSide(
                color: Color(0xFF3C3838),
                width: 0.7,
              ),
              verticalInside: BorderSide(color: Color(0xFF3C3838), width: 0.7),
            ),
            children: [
              TableRow(
                decoration: const BoxDecoration(color: Color(0xFF101012)),
                children: [
                  for (final titulo in [
                    'JORNADA',
                    'NOMBRE',
                    'EQUIPO',
                    'EXPULSIÓN',
                    'ASIGNADOS',
                    'CUMPLIDOS',
                    'PENDIENTES',
                    'ESTADO',
                    'ACCIONES',
                  ])
                    celda(titulo, color: dorado, negrita: true, tamano: 12),
                ],
              ),

              for (var i = 0; i < visibles.length; i++)
                TableRow(
                  decoration: BoxDecoration(
                    color: i.isEven
                        ? const Color(0xFF18191D)
                        : const Color(0xFF202126),
                  ),
                  children: [
                    celda(
                      visibles[i].expulsion.jornada.isEmpty
                          ? '—'
                          : visibles[i].expulsion.jornada,
                    ),

                    celda(
                      visibles[i].expulsion.nombre.toUpperCase(),
                      negrita: true,
                      izquierda: true,
                    ),

                    celda(
                      visibles[i].expulsion.equipo.toUpperCase(),
                      izquierda: true,
                    ),

                    celda(
                      visibles[i].expulsion.motivo,
                      color: rojo,
                      negrita: true,
                    ),

                    celda('${visibles[i].partidosAsignados ?? '—'}'),

                    celda(
                      '${visibles[i].partidosCumplidos.length}',
                      color: verde,
                      negrita: true,
                    ),

                    celda(
                      '${visibles[i].partidosPendientes ?? '—'}',
                      color: colorEstado(visibles[i]),
                      negrita: true,
                    ),

                    celda(
                      visibles[i].estado,
                      color: colorEstado(visibles[i]),
                      negrita: true,
                      tamano: 12,
                    ),

                    acciones(visibles[i]),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ================================================
  // CONTENIDO PRINCIPAL
  // ================================================

  Widget contenido() {
    if (cargando) {
      return const Center(child: CircularProgressIndicator(color: dorado));
    }

    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ArenaPanel(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: ArenaColores.rojo,
                  size: 45,
                ),

                const SizedBox(height: 12),

                Text(error!, textAlign: TextAlign.center),

                const SizedBox(height: 16),

                botonMetalico(
                  texto: 'REINTENTAR',
                  icono: Icons.refresh,
                  onPressed: procesando ? null : cargarSanciones,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1450),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              encabezado(),

              const SizedBox(height: 12),

              clasificacion(),

              const SizedBox(height: 12),

              resumen(),

              const SizedBox(height: 16),

              filtroJornada(),

              const SizedBox(height: 16),

              tabla(),

              const SizedBox(height: 10),

              const Text(
                'REGISTRO DISCIPLINARIO OFICIAL '
                '· TEMPORADA ACTUAL',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                ),
              ),

              const SizedBox(height: 16),

              Container(
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: const Color(0xFF21161A),
                  border: Border.all(color: const Color(0xFF806747)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'REGLAS DISCIPLINARIAS',
                      style: TextStyle(
                        color: dorado,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),

                    SizedBox(height: 10),

                    Text(
                      '• Una roja directa o doble amarilla '
                      'genera una expulsión.\n'
                      '• El administrador asigna la duración '
                      'de la suspensión.\n'
                      '• Los partidos por default también '
                      'cuentan para cumplir la suspensión.\n'
                      '• El jugador permanece bloqueado '
                      'hasta cumplir su sanción.\n'
                      '• Las sanciones cumplidas dejan de '
                      'aparecer en esta tabla.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // ==================================
              // EXPORTAR PNG E IMPRIMIR
              // ==================================
              botonMetalico(
                texto: 'EXPORTAR TABLA PNG',
                icono: Icons.image_outlined,
                onPressed: procesando ? null : exportarExpulsados,
              ),

              const SizedBox(height: 12),

              // ==================================
              // ACTUALIZAR SANCIONES
              // ==================================
              botonMetalico(
                texto: procesando ? 'PROCESANDO...' : 'ACTUALIZAR SANCIONES',
                icono: Icons.refresh,
                onPressed: procesando ? null : cargarSanciones,
              ),

              const SizedBox(height: 12),

              // ==================================
              // REGRESAR AL SELECTOR
              // ==================================
              botonMetalico(
                texto: 'CAMBIAR TORNEO O CATEGORÍA',
                icono: Icons.arrow_back,
                acento: ArenaColores.plateado,
                onPressed: procesando ? null : () => Navigator.pop(context),
              ),

              const SizedBox(height: 15),
            ],
          ),
        ),
      ),
    );
  }

  // ================================================
  // PANTALLA PRINCIPAL
  // ================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'EXPULSADOS'),
      body: ArenaFondo(child: contenido()),
    );
  }
}
