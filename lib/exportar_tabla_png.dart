import 'dart:math' as math;
import 'dart:typed_data' as td;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:file_saver/file_saver.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'arena_estilo.dart';
import 'motor_tablas.dart';
import 'motor_expulsiones.dart';

// ==============================================
// EXPORTACIÓN E IMPRESIÓN - ARENA MOUSTACHE
// POSICIONES, GOLEO Y EXPULSADOS
// ==============================================

class ExportarTablaPng extends StatefulWidget {
  final String torneo;
  final String categoria;

  final List<FilaTabla> filas;
  final List<GolesJugadorPartido>? filasGoleo;
  final List<SancionArena>? filasExpulsados;
  final String? jornadaExpulsados;

  // ============================================
  // CONSTRUCTOR ORIGINAL: TABLA DE POSICIONES
  // ============================================

  const ExportarTablaPng({
    super.key,
    required this.torneo,
    required this.categoria,
    required this.filas,
  }) : filasGoleo = null,
       filasExpulsados = null,
       jornadaExpulsados = null;

  // ============================================
  // CONSTRUCTOR: GOLEO INDIVIDUAL
  // ============================================

  const ExportarTablaPng.goleo({
    super.key,
    required this.torneo,
    required this.categoria,
    required List<GolesJugadorPartido> goleadores,
  }) : filas = const [],
       filasGoleo = goleadores,
       filasExpulsados = null,
       jornadaExpulsados = null;

  const ExportarTablaPng.expulsados({
    super.key,
    required this.torneo,
    required this.categoria,
    required List<SancionArena> sanciones,
    this.jornadaExpulsados,
  }) : filas = const [],
       filasGoleo = null,
       filasExpulsados = sanciones;

  bool get esExpulsados => filasExpulsados != null;

  bool get esGoleo => filasGoleo != null;

  int get cantidad =>
      filasExpulsados?.length ?? filasGoleo?.length ?? filas.length;

  @override
  State<ExportarTablaPng> createState() => _ExportarTablaPngState();
}

class _ExportarTablaPngState extends State<ExportarTablaPng> {
  static const Color dorado = Color(0xFFE8BD62);

  late final DateTime fecha;
  late Future<_ImagenTabla> imagen;

  bool descargando = false;
  bool imprimiendo = false;

  @override
  void initState() {
    super.initState();

    fecha = DateTime.now();
    imagen = generar();
  }

  Future<_ImagenTabla> generar() => _GeneradorTabla.crear(
    torneo: widget.torneo,
    categoria: widget.categoria,
    filas: widget.filas,
    filasGoleo: widget.filasGoleo,
    filasExpulsados: widget.filasExpulsados,
    jornadaExpulsados: widget.jornadaExpulsados,
    fecha: fecha,
  );

  String nombreSeguro(String valor) {
    final limpio = valor.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');

    if (limpio.isEmpty) return 'tabla';

    return limpio.substring(0, math.min(limpio.length, 60));
  }

  String get nombreArchivo {
    final prefijo = widget.esExpulsados
        ? 'Arena_Expulsados_'
        : widget.esGoleo
        ? 'Arena_Goleo_'
        : 'Arena_';

    return '$prefijo'
        '${nombreSeguro(widget.torneo)}_'
        '${nombreSeguro(widget.categoria)}_'
        '${_fechaArchivo(fecha)}';
  }

