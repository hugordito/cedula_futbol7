import 'package:material_ui/material_ui.dart';

import 'arena_estilo.dart';
import 'motor_tablas.dart';

// ==============================================
// MARCADOR ADMINISTRATIVO POR DEFAULT
// ARENA MOUSTACHE
// ==============================================

class MarcadorDefault {
  final int? local;
  final int? visitante;

  const MarcadorDefault._(this.local, this.visitante);

  // Marcador normal calculado automáticamente
  // mediante los goles registrados.

  const MarcadorDefault.automatico() : local = null, visitante = null;

  bool get activo => local != null && visitante != null;

  // ============================================
  // ABRIR VENTANA DE CAPTURA MANUAL
  // ============================================

  static Future<MarcadorDefault?> mostrar({
    required BuildContext context,
    required String nombreLocal,
    required String nombreVisitante,
    required MarcadorDefault actual,
  }) {
    return showDialog<MarcadorDefault>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DialogoMarcadorDefault(
        nombreLocal: nombreLocal,
        nombreVisitante: nombreVisitante,
        actual: actual,
      ),
    );
  }
}

// ==============================================
// DIÁLOGO INDEPENDIENTE
// ==============================================

class _DialogoMarcadorDefault extends StatefulWidget {
  final String nombreLocal;
  final String nombreVisitante;
  final MarcadorDefault actual;

  const _DialogoMarcadorDefault({
    required this.nombreLocal,
    required this.nombreVisitante,
    required this.actual,
  });

  @override
  State<_DialogoMarcadorDefault> createState() =>
      _DialogoMarcadorDefaultState();
}

class _DialogoMarcadorDefaultState extends State<_DialogoMarcadorDefault> {
  static const Color dorado = Color(0xFFE8BD62);

  late final TextEditingController controladorLocal;
  late final TextEditingController controladorVisitante;

  @override
  void initState() {
    super.initState();

    controladorLocal = TextEditingController(
      text: widget.actual.local?.toString() ?? '',
    );

    controladorVisitante = TextEditingController(
      text: widget.actual.visitante?.toString() ?? '',
    );
  }

  // ============================================
  // LEER MARCADOR INTRODUCIDO
  // ============================================

  int? get golesLocal => int.tryParse(controladorLocal.text.trim());

  int? get golesVisitante => int.tryParse(controladorVisitante.text.trim());

  // ============================================
  // VALIDAR RESULTADO CON EL MOTOR ESTADÍSTICO
  // ============================================

  bool get marcadorValido {
    final local = golesLocal;
    final visitante = golesVisitante;

    if (local == null || visitante == null) {
      return false;
    }

    return MotorTablas.marcadorDefaultValido(
      golesLocal: local,
      golesVisitante: visitante,
    );
  }

  String get ganador {
    if (!marcadorValido) return '';

    return golesLocal == 2
        ? widget.nombreLocal.toUpperCase()
        : widget.nombreVisitante.toUpperCase();
  }

  // ============================================
  // CONFIRMAR MARCADOR
  // ============================================

  void aceptar() {
    if (!marcadorValido) return;

    Navigator.pop(context, MarcadorDefault._(golesLocal, golesVisitante));
  }

  // ============================================
  // CANCELAR SIN MODIFICAR EL MARCADOR
  // ============================================

  void cancelar() {
    Navigator.pop(context);
  }

  // ============================================
  // REGRESAR AL MARCADOR AUTOMÁTICO
  // ============================================

  void volverAutomatico() {
    Navigator.pop(context, const MarcadorDefault.automatico());
  }

  // ============================================
  // LIBERAR CONTROLADORES
  // ============================================

  @override
  void dispose() {
    controladorLocal.dispose();
    controladorVisitante.dispose();

    super.dispose();
  }

  // ============================================
  // CAMPOS DEL MARCADOR
  // ============================================

