import 'package:material_ui/material_ui.dart';

import 'arena_estilo.dart';
import 'ambiente_resultados_firebase.dart';
import 'modo_catalogo_firebase.dart';
import 'disciplina_firebase.dart';
import 'estado_disciplina_firebase.dart';
import 'exportar_tabla_png.dart';
import 'motor_expulsiones.dart';
import 'motor_tablas.dart';
import 'permisos_arena.dart';
import 'resultados_firebase.dart';

// Estadísticas de Firebase para desarrollo y producción.
class VistaEstadisticaFirebase extends StatefulWidget {
  final String torneo;
  final String categoria;
  final bool expulsados;

  const VistaEstadisticaFirebase({
    super.key,
    required this.torneo,
    required this.categoria,
    required this.expulsados,
  });

  @override
  State<VistaEstadisticaFirebase> createState() =>
      _VistaEstadisticaFirebaseState();
}

class _VistaEstadisticaFirebaseState extends State<VistaEstadisticaFirebase> {
  static const Color dorado = Color(0xFFE8BD62);

  final ScrollController _scrollExpulsados = ScrollController();
  bool ocupado = false;
  String? error;
  int? temporada;
  List<GolesJugadorPartido> goleadores = [];
  List<SancionArena> sanciones = [];

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    _scrollExpulsados.dispose();
    super.dispose();
  }

  Future<void> cargar() async {
    if (!mounted || ocupado) {
      return;
    }
    setState(() {
      ocupado = true;
      error = null;
      temporada = null;
      goleadores = [];
      sanciones = [];
    });
    try {
      if (!ModoCatalogoFirebase.activo ||
          !(AmbienteResultadosFirebase.piloto ||
              AmbienteResultadosFirebase.produccion)) {
        throw const FormatException(
          'Estadísticas no habilitadas en este entorno.',
        );
      }
      await PermisosArena.exigirAdministrador();
      if (widget.expulsados) {
        final estado = await EstadoDisciplinaFirebase.cargarEstado(
          torneo: widget.torneo,
          categoria: widget.categoria,
        );
        if (!mounted) {
          return;
        }
        setState(() {
          temporada = estado.temporada;
          sanciones = estado.sanciones.where((s) => s.bloqueado).toList();
        });
      } else {
        final resultado = await ResultadosFirebase.consultar(
          torneo: widget.torneo,
          categoria: widget.categoria,
        );
        if (!mounted) {
          return;
        }
        setState(() {
          temporada = resultado.temporada;
          goleadores = resultado.goleo.filas.take(5).toList();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = '$e');
      }
    } finally {
      if (mounted) {
        setState(() => ocupado = false);
      }
    }
  }

  Future<void> asignar(SancionArena sancion) async {
    if (ocupado || !sancion.pendienteAsignacion) {
      return;
    }
    setState(() => ocupado = true);
    try {
      await PermisosArena.exigirAdministrador();
      if (!mounted) {
        return;
      }
      final form = GlobalKey<FormState>();
      var cantidad = 1;
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (dialogo) => AlertDialog(
          title: const Text('ASIGNAR SUSPENSIÓN'),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${sancion.expulsion.nombre} · ${sancion.expulsion.equipo}',
                ),
                TextFormField(
                  initialValue: '1',
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Partidos de suspensión',
                  ),
                  validator: (valor) {
                    final n = int.tryParse(valor?.trim() ?? '');
                    if (n == null || n < 1 || n > 99) {
                      return 'Introduce de 1 a 99.';
                    }
                    cantidad = n;
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogo, false),
              child: const Text('CANCELAR'),
            ),
            ElevatedButton(
              onPressed: () {
                if (form.currentState?.validate() ?? false) {
                  Navigator.pop(dialogo, true);
                }
              },
              child: const Text('ASIGNAR'),
            ),
          ],
        ),
      );
      if (!mounted || confirmar != true) {
        return;
      }
      await DisciplinaFirebase.asignar(sancion: sancion, partidos: cantidad);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) {
        setState(() => ocupado = false);
        await cargar();
      }
    }
  }

  Future<void> exportar() async {
    if (ocupado || temporada == null || error != null) {
      return;
    }
    final numero = temporada;
    setState(() => ocupado = true);
    try {
      await PermisosArena.exigirAdministrador();
      final Widget pantalla;
      if (widget.expulsados) {
        final estado = await EstadoDisciplinaFirebase.cargarEstado(
          torneo: widget.torneo,
          categoria: widget.categoria,
        );
        if (estado.temporada != numero) {
          throw const FormatException(
            'La temporada cambió. Actualiza la tabla.',
          );
        }
        pantalla = ExportarTablaPng.expulsados(
          torneo: widget.torneo,
          categoria: AmbienteResultadosFirebase.produccion
              ? widget.categoria
              : '${widget.categoria} · PILOTO T$numero',
          sanciones: estado.sanciones.where((s) => s.bloqueado).toList(),
        );
      } else {
        final r = await ResultadosFirebase.consultar(
          torneo: widget.torneo,
          categoria: widget.categoria,
        );
        if (r.temporada != numero) {
          throw const FormatException(
            'La temporada cambió. Actualiza la tabla.',
          );
        }
        pantalla = ExportarTablaPng.goleo(
          torneo: widget.torneo,
          categoria: AmbienteResultadosFirebase.produccion
              ? widget.categoria
              : '${widget.categoria} · PILOTO T$numero',
          goleadores: r.goleo.filas.take(5).toList(),
        );
      }
      if (!mounted) {
        return;
      }
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => pantalla),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) {
        setState(() => ocupado = false);
        await cargar();
      }
    }
  }

  Widget boton(String titulo, IconData icono, VoidCallback? accion) =>
      ElevatedButton.icon(
        onPressed: accion,
        style: ElevatedButton.styleFrom(
          backgroundColor: ArenaColores.negro,
          foregroundColor: ArenaColores.dorado,
          padding: const EdgeInsets.all(14),
        ),
        icon: Icon(icono),
        label: Text(titulo, textAlign: TextAlign.center),
      );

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

          if (goleadores.isEmpty)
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

                        for (int i = 0; i < goleadores.length; i++)
                          filaJugador(goleadores[i], i),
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
        onPressed: ocupado || error != null || temporada == null
            ? null
            : exportar,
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

  Widget contenidoGoleo() {
    if (ocupado) {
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
                  accion: cargar,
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

              Text(
                '${AmbienteResultadosFirebase.produccion ? "RESULTADOS OFICIALES" : "PILOTO FIREBASE"} · TEMPORADA ${temporada ?? "—"}',
                textAlign: TextAlign.center,
                style: const TextStyle(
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
                accion: cargar,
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

  // Misma paleta y columnas del exportador PNG de expulsados.
  // En pantallas estrechas la tabla se desplaza horizontalmente.
  Widget _celdaExpulsados(
    String texto, {
    bool encabezado = false,
    bool izquierda = false,
    Color? color,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
    child: Text(
      texto,
      textAlign: izquierda ? TextAlign.left : TextAlign.center,
      style: TextStyle(
        fontSize: encabezado ? 12 : 14,
        fontWeight: encabezado ? FontWeight.w900 : FontWeight.w600,
        color: color ?? (encabezado ? ArenaColores.dorado : Colors.white),
      ),
    ),
  );

  TableRow _filaExpulsado(SancionArena s, int i) {
    final e = s.expulsion;
    final estadoColor = s.pendienteAsignacion
        ? ArenaColores.dorado
        : const Color(0xFFFF9B91);
    return TableRow(
      decoration: BoxDecoration(
        color: i.isEven ? const Color(0xFF18191D) : const Color(0xFF202126),
      ),
      children: [
        _celdaExpulsados(e.jornada.isEmpty ? '—' : e.jornada),
        _celdaExpulsados(e.nombre.toUpperCase(), izquierda: true),
        _celdaExpulsados(e.equipo.toUpperCase(), izquierda: true),
        _celdaExpulsados(e.motivo, color: const Color(0xFFFF9B91)),
        _celdaExpulsados('${s.partidosAsignados ?? '—'}'),
        _celdaExpulsados('${s.partidosCumplidos.length}'),
        _celdaExpulsados('${s.partidosPendientes ?? '—'}', color: estadoColor),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _celdaExpulsados(s.estado, color: estadoColor),
            if (s.pendienteAsignacion)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
                child: OutlinedButton(
                  onPressed: ocupado ? null : () => asignar(s),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ArenaColores.dorado,
                    side: const BorderSide(color: ArenaColores.dorado),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                  ),
                  child: const Text('ASIGNAR', textAlign: TextAlign.center),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget tablaExpulsados() {
    const titulos = [
      'JORNADA',
      'NOMBRE',
      'EQUIPO',
      'EXPULSIÓN',
      'ASIGNADOS',
      'CUMPLIDOS',
      'PENDIENTES',
      'ESTADO',
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancho = constraints.maxWidth < 980.0
            ? 980.0
            : constraints.maxWidth;
        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF18191D),
            border: Border.all(color: ArenaColores.dorado, width: 1.4),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (constraints.maxWidth < 980.0)
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: Text(
                    'Desliza la tabla hacia los lados para ver todas las columnas.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ArenaColores.dorado, fontSize: 12),
                  ),
                ),
              Scrollbar(
                controller: _scrollExpulsados,
                thumbVisibility: constraints.maxWidth < 980.0,
                child: SingleChildScrollView(
                  controller: _scrollExpulsados,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: ancho,
                    child: Table(
                      defaultVerticalAlignment:
                          TableCellVerticalAlignment.middle,
                      columnWidths: const {
                        0: FlexColumnWidth(0.9),
                        1: FlexColumnWidth(1.9),
                        2: FlexColumnWidth(1.5),
                        3: FlexColumnWidth(1.6),
                        4: FlexColumnWidth(1.05),
                        5: FlexColumnWidth(1.05),
                        6: FlexColumnWidth(1.15),
                        7: FlexColumnWidth(1.7),
                      },
                      border: const TableBorder(
                        horizontalInside: BorderSide(color: Color(0x554E4231)),
                        verticalInside: BorderSide(color: Color(0x334E4231)),
                      ),
                      children: [
                        TableRow(
                          decoration: const BoxDecoration(
                            color: Color(0xFF101012),
                          ),
                          children: [
                            for (var i = 0; i < titulos.length; i++)
                              _celdaExpulsados(
                                titulos[i],
                                encabezado: true,
                                izquierda: i == 1 || i == 2,
                              ),
                          ],
                        ),
                        for (var i = 0; i < sanciones.length; i++)
                          _filaExpulsado(sanciones[i], i),
                      ],
                    ),
                  ),
                ),
              ),
              if (sanciones.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No hay expulsados ni suspensiones activas.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.expulsados) {
      return Scaffold(
        appBar: const ArenaBarraSuperior(titulo: 'GOLEO INDIVIDUAL'),
        body: ArenaFondo(child: contenidoGoleo()),
      );
    }

    const titulo = 'EXPULSADOS';
    return Scaffold(
      appBar: ArenaBarraSuperior(titulo: titulo),
      body: ArenaFondo(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 1250),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ArenaTextoMetalico(
                  texto:
                      '$titulo (${widget.torneo.toUpperCase()} · ${widget.categoria.toUpperCase()})',
                  tamano: 22,
                  dorado: true,
                ),
                const SizedBox(height: 12),
                ArenaPanel(
                  child: Text(
                    '${AmbienteResultadosFirebase.produccion ? "" : "PILOTO FIREBASE · "}${temporada == null ? "TEMPORADA NO CARGADA" : "TEMPORADA $temporada"}',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 12),
                if (ocupado)
                  const Center(
                    child: CircularProgressIndicator(
                      color: ArenaColores.dorado,
                    ),
                  ),
                if (error != null) ArenaPanel(child: SelectableText(error!)),
                if (error == null && temporada != null) ...[
                  tablaExpulsados(),
                  const SizedBox(height: 12),
                  boton(
                    'EXPORTAR TABLA PNG / IMPRIMIR',
                    Icons.image_outlined,
                    ocupado ? null : exportar,
                  ),
                ],
                const SizedBox(height: 12),
                boton('ACTUALIZAR', Icons.refresh, ocupado ? null : cargar),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