  void mensaje(String texto) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(backgroundColor: ArenaColores.negro, content: Text(texto)),
    );
  }

  // ==============================================
  // DESCARGAR PNG SIN COMPARTIR
  // ==============================================

  Future<void> descargar(_ImagenTabla resultado) async {
    if (descargando || imprimiendo) return;

    setState(() => descargando = true);

    try {
      if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: nombreArchivo,
          bytes: resultado.bytes,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      } else {
        final ruta = await FileSaver.instance.saveAs(
          name: nombreArchivo,
          bytes: resultado.bytes,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );

        if (ruta == null || ruta.isEmpty) {
          return;
        }
      }

      mensaje(kIsWeb ? 'Descarga PNG iniciada' : 'PNG guardado correctamente');
    } catch (e) {
      mensaje('No se pudo descargar el PNG: $e');
    } finally {
      if (mounted) {
        setState(() => descargando = false);
      }
    }
  }

  // ==============================================
  // IMPRIMIR TABLA COMPLETA
  // FORMATO CARTA VERTICAL
  // ==============================================

  Future<void> imprimir(_ImagenTabla resultado) async {
    if (descargando || imprimiendo) return;

    setState(() => imprimiendo = true);

    try {
      final formato = widget.esExpulsados && resultado.ancho > resultado.alto
          ? PdfPageFormat.letter.landscape
          : PdfPageFormat.letter;
      const margen = 10.0 * PdfPageFormat.mm;

      final anchoDisponible = formato.width - margen * 2;

      final altoDisponible = formato.height - margen * 2;

      final documento = pw.Document();

      final imagenPdf = pw.MemoryImage(resultado.bytes);

      // Ajuste proporcional al ancho y alto.
      // Se conserva la imagen completa.

      final escala = math.min(
        anchoDisponible / resultado.ancho,
        altoDisponible / resultado.alto,
      );

      final anchoImagen = resultado.ancho * escala;

      final altoImagen = resultado.alto * escala;

      documento.addPage(
        pw.Page(
          pageFormat: formato,
          margin: const pw.EdgeInsets.all(margen),
          build: (context) {
            return pw.Center(
              child: pw.Image(
                imagenPdf,
                width: anchoImagen,
                height: altoImagen,
                fit: pw.BoxFit.contain,
              ),
            );
          },
        ),
      );

      final bytesPdf = await documento.save();

      if (!mounted) return;

      // Abrir directamente el diálogo
      // de impresión, sin compartir.

      await Printing.layoutPdf(
        name: '$nombreArchivo.pdf',
        format: formato,
        dynamicLayout: false,
        onLayout: (_) async => bytesPdf,
      );
    } catch (e) {
      mensaje('No se pudo imprimir la tabla: $e');
    } finally {
      if (mounted) {
        setState(() => imprimiendo = false);
      }
    }
  }

  // ==============================================
  // BOTONES METÁLICOS
  // ==============================================

  Widget botonAccion({
    required String texto,
    required IconData icono,
    required VoidCallback? accion,
    Color fondo = ArenaColores.negro,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: accion,
        style: ElevatedButton.styleFrom(
          backgroundColor: fondo,
          foregroundColor: dorado,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: dorado, width: 1.5),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 21),

              const SizedBox(width: 8),

              Text(
                texto,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==============================================
  // PANTALLA DE VISTA PREVIA
  // ==============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ArenaBarraSuperior(titulo: 'EXPORTAR TABLA PNG'),
      body: ArenaFondo(
        child: FutureBuilder<_ImagenTabla>(
          future: imagen,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(color: dorado),
              );
            }

            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: ArenaPanel(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No se pudo generar el PNG: '
                          '${snapshot.error ?? "Sin imagen"}',
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 12),

                        ElevatedButton(
                          onPressed: () {
                            setState(() {
                              imagen = generar();
                            });
                          },
                          child: const Text('REINTENTAR'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            final resultado = snapshot.data!;

            final ocupado = descargando || imprimiendo;

            final unidad = widget.esExpulsados
                ? (widget.cantidad == 1 ? 'expulsión' : 'expulsiones')
                : widget.esGoleo
                ? (widget.cantidad == 1 ? 'goleador' : 'goleadores')
                : 'equipos';

            return SafeArea(
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 900),
                          child: Column(
                            children: [
                              const ArenaTextoMetalico(
                                texto: 'VISTA PREVIA',
                                tamano: 20,
                                dorado: true,
                              ),

                              const SizedBox(height: 8),

                              Text(
                                '${resultado.ancho} × '
                                '${resultado.alto} px · '
                                '${widget.cantidad} $unidad',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),

                              const SizedBox(height: 12),

                              Image.memory(
                                resultado.bytes,
                                width: double.infinity,
                                fit: BoxFit.fitWidth,
                                filterQuality: FilterQuality.high,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // ==================================
                  // DESCARGAR PNG E IMPRIMIR
                  // ==================================
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 900),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: botonAccion(
                                texto: descargando
                                    ? 'DESCARGANDO...'
                                    : 'DESCARGAR PNG',
                                icono: Icons.download,
                                accion: ocupado
                                    ? null
                                    : () => descargar(resultado),
                              ),
                            ),

                            const SizedBox(width: 10),

                            Expanded(
                              flex: 1,
                              child: botonAccion(
                                texto: imprimiendo
                                    ? 'PREPARANDO...'
                                    : 'IMPRIMIR',
                                icono: Icons.print,
                                fondo: const Color(0xFF39251C),
                                accion: ocupado
                                    ? null
                                    : () => imprimir(resultado),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ==============================================
// FORMATO DE FECHA
// ==============================================

String _dos(int valor) => valor.toString().padLeft(2, '0');

String _fechaArchivo(DateTime fecha) =>
    '${fecha.year}'
    '${_dos(fecha.month)}'
    '${_dos(fecha.day)}_'
    '${_dos(fecha.hour)}'
    '${_dos(fecha.minute)}'
    '${_dos(fecha.second)}';

// ==============================================
// RESULTADO DE IMAGEN
// ==============================================

class _ImagenTabla {
  final td.Uint8List bytes;
  final int ancho;
  final int alto;

  const _ImagenTabla(this.bytes, this.ancho, this.alto);
}

// ==============================================
// GENERADOR DE TABLAS PROFESIONALES
// ==============================================

class _GeneradorTabla {
  static const Color dorado = Color(0xFFE8BD62);

  static const double ancho = 1200;
  static const double margen = 40;
  static const double anchoTabla = ancho - margen * 2;

  static const double altoFila = 64;

  // ==============================================
  // CARGAR RECURSOS GRÁFICOS
  // ==============================================

  static Future<ui.Image> _cargarImagen(String ruta) async {
    final datos = await rootBundle.load(ruta);

    final codec = await ui.instantiateImageCodec(
      datos.buffer.asUint8List(datos.offsetInBytes, datos.lengthInBytes),
    );

    try {
      final frame = await codec.getNextFrame();

      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  // ==============================================
  // DIBUJAR RECTÁNGULOS
  // ==============================================

  static void _rect(
    Canvas canvas,
    Rect rect,
    Color color, {
    double radio = 0,
    Color? borde,
  }) {
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radio));

    canvas.drawRRect(rr, Paint()..color = color);

    if (borde != null) {
      canvas.drawRRect(
        rr,
        Paint()
          ..color = borde
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  // ==============================================
  // DEGRADADOS METÁLICOS
  // ==============================================

  static void _degradado(
    Canvas canvas,
    Rect rect,
    List<Color> colores, {
    double radio = 0,
  }) {
    final posiciones = List<double>.generate(
      colores.length,
      (indice) => indice / (colores.length - 1),
      growable: false,
    );

    final pintura = Paint()
      ..shader = ui.Gradient.linear(
        rect.topLeft,
        rect.bottomRight,
        colores,
        posiciones,
      );

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radio)),
      pintura,
    );
  }

  // ==============================================
  // DIBUJAR IMÁGENES Y LOGOTIPOS
  // ==============================================

  static void _imagen(
    Canvas canvas,
    ui.Image imagen,
    Rect destino, {
    bool cubrir = false,
  }) {
    final origen = Size(imagen.width.toDouble(), imagen.height.toDouble());

    final ajustes = applyBoxFit(
      cubrir ? BoxFit.cover : BoxFit.contain,
      origen,
      destino.size,
    );

    final fuente = Alignment.center.inscribe(
      ajustes.source,
      Offset.zero & origen,
    );

    final caja = Alignment.center.inscribe(ajustes.destination, destino);

    canvas.drawImageRect(
      imagen,
      fuente,
      caja,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  // ==============================================
  // DIBUJAR TEXTOS
  // ==============================================

  static void _texto(
    Canvas canvas,
    String valor,
    Rect rect, {
    double tamano = 24,
    Color color = Colors.white,
    FontWeight peso = FontWeight.w700,
    TextAlign alineacion = TextAlign.center,
    int lineas = 1,
  }) {
    var actual = tamano;

    final pintor = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: alineacion,
      maxLines: lineas,
      ellipsis: '…',
    );

    try {
      while (true) {
        pintor.text = TextSpan(
          text: valor,
          style: TextStyle(
            color: color,
            fontSize: actual,
            fontWeight: peso,
            height: 1.12,
          ),
        );

        pintor.layout(minWidth: rect.width, maxWidth: rect.width);

        if ((!pintor.didExceedMaxLines && pintor.height <= rect.height) ||
            actual <= 10) {
          break;
        }

        actual -= 1;
      }

      canvas.save();
      canvas.clipRect(rect);

      pintor.paint(
        canvas,
        Offset(rect.left, rect.top + (rect.height - pintor.height) / 2),
      );

      canvas.restore();
    } finally {
      pintor.dispose();
    }
  }

  // ==============================================
  // DIBUJAR ENCABEZADOS DE COLUMNAS
  // ==============================================

  static void _columnas(
    Canvas canvas,
    List<String> titulos,
    List<double> anchos, {
    required Set<int> columnasIzquierda,
  }) {
    _rect(
      canvas,
      const Rect.fromLTWH(margen, 308, anchoTabla, 62),
      const Color(0xFF101012),
    );

    var x = margen;

    for (var i = 0; i < titulos.length; i++) {
      _texto(
        canvas,
        titulos[i],
        Rect.fromLTWH(x + 7, 308, anchos[i] - 14, 62),
        tamano: 21,
        color: dorado,
        peso: FontWeight.w900,
        alineacion: columnasIzquierda.contains(i)
            ? TextAlign.left
            : TextAlign.center,
      );

      x += anchos[i];
    }
  }

  // ==============================================
  // DIBUJAR TABLA DE POSICIONES
  // DISEÑO Y ESTADÍSTICAS ORIGINALES
  // ==============================================

  static void _dibujarPosiciones(Canvas canvas, List<FilaTabla> filas) {
    const titulos = [
      'POS',
      'EQUIPO',
      'PJ',
      'PG',
      'PE',
      'PP',
      'GF',
      'GC',
      'DG',
      'PTS',
    ];

    const anchos = [
      80.0,
      320.0,
      86.0,
      86.0,
      86.0,
      86.0,
      86.0,
      86.0,
      92.0,
      112.0,
    ];

    const inicioFilas = 370.0;

    _columnas(canvas, titulos, anchos, columnasIzquierda: const {1});

    // CATEGORÍA SIN EQUIPOS

    if (filas.isEmpty) {
      _texto(
        canvas,
        'No hay equipos registrados '
        'en esta categoría.',
        const Rect.fromLTWH(65, inicioFilas, anchoTabla - 50, altoFila),
        tamano: 24,
        color: Colors.white70,
      );
    }

    for (var i = 0; i < filas.length; i++) {
      final f = filas[i];

      final y = inicioFilas + i * altoFila;

      final rect = Rect.fromLTWH(margen, y, anchoTabla, altoFila);

      // PRIMEROS CUATRO LUGARES

      if (f.clasificado) {
        _degradado(canvas, rect, const [
          Color(0xFF393022),
          Color(0xFF252226),
          Color(0xFF18191D),
        ]);

        _rect(canvas, Rect.fromLTWH(margen, y, 5, altoFila), dorado);
      } else {
        _rect(
          canvas,
          rect,
          i.isEven ? const Color(0xFF18191D) : const Color(0xFF202126),
        );
      }

      canvas.drawLine(
        Offset(margen, y + altoFila),
        Offset(ancho - margen, y + altoFila),
        Paint()..color = const Color(0x554E4231),
      );

      final dg = f.diferenciaGoles;

      final valores = [
        '${f.posicion}',
        f.nombre.toUpperCase(),
        '${f.jugados}',
        '${f.ganados}',
        '${f.empatados}',
        '${f.perdidos}',
        '${f.golesFavor}',
        '${f.golesContra}',
        dg > 0 ? '+$dg' : '$dg',
        '${f.puntos}',
      ];

      var x = margen;

      for (var j = 0; j < valores.length; j++) {
        final w = anchos[j];

        var color = j == 1 && f.clasificado
            ? const Color(0xFFF0E5CA)
            : Colors.white;

        // INSIGNIA DE POSICIÓN

        if (j == 0) {
          final insignia = Rect.fromLTWH(x + 17, y + 10, w - 34, altoFila - 20);

          if (f.clasificado) {
            _degradado(canvas, insignia, const [
              Color(0xFFFFF2C0),
              Color(0xFFA97B2E),
            ], radio: 8);

            color = Colors.black;
          } else {
            _rect(canvas, insignia, const Color(0xFF36383E), radio: 8);
          }
        }

        // PUNTOS DESTACADOS

        if (j == 9) {
          _rect(
            canvas,
            Rect.fromLTWH(x + 12, y + 9, w - 24, altoFila - 18),
            const Color(0xFF171519),
            radio: 8,
            borde: f.clasificado ? dorado : const Color(0xFF505158),
          );

          color = f.clasificado ? dorado : Colors.white;
        }

        // CONTENIDO DE CADA CELDA

        _texto(
          canvas,
          valores[j],
          Rect.fromLTWH(
            x +
                (j == 0
                    ? 18
                    : j == 9
                    ? 15
                    : 7),
            y + 5,
            w -
                (j == 0
                    ? 36
                    : j == 9
                    ? 30
                    : 14),
            altoFila - 10,
          ),
          tamano: j == 9 ? 27 : 23,
          peso: j == 0 || j == 1 || j == 9 ? FontWeight.w900 : FontWeight.w600,
          color: color,
          alineacion: j == 1 ? TextAlign.left : TextAlign.center,
          lineas: j == 1 ? 2 : 1,
        );

        x += w;
      }
    }
  }

  // ==============================================
  // DIBUJAR GOLEO INDIVIDUAL
  // TOP 5 GOLEADORES
  // ==============================================

  static void _dibujarGoleo(Canvas canvas, List<GolesJugadorPartido> filas) {
    const titulos = ['POS', 'NOMBRE', 'EQUIPO', 'GOLES ANOTADOS'];

    const anchos = [120.0, 460.0, 330.0, 210.0];

    const inicioFilas = 370.0;

    _columnas(canvas, titulos, anchos, columnasIzquierda: const {1, 2});

    // SIN GOLEADORES REGISTRADOS

    if (filas.isEmpty) {
      _texto(
        canvas,
        'No hay goles individuales registrados.',
        const Rect.fromLTWH(65, inicioFilas, anchoTabla - 50, altoFila),
        tamano: 24,
        color: Colors.white70,
      );
    }

    // ============================================
    // GOLEADORES EN EL ORDEN OFICIAL DEL MOTOR
    // ============================================

    for (var i = 0; i < filas.length; i++) {
      final jugador = filas[i];

      final posicion = i + 1;
      final lider = i == 0;

      final y = inicioFilas + i * altoFila;

      final rect = Rect.fromLTWH(margen, y, anchoTabla, altoFila);

      // DESTACAR PRIMER LUGAR

      if (lider) {
        _degradado(canvas, rect, const [
          Color(0xFF393022),
          Color(0xFF252226),
          Color(0xFF18191D),
        ]);

        _rect(canvas, Rect.fromLTWH(margen, y, 5, altoFila), dorado);
      } else {
        _rect(
          canvas,
          rect,
          i.isEven ? const Color(0xFF18191D) : const Color(0xFF202126),
        );
      }

      canvas.drawLine(
        Offset(margen, y + altoFila),
        Offset(ancho - margen, y + altoFila),
        Paint()..color = const Color(0x554E4231),
      );

      // ==========================================
      // POSICIÓN: INSIGNIA METÁLICA DORADA
      // ==========================================

      const anchoInsignia = 48.0;

      final insignia = Rect.fromLTWH(
        margen + (anchos[0] - anchoInsignia) / 2,
        y + 8,
        anchoInsignia,
        48,
      );

      _degradado(canvas, insignia, const [
        Color(0xFFFFF2C0),
        Color(0xFFE1B85C),
        Color(0xFFA97B2E),
      ], radio: 8);

      _texto(
        canvas,
        '$posicion',
        insignia,
        tamano: 27,
        color: Colors.black,
        peso: FontWeight.w900,
      );

      // ==========================================
      // NOMBRE DEL GOLEADOR
      // ==========================================

      var x = margen + anchos[0];

      _texto(
        canvas,
        jugador.nombre.toUpperCase(),
        Rect.fromLTWH(x + 7, y + 5, anchos[1] - 14, altoFila - 10),
        tamano: 25,
        color: lider ? const Color(0xFFF0E5CA) : Colors.white,
        peso: FontWeight.w900,
        alineacion: TextAlign.left,
        lineas: 2,
      );

      // ==========================================
      // EQUIPO
      // ==========================================

      x += anchos[1];

      _texto(
        canvas,
        jugador.equipo.toUpperCase(),
        Rect.fromLTWH(x + 7, y + 5, anchos[2] - 14, altoFila - 10),
        tamano: 24,
        color: Colors.white,
        peso: FontWeight.w600,
        alineacion: TextAlign.left,
        lineas: 2,
      );

      // ==========================================
      // GOLES ANOTADOS
      // ==========================================

      x += anchos[2];

      const anchoGoles = 100.0;

      final cajaGoles = Rect.fromLTWH(
        x + (anchos[3] - anchoGoles) / 2,
        y + 9,
        anchoGoles,
        altoFila - 18,
      );

      _rect(
        canvas,
        cajaGoles,
        const Color(0xFF171519),
        radio: 8,
        borde: dorado,
      );

      _texto(
        canvas,
        '${jugador.goles}',
        cajaGoles,
        tamano: 29,
        color: const Color(0xFFF4CE7A),
        peso: FontWeight.w900,
      );
    }
  }

  static void _dibujarExpulsados(Canvas canvas, List<SancionArena> filas) {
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
    const anchos = [90.0, 230.0, 180.0, 160.0, 100.0, 100.0, 100.0, 160.0];
    _columnas(canvas, titulos, anchos, columnasIzquierda: const {1, 2});

    if (filas.isEmpty) {
      _texto(
        canvas,
        'No hay expulsiones para esta selección.',
        const Rect.fromLTWH(65, 370, anchoTabla - 50, altoFila),
        color: Colors.white70,
      );
    }

    for (var i = 0; i < filas.length; i++) {
      final s = filas[i];
      final e = s.expulsion;
      final y = 370.0 + i * altoFila;
      final estadoColor = s.pendienteAsignacion
          ? dorado
          : s.cumplida
          ? const Color(0xFF7FD8A1)
          : const Color(0xFFFF9B91);
      _rect(
        canvas,
        Rect.fromLTWH(margen, y, anchoTabla, altoFila),
        i.isEven ? const Color(0xFF18191D) : const Color(0xFF202126),
      );
      canvas.drawLine(
        Offset(margen, y + altoFila),
        Offset(ancho - margen, y + altoFila),
        Paint()..color = const Color(0x554E4231),
      );
      final valores = [
        e.jornada.isEmpty ? '—' : e.jornada,
        e.nombre.toUpperCase(),
        e.equipo.toUpperCase(),
        e.motivo,
        '${s.partidosAsignados ?? '—'}',
        '${s.partidosCumplidos.length}',
        '${s.partidosPendientes ?? '—'}',
        s.estado,
      ];
      var x = margen;
      for (var j = 0; j < valores.length; j++) {
        _texto(
          canvas,
          valores[j],
          Rect.fromLTWH(x + 7, y + 5, anchos[j] - 14, altoFila - 10),
          tamano: j == 3 || j == 7 ? 18 : 21,
          color: j == 3
              ? const Color(0xFFFF9B91)
              : j == 6 || j == 7
              ? estadoColor
              : Colors.white,
          peso: j == 1 || j >= 6 ? FontWeight.w900 : FontWeight.w600,
          alineacion: j == 1 || j == 2 ? TextAlign.left : TextAlign.center,
          lineas: 2,
        );
        x += anchos[j];
      }
    }
  }

  // ==============================================
  // CREAR IMAGEN PNG COMPLETA
  // ==============================================

  static Future<_ImagenTabla> crear({
    required String torneo,
    required String categoria,
    required List<FilaTabla> filas,
    List<GolesJugadorPartido>? filasGoleo,
    List<SancionArena>? filasExpulsados,
    String? jornadaExpulsados,
    required DateTime fecha,
  }) async {
    final esGoleo = filasGoleo != null;
    final esExpulsados = filasExpulsados != null;

    final cantidad =
        filasExpulsados?.length ?? filasGoleo?.length ?? filas.length;

    final alto = 370.0 + math.max(1, cantidad) * altoFila + 100;

    // RESOLUCIÓN Y LÍMITES DE MEMORIA

    final escala = math.min(
      2.0,
      math.min(8192 / alto, math.sqrt(16000000 / (ancho * alto))),
    );

    final pxAncho = (ancho * escala).floor();

    final pxAlto = (alto * escala).floor();

    final recursos = <ui.Image>[];

    ui.Picture? picture;
    ui.Image? raster;

    try {
      // ==========================================
      // CARGAR FONDO Y LOGOTIPOS ORIGINALES
      // ==========================================

      final fondo = await _cargarImagen('assets/ui/fondo_inicio.png');

      recursos.add(fondo);

      final logoArena = await _cargarImagen('assets/ui/logo_arena.png');

      recursos.add(logoArena);

      final logoArbitros = await _cargarImagen('assets/ui/logo_arbitros.png');

      recursos.add(logoArbitros);

      final recorder = ui.PictureRecorder();

      final canvas = Canvas(recorder);

      canvas.scale(pxAncho / ancho, pxAlto / alto);

      // ==========================================
      // FONDO PRINCIPAL
      // ==========================================

      final area = Rect.fromLTWH(0, 0, ancho, alto);

      _rect(canvas, area, const Color(0xFF180B0D));

      _imagen(canvas, fondo, area, cubrir: true);

      _rect(canvas, area, const Color(0xB813080A));

      final panel = Rect.fromLTWH(
        margen,
        margen,
        anchoTabla,
        alto - margen * 2,
      );

      _rect(canvas, panel, const Color(0xEE151417), radio: 18, borde: dorado);

      // ==========================================
      // ENCABEZADO PRINCIPAL
      // ==========================================

      final cabecera = Rect.fromLTWH(margen, margen, anchoTabla, 150);

      _degradado(canvas, cabecera, const [
        Color(0xFF4B1416),
        Color(0xFF100D10),
      ], radio: 16);

      _imagen(canvas, logoArena, const Rect.fromLTWH(65, 55, 130, 120));

      _imagen(canvas, logoArbitros, const Rect.fromLTWH(1005, 55, 130, 120));

      if (esExpulsados) {
        _texto(
          canvas,
          'EXPULSIONES Y SUSPENSIONES',
          const Rect.fromLTWH(210, 56, 780, 88),
          tamano: 36,
          color: dorado,
          peso: FontWeight.w900,
          lineas: 2,
        );
        _texto(
          canvas,
          'ARENA MOUSTACHE',
          const Rect.fromLTWH(210, 146, 780, 27),
          tamano: 20,
          color: Colors.white70,
        );
      } else if (esGoleo) {
        _texto(
          canvas,
          'GOLEO INDIVIDUAL',
          const Rect.fromLTWH(210, 56, 780, 50),
          tamano: 42,
          color: dorado,
          peso: FontWeight.w900,
        );

        _texto(
          canvas,
          '(${torneo.toUpperCase()} · '
          '${categoria.toUpperCase()})',
          const Rect.fromLTWH(210, 108, 780, 36),
          tamano: 27,
          color: dorado,
          peso: FontWeight.w900,
          lineas: 2,
        );

        _texto(
          canvas,
          'ARENA MOUSTACHE',
          const Rect.fromLTWH(210, 146, 780, 27),
          tamano: 20,
          color: Colors.white70,
        );
      } else {
        // ENCABEZADO ORIGINAL DE POSICIONES

        _texto(
          canvas,
          'CLASIFICACIÓN GENERAL',
          const Rect.fromLTWH(210, 66, 780, 56),
          tamano: 42,
          color: dorado,
          peso: FontWeight.w900,
        );

        _texto(
          canvas,
          'ARENA MOUSTACHE',
          const Rect.fromLTWH(210, 126, 780, 32),
          tamano: 21,
          color: Colors.white70,
        );
      }

      // ==========================================
      // TORNEO Y CATEGORÍA
      // ==========================================

      _degradado(
        canvas,
        const Rect.fromLTWH(margen, 190, anchoTabla, 118),
        const [Color(0xFF750F15), Color(0xFF29090E)],
      );

      _texto(
        canvas,
        'TORNEO',
        const Rect.fromLTWH(62, 199, 690, 24),
        tamano: 17,
        color: dorado,
        alineacion: TextAlign.left,
      );

      _texto(
        canvas,
        torneo.toUpperCase(),
        const Rect.fromLTWH(62, 224, 690, 48),
        tamano: 34,
        peso: FontWeight.w900,
        alineacion: TextAlign.left,
        lineas: 2,
      );

      final filtroJornada = jornadaExpulsados == null
          ? 'TODAS LAS JORNADAS'
          : jornadaExpulsados.isEmpty
          ? 'SIN JORNADA'
          : 'JORNADA: ${jornadaExpulsados.toUpperCase()}';
      final descripcion = esExpulsados
          ? '$cantidad EXPULSIONES · $filtroJornada'
          : esGoleo
          ? '$cantidad '
                '${cantidad == 1 ? "GOLEADOR" : "GOLEADORES"}'
                ' · TOP 5'
          : '${filas.length} EQUIPOS REGISTRADOS';

      _texto(
        canvas,
        descripcion,
        const Rect.fromLTWH(62, 275, 690, 24),
        tamano: 17,
        color: Colors.white70,
        alineacion: TextAlign.left,
      );

      _rect(
        canvas,
        const Rect.fromLTWH(776, 204, 365, 89),
        const Color(0xFF190C10),
        radio: 10,
        borde: dorado,
      );

      _texto(
        canvas,
        'CATEGORÍA',
        const Rect.fromLTWH(786, 210, 345, 23),
        tamano: 16,
        color: dorado,
      );

      _texto(
        canvas,
        categoria.toUpperCase(),
        const Rect.fromLTWH(786, 236, 345, 50),
        tamano: 33,
        peso: FontWeight.w900,
        lineas: 2,
      );

      // ==========================================
      // DIBUJAR ESTADÍSTICA SELECCIONADA
      // ==========================================

      if (filasExpulsados != null) {
        _dibujarExpulsados(canvas, filasExpulsados);
      } else if (filasGoleo != null) {
        _dibujarGoleo(canvas, filasGoleo);
      } else {
        _dibujarPosiciones(canvas, filas);
      }

      // ==========================================
      // PIE DE LA IMAGEN
      // ÚNICAMENTE FECHA DE ACTUALIZACIÓN
      // ==========================================

      final pie = 370.0 + math.max(1, cantidad) * altoFila;

      _texto(
        canvas,
        'ACTUALIZACIÓN: '
        '${_dos(fecha.day)}/'
        '${_dos(fecha.month)}/'
        '${fecha.year}',
        Rect.fromLTWH(60, pie + 8, ancho - 120, 44),
        tamano: 18,
        color: dorado,
      );

      // ==========================================
      // CONVERTIR A PNG
      // ==========================================

      picture = recorder.endRecording();

      raster = await picture.toImage(pxAncho, pxAlto);

      final bytes = await raster.toByteData(format: ui.ImageByteFormat.png);

      if (bytes == null) {
        throw StateError('No se pudo codificar la imagen PNG.');
      }

      return _ImagenTabla(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        pxAncho,
        pxAlto,
      );
    } finally {
      raster?.dispose();
      picture?.dispose();

      for (final recurso in recursos) {
        recurso.dispose();
      }
    }
  }
}
