import 'package:material_ui/material_ui.dart';

import 'arena_estilo.dart';
import 'motor_tablas.dart';
import 'almacen_tablas.dart';
import 'permisos_arena.dart';
import 'exportar_tabla_png.dart';

// ==============================================
// TABLA DE GOLEO INDIVIDUAL
// ARENA MOUSTACHE
// ==============================================

class TablaGoleo extends StatefulWidget {
  final String torneo;
  final String categoria;

  const TablaGoleo({super.key, required this.torneo, required this.categoria});

  @override
  State<TablaGoleo> createState() => _TablaGoleoState();
}

class _TablaGoleoState extends State<TablaGoleo> {
  static const Color dorado = Color(0xFFE8BD62);

  List<GolesJugadorPartido> filas = [];

  bool cargando = true;
  String? error;

  @override
  void initState() {
    super.initState();
    cargarGoleo();
  }

  // ==============================================
  // CONSULTAR GOLEO OFICIAL
  // ==============================================

  Future<void> cargarGoleo() async {
    if (!mounted) return;

    setState(() {
      cargando = true;
      error = null;
    });

    try {
      final resultado = await AlmacenTablas.cargarGoleo(
        torneo: widget.torneo,
        categoria: widget.categoria,
      );

      if (!mounted) return;

      setState(() {
        filas = resultado.filas;
        cargando = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        filas = [];
        cargando = false;
        error = 'No se pudo cargar el goleo: $e';
      });

      if (e is FormatException && e.message == PermisosArena.mensaje) {
        await PermisosArena.aviso(context);

        if (!mounted) return;

        Navigator.pop(context);
      }
    }
  }

  // ==============================================
  // EXPORTAR TABLA DE GOLEO
  // PNG E IMPRESIÓN
  // ==============================================