  Widget campoMarcador({
    required String lado,
    required String nombre,
    required TextEditingController controlador,
  }) {
    return Column(
      children: [
        Text(
          lado,
          style: const TextStyle(
            color: dorado,
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),

        const SizedBox(height: 8),

        SizedBox(
          height: 42,
          child: Center(
            child: Text(
              nombre.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),

        const SizedBox(height: 12),

        TextField(
          controller: controlador,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,

          onChanged: (_) {
            setState(() {});
          },

          style: const TextStyle(
            color: dorado,
            fontSize: 34,
            fontWeight: FontWeight.w900,
          ),

          cursorColor: dorado,

          decoration: InputDecoration(
            hintText: '0',

            hintStyle: const TextStyle(color: Colors.white24, fontSize: 34),

            filled: true,
            fillColor: const Color(0xFF100B0D),

            contentPadding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 14,
            ),

            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: dorado, width: 1.3),
            ),

            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: dorado, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  // ============================================
  // BOTONES CORPORATIVOS
  // ============================================

  Widget botonMetalico({
    required String texto,
    required IconData icono,
    required Color color,
    required VoidCallback? accion,
  }) {
    return SizedBox(
      height: 48,
      width: double.infinity,

      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,

        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),

            border: Border.all(
              color: accion == null ? Colors.white24 : color,
              width: 1.3,
            ),

            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF50302E), Color(0xFF2D1B1D), Color(0xFF100B0D)],
            ),
          ),

          child: InkWell(
            onTap: accion,

            splashColor: color.withValues(alpha: 0.20),

            child: Opacity(
              opacity: accion == null ? 0.4 : 1,

              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),

                  child: FittedBox(
                    fit: BoxFit.scaleDown,

                    child: Row(
                      mainAxisSize: MainAxisSize.min,

                      children: [
                        Icon(icono, size: 20, color: color),

                        const SizedBox(width: 8),

                        Text(
                          texto,
                          style: TextStyle(
                            color: color,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ============================================
  // CONTENEDOR DEL MARCADOR
  // ============================================

  Widget marcador() {
    return Container(
      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: const Color(0xFF181519),

        borderRadius: BorderRadius.circular(14),

        border: Border.all(color: dorado.withValues(alpha: 0.65)),
      ),

      child: Row(
        children: [
          Expanded(
            child: campoMarcador(
              lado: 'LOCAL',
              nombre: widget.nombreLocal,
              controlador: controladorLocal,
            ),
          ),

          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),

            child: Text(
              '–',
              style: TextStyle(
                color: dorado,
                fontSize: 30,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),

          Expanded(
            child: campoMarcador(
              lado: 'VISITANTE',
              nombre: widget.nombreVisitante,
              controlador: controladorVisitante,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================
  // AVISO DE RESULTADO VÁLIDO O INCORRECTO
  // ============================================

  Widget avisoMarcador() {
    return Text(
      marcadorValido ? 'GANADOR: $ganador' : 'El marcador debe ser 2-0 o 0-2.',

      textAlign: TextAlign.center,

      style: TextStyle(
        color: marcadorValido ? dorado : const Color(0xFFFFB5A8),

        fontWeight: FontWeight.w900,
        fontSize: 13,
      ),
    );
  }

  // ============================================
  // INFORMACIÓN DEL RESULTADO ADMINISTRATIVO
  // ============================================

  Widget informacion() {
    return Container(
      padding: const EdgeInsets.all(14),

      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),

        borderRadius: BorderRadius.circular(12),

        border: Border.all(color: Colors.white24),
      ),

      child: const Column(
        children: [
          Icon(Icons.info_outline, color: dorado, size: 25),

          SizedBox(height: 8),

          Text(
            'Los goles administrativos contarán '
            'para la tabla de posiciones, pero no '
            'se asignarán a ningún jugador.',

            textAlign: TextAlign.center,

            style: TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
          ),
        ],
      ),
    );
  }

  // ============================================
  // DISEÑO PRINCIPAL DEL DIÁLOGO
  // ============================================

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,

      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),

      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),

        child: Container(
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
                blurRadius: 22,
                offset: Offset(0, 8),
              ),
            ],
          ),

          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),

            child: Column(
              mainAxisSize: MainAxisSize.min,

              crossAxisAlignment: CrossAxisAlignment.stretch,

              children: [
                const Icon(Icons.edit_note, color: dorado, size: 46),

                const SizedBox(height: 12),

                const ArenaTextoMetalico(
                  texto: 'MARCADOR POR DEFAULT',
                  tamano: 22,
                  dorado: true,
                ),

                const SizedBox(height: 12),

                const Text(
                  'Introduce el resultado oficial '
                  'del partido.',

                  textAlign: TextAlign.center,

                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),

                const SizedBox(height: 22),

                marcador(),

                const SizedBox(height: 16),

                avisoMarcador(),

                const SizedBox(height: 16),

                informacion(),

                const SizedBox(height: 22),

                Row(
                  children: [
                    Expanded(
                      child: botonMetalico(
                        texto: 'CANCELAR',
                        icono: Icons.close,
                        color: const Color(0xFFDCE1E8),
                        accion: cancelar,
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: botonMetalico(
                        texto: 'ACEPTAR',
                        icono: Icons.check,
                        color: dorado,

                        accion: marcadorValido ? aceptar : null,
                      ),
                    ),
                  ],
                ),

                // Disponible únicamente cuando
                // ya existe un marcador manual.
                if (widget.actual.activo) ...[
                  const SizedBox(height: 12),

                  botonMetalico(
                    texto: 'VOLVER A MARCADOR AUTOMÁTICO',

                    icono: Icons.restart_alt,

                    color: dorado,

                    accion: volverAutomatico,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