  Future<void> exportarGoleo() async {
    if (!mounted || cargando || error != null) {
      return;
    }

    try {
      await PermisosArena.exigirAdministrador();
    } catch (e) {
      if (!mounted) return;

      await PermisosArena.aviso(context);

      return;
    }

    if (!mounted || cargando || error != null) {
      return;
    }

    final goleadores = List<GolesJugadorPartido>.unmodifiable(filas);

    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ExportarTablaPng.goleo(
          torneo: widget.torneo,
          categoria: widget.categoria,
          goleadores: goleadores,
        ),
      ),
    );
  }

  // ==============================================
  // ENCABEZADO CORPORATIVO
  // ==============================================

  Widget encabezado() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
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

          const SizedBox(width: 12),

          Expanded(
            flex: 4,
            child: Column(
              children: [
                const Text(
                  'GOLEO INDIVIDUAL',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: dorado,
                    letterSpacing: 0.8,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  '(${widget.torneo.toUpperCase()} · '
                  '${widget.categoria.toUpperCase()})',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    color: dorado,
                    fontWeight: FontWeight.w900,
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'ARENA MOUSTACHE',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white70,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 12),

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

  // ==============================================
  // TÍTULO INTEGRADO A LA TABLA
  // ==============================================

  Widget tituloTabla() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF750F15), Color(0xFF29090E)],
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.emoji_events, color: dorado, size: 38),

          SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CLASIFICACIÓN DE GOLEADORES',
                  style: TextStyle(
                    color: dorado,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),

                SizedBox(height: 6),

                Text(
                  'TOP 5',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==============================================
  // COLUMNAS PROPORCIONALES
  // ==============================================

  Widget celda(
    String texto, {
    required int flex,
    Color color = Colors.white,
    bool negrita = false,
    bool izquierda = false,
  }) {
    return Expanded(
      flex: flex,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        alignment: izquierda ? Alignment.centerLeft : Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          texto,
          textAlign: izquierda ? TextAlign.left : TextAlign.center,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: negrita ? FontWeight.w900 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  // ==============================================
  // ENCABEZADO DE LAS CUATRO COLUMNAS
  // ==============================================

  Widget encabezadoColumnas() {
    return Container(
      color: const Color(0xFF101012),
      child: Row(
        children: [
          celda('POS', flex: 12, color: dorado, negrita: true),

          celda(
            'NOMBRE',
            flex: 38,
            color: dorado,
            negrita: true,
            izquierda: true,
          ),

          celda(
            'EQUIPO',
            flex: 28,
            color: dorado,
            negrita: true,
            izquierda: true,
          ),

          celda('GOLES ANOTADOS', flex: 22, color: dorado, negrita: true),
        ],
      ),
    );
  }

  // ==============================================
  // INSIGNIA METÁLICA DE POSICIÓN
  // ==============================================

  Widget insigniaPosicion(int posicion) {
    return Expanded(
      flex: 12,
      child: Center(
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFF2C0), Color(0xFFE1B85C), Color(0xFFA97B2E)],
            ),
          ),
          child: Text(
            '$posicion',
            style: const TextStyle(
              color: Colors.black,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
        ),
      ),
    );
  }

  // ==============================================
  // FILA DE CADA GOLEADOR
  // ==============================================

  Widget filaJugador(GolesJugadorPartido jugador, int indice) {
    final lider = indice == 0;
    final posicion = indice + 1;

    final fondo = indice.isEven
        ? const Color(0xFF18191D)
        : const Color(0xFF202126);

    return Container(
      decoration: BoxDecoration(
        color: lider ? null : fondo,
        gradient: lider
            ? const LinearGradient(
                colors: [
                  Color(0xFF393022),
                  Color(0xFF252226),
                  Color(0xFF18191D),
                ],
                stops: [0, 0.3, 1],
              )
            : null,
        border: Border(
          bottom: BorderSide(color: dorado.withValues(alpha: 0.20)),
        ),
      ),
      child: Stack(
        children: [
          Row(
            children: [
              // POSICIÓN DEL GOLEADOR

              insigniaPosicion(posicion),

              // NOMBRE DEL JUGADOR
              celda(
                jugador.nombre.toUpperCase(),
                flex: 38,
                color: lider ? const Color(0xFFF0E5CA) : Colors.white,
                negrita: true,
                izquierda: true,
              ),

              // EQUIPO
              celda(jugador.equipo.toUpperCase(), flex: 28, izquierda: true),

              // GOLES ANOTADOS
              Expanded(
                flex: 22,
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF171519),
                      border: Border.all(color: dorado),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${jugador.goles}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFF4CE7A),
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // LÍNEA DORADA PARA EL PRIMER LUGAR
          if (lider)
            const Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: SizedBox(width: 4, child: ColoredBox(color: dorado)),
            ),
        ],
      ),
    );
  }

  // ==============================================
  // TABLA DE GOLEADORES
  // ==============================================

  Widget tablaGoleadores() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF151417),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dorado, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tituloTabla(),

          if (filas.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Column(
                children: [
                  Icon(Icons.sports_soccer, color: dorado, size: 50),

                  SizedBox(height: 12),

                  Text(
                    'No hay goles individuales registrados.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, espacio) {
                final ancho = espacio.maxWidth < 520 ? 520.0 : espacio.maxWidth;

                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: ancho,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        encabezadoColumnas(),

                        for (int i = 0; i < filas.length; i++)
                          filaJugador(filas[i], i),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ==============================================
  // BOTÓN EXPORTAR TABLA PNG
  // MISMO DISEÑO DE CLASIFICACIÓN GENERAL
  // ==============================================

  Widget botonExportar() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        onPressed: cargando || error != null ? null : exportarGoleo,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF211416),
          foregroundColor: dorado,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: dorado, width: 1.5),
          ),
        ),
        icon: const Icon(Icons.image_outlined),
        label: const Text(
          'EXPORTAR TABLA PNG',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
    );
  }

  // ==============================================
  // BOTONES CORPORATIVOS
  // ==============================================

  Widget botonAccion({
    required String texto,
    required IconData icono,
    required VoidCallback? accion,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton.icon(
        onPressed: accion,
        style: ElevatedButton.styleFrom(
          backgroundColor: ArenaColores.negro,
          foregroundColor: dorado,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: dorado, width: 1.5),
          ),
        ),
        icon: Icon(icono),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            texto,
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ),
    );
  }

  // ==============================================
  // CONTENIDO PRINCIPAL
  // ==============================================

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
                  size: 48,
                ),

                const SizedBox(height: 15),

                Text(
                  error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: ArenaColores.negro),
                ),

                const SizedBox(height: 15),

                botonAccion(
                  texto: 'REINTENTAR',
                  icono: Icons.refresh,
                  accion: cargarGoleo,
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
          constraints: const BoxConstraints(maxWidth: 1000),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              encabezado(),

              const SizedBox(height: 20),

              tablaGoleadores(),

              const SizedBox(height: 10),

              const Text(
                'RESULTADOS OFICIALES · REGISTRO LOCAL',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: dorado,
                  fontWeight: FontWeight.bold,
                  fontSize: 11,
                ),
              ),

              const SizedBox(height: 20),

              // EXPORTACIÓN PNG E IMPRESIÓN
              botonExportar(),

              const SizedBox(height: 20),

              // ACTUALIZAR GOLEO
              botonAccion(
                texto: 'ACTUALIZAR TABLA',
                icono: Icons.refresh,
                accion: cargarGoleo,
              ),

              const SizedBox(height: 12),

              // REGRESAR A LOS FILTROS
              botonAccion(
                texto: 'CAMBIAR TORNEO O CATEGORÍA',
                icono: Icons.swap_horiz,
                accion: () {
                  Navigator.pop(context);
                },
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'GOLEO INDIVIDUAL'),
      body: ArenaFondo(child: contenido()),
    );
  }
}
