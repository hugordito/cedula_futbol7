import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'firma_dialog.dart';
import 'bloques_faltas.dart';
import 'selector_torneo_categoria.dart';
import 'arena_estilo.dart';
import 'control_disciplinario.dart';

class CedulaTactil extends StatefulWidget {
  final Map<String, TextEditingController> campos;
  final Map<String, dynamic>? equipoLocal;
  final Map<String, dynamic>? equipoVisitante;

  final List<Map<String, dynamic>> eventos;
  final List<Map<String, dynamic>> shootouts;
  final List<Map<String, dynamic>> faltasBloques;
  final List<Map<String, dynamic>> marcasVisuales;

  final Map<String, String> firmas;

  final VoidCallback onCamposActualizados;

  final ValueChanged<List<Map<String, dynamic>>> onEventosActualizados;

  final ValueChanged<Map<String, String>> onFirmasActualizadas;

  final Future<void> Function() onEditarEquipos;
  final Future<void> Function() onEditarShootouts;
  final String? Function(String lado, int numero)? bloqueoJugador;

  // Marcador administrativo: independiente de los goles individuales.
  final int? golesAdministrativosLocal;
  final int? golesAdministrativosVisitante;
  final Future<void> Function()? onEditarMarcador;

  // Opcional: el historial no proporciona este callback.
  final void Function(String lado, Map<String, dynamic> jugador)?
  onAgregarJugador;
  final ValueChanged<List<Map<String, dynamic>>> onFaltasBloquesActualizadas;
  final ValueChanged<List<Map<String, dynamic>>> onMarcasVisualesActualizadas;

  const CedulaTactil({
    super.key,
    required this.campos,
    required this.equipoLocal,
    required this.equipoVisitante,
    required this.eventos,
    required this.shootouts,
    required this.faltasBloques,
    required this.marcasVisuales,
    required this.firmas,
    required this.onCamposActualizados,
    required this.onEventosActualizados,
    required this.onFirmasActualizadas,
    required this.onEditarEquipos,
    required this.onEditarShootouts,
    this.bloqueoJugador,
    this.golesAdministrativosLocal,
    this.golesAdministrativosVisitante,
    this.onEditarMarcador,
    this.onAgregarJugador,
    required this.onFaltasBloquesActualizadas,
    required this.onMarcasVisualesActualizadas,
  });

  @override
  State<CedulaTactil> createState() => _CedulaTactilState();
}

class _CedulaTactilState extends State<CedulaTactil> {
  static const int maxJugadores = 20;
  static const List<String> clavesFirmas = [
    'firmaLocal',
    'firmaArbitro1',
    'firmaArbitro2',
    'firmaAsistente',
    'firmaCronometrista',
    'firmaVisitante',
  ];

  static const List<String> titulosFirmas = [
    'FIRMA LOCAL',
    'ÁRBITRO 1',
    'ÁRBITRO 2',
    'ARB. ASISTENTE',
    'CRONOMETRISTA',
    'FIRMA VISITANTE',
  ];

  bool get porDefault =>
      widget.golesAdministrativosLocal != null &&
      widget.golesAdministrativosVisitante != null;

  int get marcadorLocal =>
      porDefault ? widget.golesAdministrativosLocal! : contar('local', 'gol');

  int get marcadorVisitante => porDefault
      ? widget.golesAdministrativosVisitante!
      : contar('visitante', 'gol');

  String dato(String clave) {
    return widget.campos[clave]?.text.trim() ?? '';
  }

  Map<String, dynamic>? equipo(String lado) {
    return lado == 'local' ? widget.equipoLocal : widget.equipoVisitante;
  }

  List<Map<String, dynamic>> jugadores(String lado) {
    final lista = (equipo(lado)?['jugadores'] as List?) ?? [];

    return lista.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  List<Map<String, dynamic>> eventosDe(String lado, String tipo) {
    return widget.eventos
        .where((item) => item['lado'] == lado && item['tipo'] == tipo)
        .toList();
  }

  int contar(String lado, String tipo, {int? numero}) {
    final eventosRegistrados = widget.eventos.where((item) {
      if (item['lado'] != lado || item['tipo'] != tipo) {
        return false;
      }

      if (numero == null) return true;

      return int.tryParse(item['numero'].toString()) == numero;
    }).length;

    if (tipo != 'falta') {
      return eventosRegistrados;
    }

    final nuevasFaltas = widget.faltasBloques.where((item) {
      if (item['lado'] != lado) {
        return false;
      }

      if (numero == null) return true;

      return int.tryParse(item['numero'].toString()) == numero;
    }).length;

    return eventosRegistrados + nuevasFaltas;
  }

  void aviso(String texto) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  // =========================================
  // EDITAR DATOS GENERALES TOCANDO LA HOJA
  // =========================================

  // Esperar también la animación de salida del modal antes de cambiar
  // la hoja o abrir otro diálogo. Los campos se administran en el modal.
  Future<T?> _dialogoSeguro<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) async {
    ModalRoute<dynamic>? ruta;
    final resultado = await showDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogo) {
        ruta = ModalRoute.of(dialogo);
        return builder(dialogo);
      },
    );
    final cerrando = ruta;
    if (cerrando != null) await cerrando.completed;
    return resultado;
  }

  Future<T?> _modalSeguro<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = false,
  }) async {
    ModalRoute<dynamic>? ruta;
    final resultado = await showModalBottomSheet<T>(
      context: context,
      isScrollControlled: isScrollControlled,
      builder: (modal) {
        ruta = ModalRoute.of(modal);
        return builder(modal);
      },
    );
    final cerrando = ruta;
    if (cerrando != null) await cerrando.completed;
    return resultado;
  }

  Future<void> editarCampo(String clave, String titulo) async {
    if (clave == 'torneo' || clave == 'categoria') {
      await SelectorTorneoCategoria.seleccionar(
        context: context,
        campos: widget.campos,
        onCamposActualizados: widget.onCamposActualizados,
        desdeCategoria: clave == 'categoria',
      );
      return;
    }

    final textoInicial = dato(clave);
    var textoEditado = textoInicial;

    final resultado = await _dialogoSeguro<String>(
      context: context,
      builder: (dialogo) => AlertDialog(
        title: Text('Editar $titulo'),
        scrollable: true,
        content: TextFormField(
          initialValue: textoInicial,
          onChanged: (valor) => textoEditado = valor,
          autofocus: true,
          maxLines: clave == 'observaciones' ? 4 : 1,
          decoration: InputDecoration(
            labelText: titulo,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogo);
            },
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogo, textoEditado);
            },
            child: const Text('GUARDAR'),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (resultado != null) {
      widget.campos[clave]?.text = resultado.trim();
      widget.onCamposActualizados();
    }
  }

  // =========================================
  // FIRMAS DIGITALES
  // =========================================

  Uint8List? obtenerImagenFirma(String clave) {
    final texto = widget.firmas[clave];

    if (texto == null || texto.isEmpty) {
      return null;
    }

    try {
      return base64Decode(texto);
    } catch (_) {
      return null;
    }
  }

  Future<void> editarFirma(String clave, String titulo) async {
    final firmaAnterior = obtenerImagenFirma(clave);

    if (firmaAnterior != null) {
      final accion = await _modalSeguro<String>(
        context: context,
        builder: (modal) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.draw),
                title: const Text('FIRMAR DE NUEVO'),
                onTap: () {
                  Navigator.pop(modal, 'reemplazar');
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('ELIMINAR FIRMA'),
                onTap: () {
                  Navigator.pop(modal, 'eliminar');
                },
              ),
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('CANCELAR'),
                onTap: () {
                  Navigator.pop(modal, 'cancelar');
                },
              ),
            ],
          ),
        ),
      );

      if (!mounted) return;

      if (accion == 'eliminar') {
        final nuevasFirmas = Map<String, String>.from(widget.firmas);

        nuevasFirmas.remove(clave);

        widget.onFirmasActualizadas(nuevasFirmas);
        aviso('Firma eliminada');
        return;
      }

      if (accion != 'reemplazar') {
        return;
      }
    }

    if (!mounted) return;

    final imagen = await FirmaDialog.abrir(
      context,
      titulo: titulo,
      firmaAnterior: firmaAnterior,
    );

    if (!mounted || imagen == null) {
      return;
    }

    final nuevasFirmas = Map<String, String>.from(widget.firmas);

    nuevasFirmas[clave] = base64Encode(imagen);

    widget.onFirmasActualizadas(nuevasFirmas);

    aviso('Firma guardada en la cédula');
  }

  Widget casillaFirma(String clave, String titulo) {
    final imagen = obtenerImagenFirma(clave);

    return Expanded(
      child: InkWell(
        onTap: () => editarFirma(clave, titulo),
        child: Container(
          height: 93,
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: imagen == null ? const Color(0xFFF1F8F3) : Colors.white,
            border: Border.all(color: Colors.black87),
          ),
          child: Column(
            children: [
              Expanded(
                child: imagen == null
                    ? const Center(
                        child: Icon(Icons.draw, size: 23, color: Colors.green),
                      )
                    : Image.memory(
                        imagen,
                        fit: BoxFit.contain,
                        width: double.infinity,
                      ),
              ),
              const SizedBox(height: 3),
              Text(
                titulo,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget panelFirmas() {
    return Column(
      children: [
        seccion('FIRMAS DEL PARTIDO'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < clavesFirmas.length; i++)
              casillaFirma(clavesFirmas[i], titulosFirmas[i]),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Toca cualquier recuadro para firmar.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, color: Colors.black54),
        ),
      ],
    );
  }

  // =========================================
  // REGISTRO TACTIL DE ACONTECIMIENTOS
  // =========================================

  String? bloqueo(String lado, int? numero) =>
      numero == null ? null : widget.bloqueoJugador?.call(lado, numero);

  String? bloqueoFila(
    String lado,
    List<Map<String, dynamic>> plantilla,
    int i,
  ) => i < plantilla.length
      ? bloqueo(lado, int.tryParse('${plantilla[i]['numero']}'))
      : null;

  List<Map<String, dynamic>> eventosConCambio(
    Map<String, dynamic>? existente,
    Map<String, dynamic> respuesta,
  ) {
    final lista = List<Map<String, dynamic>>.of(widget.eventos);
    final indice = existente == null ? -1 : lista.indexOf(existente);
    if (existente != null && indice < 0) {
      throw const FormatException('El registro cambió. Vuelve a intentarlo.');
    }
    if (respuesta['_eliminar'] == true) {
      if (indice >= 0) lista.removeAt(indice);
    } else if (indice >= 0) {
      lista[indice] = respuesta;
    } else {
      lista.add(respuesta);
    }
    return ControlDisciplinario.reconciliarTarjetas(lista);
  }

  Future<String?> motivoRoja(Map<String, dynamic> roja) async {
    final form = GlobalKey<FormState>();
    var texto = (roja['causa'] ?? '').toString();
    return _dialogoSeguro<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogo) => AlertDialog(
        scrollable: true,
        title: const Text('ROJA POR DOBLE AMARILLA'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('#${roja['numero']} - ${roja['jugador']}'),
              Text('${roja['periodo']} · Min. ${roja['minuto']}'),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: texto,
                autofocus: true,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Motivo de la expulsión',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => texto = v.trim(),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Indica el motivo de la expulsión.'
                    : null,
              ),
              const SizedBox(height: 8),
              const Text(
                'Para cambiar el jugador o anular esta roja, corrige las amarillas.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogo),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            onPressed: () {
              if (form.currentState?.validate() ?? false) {
                Navigator.pop(dialogo, texto.trim());
              }
            },
            child: const Text('GUARDAR ROJA'),
          ),
        ],
      ),
    );
  }

  Future<void> editarEvento(
    String lado,
    String tipo, {
    Map<String, dynamic>? existente,
    int? numeroInicial,
    bool elegirTipoTarjeta = false,
  }) async {
    if (porDefault && (tipo == 'gol' || existente?['tipo'] == 'gol')) {
      aviso(
        'El partido está registrado por default. '
        'Vuelve al marcador automático para registrar goles.',
      );
      return;
    }

    final idEquipoInicial = equipo(lado)?['id'];
    final numeroAnterior = int.tryParse('${existente?['numero']}');
    final impedimento = bloqueo(lado, numeroAnterior ?? numeroInicial);
    if (impedimento != null && existente == null) {
      aviso(impedimento);
      return;
    }
    if (existente != null && ControlDisciplinario.rojaDerivada(existente)) {
      if (impedimento != null) {
        aviso(impedimento);
        return;
      }
      final motivo = await motivoRoja(existente);
      if (!mounted || motivo == null || equipo(lado)?['id'] != idEquipoInicial) {
        return;
      }
      try {
        widget.onEventosActualizados(
          eventosConCambio(existente, {...existente, 'causa': motivo}),
        );
      } on FormatException catch (e) {
        aviso(e.message);
      }
      return;
    }
    final plantilla = jugadores(lado)
        .where((j) => bloqueo(lado, int.tryParse('${j['numero']}')) == null)
        .toList();

    if (plantilla.isEmpty && existente == null) {
      aviso('No hay jugadores habilitados para registrar acontecimientos.');
      return;
    }

    String tipoSeleccionado = existente?['tipo']?.toString() ?? tipo;

    String periodo = existente?['periodo']?.toString() ?? 'Primer medio';

    int? numeroSeleccionado =
        int.tryParse(existente?['numero']?.toString() ?? '') ?? numeroInicial;

    final numerosValidos = plantilla
        .map((jugador) => int.tryParse(jugador['numero'].toString()))
        .whereType<int>()
        .toSet();

    if (!numerosValidos.contains(numeroSeleccionado)) {
      numeroSeleccionado = null;
    }

    final minutoInicial = existente?['minuto']?.toString() ?? '';
    var minutoTexto = minutoInicial;
    var causaTexto = existente?['causa']?.toString() ?? '';

    String? error;

    final respuesta = await _modalSeguro<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (modal) => StatefulBuilder(
        builder: (modal, actualizarModal) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                MediaQuery.of(modal).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${existente == null ? 'REGISTRAR' : 'EDITAR'} '
                    '${tipoSeleccionado.toUpperCase()}',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(lado == 'local' ? 'EQUIPO LOCAL' : 'EQUIPO VISITANTE'),
                  const SizedBox(height: 18),

                  if (elegirTipoTarjeta) ...[
                    const Text('Tipo de tarjeta'),
                    DropdownButton<String>(
                      value: tipoSeleccionado,
                      isExpanded: true,
                      items: const [
                        DropdownMenuItem(
                          value: 'amarilla',
                          child: Text('Amarilla'),
                        ),
                        DropdownMenuItem(value: 'roja', child: Text('Roja')),
                      ],
                      onChanged: (valor) {
                        if (valor == null) return;
                        actualizarModal(() {
                          tipoSeleccionado = valor;
                        });
                      },
                    ),
                  ],

                  const Text('Jugador'),
                  DropdownButton<int>(
                    value: numeroSeleccionado,
                    isExpanded: true,
                    hint: const Text('Selecciona un jugador'),
                    items: plantilla.map((jugador) {
                      final numero = int.parse(jugador['numero'].toString());

                      return DropdownMenuItem<int>(
                        value: numero,
                        child: Text('#$numero - ${jugador['nombre']}'),
                      );
                    }).toList(),
                    onChanged: (valor) {
                      actualizarModal(() {
                        numeroSeleccionado = valor;
                        error = null;
                      });
                    },
                  ),

                  const SizedBox(height: 12),
                  const Text('Periodo'),
                  DropdownButton<String>(
                    value: periodo,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(
                        value: 'Primer medio',
                        child: Text('Primer medio'),
                      ),
                      DropdownMenuItem(
                        value: 'Segundo medio',
                        child: Text('Segundo medio'),
                      ),
                    ],
                    onChanged: (valor) {
                      if (valor == null) return;
                      actualizarModal(() {
                        periodo = valor;
                      });
                    },
                  ),

                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: minutoInicial,
                    onChanged: (valor) => minutoTexto = valor,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Minuto',
                      border: OutlineInputBorder(),
                    ),
                  ),

                  if (tipoSeleccionado == 'amarilla' ||
                      tipoSeleccionado == 'roja') ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      initialValue: causaTexto,
                      onChanged: (valor) => causaTexto = valor,
                      decoration: const InputDecoration(
                        labelText: 'Causa de la tarjeta',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],

                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  ],

                  const SizedBox(height: 20),

                  ElevatedButton.icon(
                    icon: const Icon(Icons.check),
                    label: const Text('GUARDAR REGISTRO'),
                    onPressed: () {
                      final valorMinuto = int.tryParse(minutoTexto.trim());

                      if (numeroSeleccionado == null ||
                          valorMinuto == null ||
                          valorMinuto < 0) {
                        actualizarModal(() {
                          error =
                              'Selecciona jugador y '
                              'escribe un minuto válido.';
                        });
                        return;
                      }

                      if ((tipoSeleccionado == 'amarilla' ||
                              tipoSeleccionado == 'roja') &&
                          causaTexto.trim().isEmpty) {
                        actualizarModal(() {
                          error = 'Indica la causa de la tarjeta.';
                        });
                        return;
                      }

                      final coincidencias = plantilla.where(
                        (jugador) =>
                            int.tryParse(jugador['numero'].toString()) ==
                            numeroSeleccionado,
                      );

                      if (coincidencias.isEmpty) {
                        return;
                      }

                      final jugador = coincidencias.first;

                      final candidato = <String, dynamic>{
                        'tipo': tipoSeleccionado,
                        'lado': lado,
                        'equipoId': equipo(lado)?['id'].toString(),
                        'numero': numeroSeleccionado,
                        'jugador': jugador['nombre'].toString(),
                        'periodo': periodo,
                        'minuto': valorMinuto,
                        'causa':
                            tipoSeleccionado == 'amarilla' ||
                                tipoSeleccionado == 'roja'
                            ? causaTexto.trim()
                            : '',
                      };
                      final impedimento = bloqueo(lado, numeroSeleccionado);
                      if (impedimento != null) {
                        actualizarModal(() => error = impedimento);
                        return;
                      }
                      try {
                        eventosConCambio(existente, candidato);
                      } on FormatException catch (e) {
                        actualizarModal(() => error = e.message);
                        return;
                      }
                      Navigator.pop(modal, candidato);
                    },
                  ),

                  if (existente != null)
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                      label: const Text('ELIMINAR ESTE REGISTRO'),
                      onPressed: () {
                        Navigator.pop(modal, {'_eliminar': true});
                      },
                    ),

                  TextButton(
                    onPressed: () {
                      Navigator.pop(modal);
                    },
                    child: const Text('CANCELAR'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (!mounted ||
        respuesta == null ||
        equipo(lado)?['id'] != idEquipoInicial) {
      return;
    }

    if (porDefault && respuesta['tipo'] == 'gol') {
      aviso('Un partido por default no admite goles individuales.');
      return;
    }

    try {
      final actualizados = eventosConCambio(existente, respuesta);
      final anteriores = widget.eventos
          .where(ControlDisciplinario.rojaDerivada)
          .map(ControlDisciplinario.clave)
          .toSet();
      final nuevas = actualizados
          .where(ControlDisciplinario.rojaDerivada)
          .map(ControlDisciplinario.clave)
          .toSet();
      final idEquipo = equipo(lado)?['id'];
      for (final roja in actualizados.where(
        ControlDisciplinario.rojaDerivada,
      )) {
        if (anteriores.contains(ControlDisciplinario.clave(roja))) continue;
        final motivo = await motivoRoja(roja);
        if (!mounted || equipo(lado)?['id'] != idEquipo) return;
        if (motivo != null) roja['causa'] = motivo;
      }
      widget.onEventosActualizados(actualizados);
      if (anteriores.difference(nuevas).isNotEmpty) {
        aviso('Roja por doble amarilla retirada tras corregir las tarjetas.');
      } else if (actualizados.any(
        (e) =>
            ControlDisciplinario.rojaDerivada(e) &&
            (e['causa'] ?? '').toString().trim().isEmpty,
      )) {
        aviso('Completa el motivo de la roja antes de guardar la cédula.');
      }
    } on FormatException catch (e) {
      aviso(e.message);
    }
  }

  String periodoCorto(dynamic valor) {
    if (valor == 'Primer medio') return '1';
    if (valor == 'Segundo medio') return '2';
    return valor?.toString() ?? '';
  }

  // =========================================
  // CELDAS TACTILES
  // =========================================

  Widget celda(
    String texto, {
    bool negrita = false,
    TextAlign alineacion = TextAlign.center,
    VoidCallback? tocar,
    String? suspendido,
    bool mostrarCandado = false,
  }) {
    return InkWell(
      onTap: suspendido == null ? tocar : () => aviso(suspendido),
      child: Container(
        constraints: const BoxConstraints(minHeight: 24),
        alignment: Alignment.center,
        color: suspendido != null
            ? const Color(0xFFFFDADA)
            : tocar == null
            ? null
            : const Color(0xFFEAF7EE),
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: suspendido != null && mostrarCandado
            ? Tooltip(
                message: suspendido,
                child: const Icon(
                  Icons.lock,
                  size: 12,
                  color: Color(0xFFA51010),
                ),
              )
            : Text(
                texto,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: alineacion,
                style: TextStyle(
                  fontSize: 9,
                  color: suspendido == null
                      ? Colors.black
                      : const Color(0xFFA51010),
                  fontWeight: negrita || suspendido != null
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
      ),
    );
  }

  Widget encabezadoDato(String etiqueta, String clave) {
    return Expanded(
      child: InkWell(
        onTap: () => editarCampo(clave, etiqueta),
        child: Container(
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F8F3),
            border: Border.all(color: Colors.black87),
          ),
          child: Column(
            children: [
              Text(
                etiqueta,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Colors.black,
                ),
              ),
              const Divider(height: 8, color: Colors.black54),
              Text(
                dato(clave).isEmpty ? 'TOCAR' : dato(clave),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Colors.black),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget tituloTabla(String texto, {VoidCallback? tocar}) {
    return InkWell(
      onTap: tocar,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: tocar == null ? Colors.white : const Color(0xFFEAF7EE),
          border: Border.all(color: Colors.black87),
        ),
        child: Text(
          texto,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Colors.black,
          ),
        ),
      ),
    );
  }

  // =========================================
  // ENCABEZADO CON LOGOTIPOS FIJOS
  // =========================================

  Widget encabezado() {
    return Column(
      children: [
        SizedBox(
          height: 108,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 112,
                height: 105,
                child: Image.asset(
                  'assets/ui/logo_arena.png',
                  fit: BoxFit.contain,
                ),
              ),
              const Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'ACTA DE JUEGO FÚTBOL 7',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: Colors.black,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'CÉDULA DIGITAL INTERACTIVA',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10, color: Colors.black),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 112,
                height: 105,
                child: Image.asset(
                  'assets/ui/logo_arbitros.png',
                  fit: BoxFit.contain,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            encabezadoDato('CIUDAD', 'ciudad'),
            encabezadoDato('TORNEO', 'torneo'),
            encabezadoDato('RAMA', 'rama'),
            encabezadoDato('CATEGORÍA', 'categoria'),
          ],
        ),
        Row(
          children: [
            encabezadoDato('CANCHA', 'cancha'),
            encabezadoDato('FECHA', 'fecha'),
            encabezadoDato('HORA', 'hora'),
            encabezadoDato('JORNADA', 'jornada'),
          ],
        ),
        Row(children: [encabezadoDato('ÁRBITRO', 'arbitro')]),
      ],
    );
  }

  // =========================================
  // 20 JUGADORES POR EQUIPO
  // =========================================

  // ALTA TÁCTIL DE JUGADORES EN FILAS VACÍAS.
  VoidCallback? tocarFilaVacia(String lado, int indice, int cantidad) {
    if (indice < cantidad ||
        equipo(lado) == null ||
        widget.onAgregarJugador == null) {
      return null;
    }
    return () => agregarJugadorTactil(lado);
  }

  Future<void> agregarJugadorTactil(String lado) async {
    final seleccionado = equipo(lado);
    final alta = widget.onAgregarJugador;
    if (seleccionado == null || alta == null) return;
    final id = seleccionado['id']?.toString();
    final plantilla = jugadores(lado);
    if (plantilla.length >= maxJugadores) {
      aviso('El equipo ya tiene 20 jugadores.');
      return;
    }
    final form = GlobalKey<FormState>();
    String numeroTexto = '';
    String nombre = '';
    const dorado = ArenaColores.dorado;
    const claro = Color(0xFFF3E9DF);
    const error = Color(0xFFFFAAA5);

    InputDecoration decoracion(String ayuda, IconData icono) {
      OutlineInputBorder borde(Color color, {double ancho = 1}) =>
          OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: color, width: ancho),
          );
      return InputDecoration(
        hintText: ayuda,
        hintStyle: const TextStyle(color: Color(0xFFAC9E9B)),
        prefixIcon: Icon(icono, color: dorado, size: 22),
        filled: true,
        fillColor: const Color(0xFF171316),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 16,
        ),
        counterText: '',
        border: borde(const Color(0xFF806747)),
        enabledBorder: borde(const Color(0xFF806747)),
        focusedBorder: borde(dorado, ancho: 1.8),
        errorBorder: borde(error),
        focusedErrorBorder: borde(error, ancho: 1.8),
        errorStyle: const TextStyle(color: error),
        errorMaxLines: 2,
      );
    }

    final respuesta = await _dialogoSeguro<Map<String, dynamic>>(
      context: context,
      builder: (dialogo) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 490),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF59181C),
                  Color(0xFF251519),
                  Color(0xFF120D10),
                ],
              ),
              border: Border.all(color: dorado, width: 1.4),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.person_add, color: dorado, size: 42),
                    const SizedBox(height: 10),
                    const ArenaTextoMetalico(
                      texto: 'AGREGAR JUGADOR',
                      tamano: 23,
                      dorado: true,
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF191316),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF806747)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.shield, color: dorado, size: 29),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lado.toUpperCase(),
                                  style: const TextStyle(
                                    color: dorado,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${seleccionado['nombre']}'.toUpperCase(),
                                  style: const TextStyle(
                                    color: claro,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${plantilla.length}/$maxJugadores',
                            style: const TextStyle(
                              color: dorado,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'NÚMERO DE CAMISETA',
                      style: TextStyle(
                        color: dorado,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      maxLength: 2,
                      cursorColor: dorado,
                      style: const TextStyle(
                        color: claro,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                      decoration: decoracion('Del 1 al 99', Icons.tag),
                      onChanged: (valor) => numeroTexto = valor.trim(),
                      validator: (valor) {
                        final numero = int.tryParse(valor?.trim() ?? '');
                        if (numero == null || numero < 1 || numero > 99) {
                          return 'Número del 1 al 99.';
                        }
                        if (plantilla.any(
                          (j) => int.tryParse('${j['numero']}') == numero,
                        )) {
                          return 'Ese número ya está registrado.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'NOMBRE DEL JUGADOR',
                      style: TextStyle(
                        color: dorado,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      cursorColor: dorado,
                      style: const TextStyle(color: claro, fontSize: 16),
                      decoration: decoracion(
                        'Escribe el nombre',
                        Icons.person_outline,
                      ),
                      onChanged: (valor) => nombre = valor.trim(),
                      validator: (valor) => (valor?.trim().isEmpty ?? true)
                          ? 'Escribe el nombre del jugador.'
                          : null,
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF241C1C),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF6B5035)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.info_outline, color: dorado, size: 20),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Se añadirá al equipo al guardar definitivamente la cédula.',
                              style: TextStyle(
                                color: claro,
                                fontSize: 12,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: claro,
                              side: const BorderSide(color: Color(0xFF9D8B85)),
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => Navigator.pop(dialogo),
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'CANCELAR',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: dorado,
                              foregroundColor: const Color(0xFF241418),
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () {
                              if (!(form.currentState?.validate() ?? false)) {
                                return;
                              }
                              Navigator.pop(dialogo, <String, dynamic>{
                                'numero': int.parse(numeroTexto),
                                'nombre': nombre,
                              });
                            },
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.person_add, size: 19),
                                  SizedBox(width: 7),
                                  Text(
                                    'AGREGAR',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
      ),
    );
    if (!mounted ||
        respuesta == null ||
        equipo(lado)?['id']?.toString() != id) {
      return;
    }
    alta(lado, respuesta);
  }

  Widget tablaJugadores(String lado) {
    final plantilla = jugadores(lado);

    return Column(
      children: [
        tituloTabla(
          '${lado.toUpperCase()}: '
          '${equipo(lado)?['nombre'] ?? 'SIN SELECCIONAR'}',
          tocar: widget.onEditarEquipos,
        ),
        const SizedBox(height: 3),
        Table(
          border: TableBorder.all(color: Colors.black54, width: 0.7),
          columnWidths: const {
            0: FlexColumnWidth(0.07),
            1: FlexColumnWidth(0.09),
            2: FlexColumnWidth(0.40),
            3: FlexColumnWidth(0.11),
            4: FlexColumnWidth(0.11),
            5: FlexColumnWidth(0.10),
            6: FlexColumnWidth(0.12),
          },
          children: [
            TableRow(
              children: [
                celda('Ini', negrita: true),
                celda('#', negrita: true),
                celda('NOMBRE', negrita: true),
                celda('G', negrita: true),
                celda('Am', negrita: true),
                celda('R', negrita: true),
                celda('F', negrita: true),
              ],
            ),
            for (int i = 0; i < maxJugadores; i++)
              TableRow(
                children: [
                  celda(
                    '${i + 1}',
                    suspendido: bloqueoFila(lado, plantilla, i),
                    tocar: tocarFilaVacia(lado, i, plantilla.length),
                  ),
                  celda(
                    i < plantilla.length ? '${plantilla[i]['numero']}' : '',
                    suspendido: bloqueoFila(lado, plantilla, i),
                    tocar: tocarFilaVacia(lado, i, plantilla.length),
                  ),
                  celda(
                    i < plantilla.length
                        ? '${plantilla[i]['nombre']}${bloqueoFila(lado, plantilla, i) != null ? ' · SUSP.' : ''}'
                        : '',
                    suspendido: bloqueoFila(lado, plantilla, i),
                    alineacion: TextAlign.left,
                    tocar: i < plantilla.length
                        ? () => editarEvento(
                            lado,
                            'gol',
                            numeroInicial: int.tryParse(
                              '${plantilla[i]['numero']}',
                            ),
                          )
                        : tocarFilaVacia(lado, i, plantilla.length),
                  ),
                  for (final tipo in ['gol', 'amarilla', 'roja', 'falta'])
                    celda(
                      i < plantilla.length
                          ? '${contar(lado, tipo, numero: int.tryParse('${plantilla[i]['numero']}'))}'
                          : '',
                      suspendido: bloqueoFila(lado, plantilla, i),
                      mostrarCandado: true,
                      tocar: i < plantilla.length
                          ? () => editarEvento(
                              lado,
                              tipo,
                              numeroInicial: int.tryParse(
                                '${plantilla[i]['numero']}',
                              ),
                              elegirTipoTarjeta:
                                  tipo == 'amarilla' || tipo == 'roja',
                            )
                          : tocarFilaVacia(lado, i, plantilla.length),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  // =========================================
  // GOLES
  // =========================================

  Widget tablaGoles(String lado) {
    final goles = eventosDe(lado, 'gol');

    final necesarios = (goles.length + 8) ~/ 9;
    final bloques = necesarios < 2 ? 2 : necesarios;

    Widget casillaGol(int indice, String datoCelda) {
      final existe = indice < goles.length;
      final gol = existe ? goles[indice] : null;

      String texto;

      if (!existe) {
        texto = datoCelda == 'jug' ? '+' : '';
      } else if (datoCelda == 'jug') {
        texto = '${gol!['numero']}';
      } else if (datoCelda == 'periodo') {
        texto = periodoCorto(gol!['periodo']);
      } else {
        texto = '${gol!['minuto']}';
      }

      return celda(
        texto,
        tocar: () => editarEvento(lado, 'gol', existente: gol),
      );
    }

    return Column(
      children: [
        tituloTabla(
          'GOLES - ${lado.toUpperCase()}',
          tocar: () => editarEvento(lado, 'gol'),
        ),
        for (int bloque = 0; bloque < bloques; bloque++)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Table(
              border: TableBorder.all(color: Colors.black54, width: 0.6),
              columnWidths: const {0: FlexColumnWidth(1.5)},
              children: [
                TableRow(
                  children: [
                    celda('N.º', negrita: true),
                    for (int i = 0; i < 9; i++)
                      celda('${bloque * 9 + i + 1}', negrita: true),
                  ],
                ),
                TableRow(
                  children: [
                    celda(
                      'JUG.',
                      negrita: true,
                      tocar: () => editarEvento(lado, 'gol'),
                    ),
                    for (int i = 0; i < 9; i++)
                      casillaGol(bloque * 9 + i, 'jug'),
                  ],
                ),
                TableRow(
                  children: [
                    celda('PER.', negrita: true),
                    for (int i = 0; i < 9; i++)
                      casillaGol(bloque * 9 + i, 'periodo'),
                  ],
                ),
                TableRow(
                  children: [
                    celda('MIN.', negrita: true),
                    for (int i = 0; i < 9; i++)
                      casillaGol(bloque * 9 + i, 'minuto'),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  // =========================================
  // FALTAS
  // =========================================

  Widget panelFaltas(String lado) {
    final faltas = eventosDe(lado, 'falta');

    final primero = faltas.where((e) => e['periodo'] == 'Primer medio').length;

    final segundo = faltas.where((e) => e['periodo'] == 'Segundo medio').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tituloTabla(
          'FALTAS - ${lado.toUpperCase()} · TOCAR',
          tocar: () => editarEvento(lado, 'falta'),
        ),
        Padding(
          padding: const EdgeInsets.all(6),
          child: Text(
            '1.º tiempo: $primero   '
            '2.º tiempo: $segundo   '
            'Total: ${faltas.length}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: Colors.black),
          ),
        ),
        for (final falta in faltas)
          InkWell(
            onTap: () => editarEvento(lado, 'falta', existente: falta),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Text(
                '#${falta['numero']} · '
                'Periodo ${periodoCorto(falta['periodo'])} · '
                'Min. ${falta['minuto']}',
                style: const TextStyle(fontSize: 10, color: Colors.black),
              ),
            ),
          ),
      ],
    );
  }

  // =========================================
  // TARJETAS
  // =========================================

  Widget panelTarjetas(String lado) {
    final tarjetas = widget.eventos
        .where(
          (e) =>
              e['lado'] == lado &&
              (e['tipo'] == 'amarilla' || e['tipo'] == 'roja'),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tituloTabla(
          'TARJETAS - ${lado.toUpperCase()} · TOCAR',
          tocar: () => editarEvento(lado, 'amarilla', elegirTipoTarjeta: true),
        ),
        Padding(
          padding: const EdgeInsets.all(6),
          child: Text(
            'Amarillas: ${contar(lado, 'amarilla')}  '
            'Rojas: ${contar(lado, 'roja')}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, color: Colors.black),
          ),
        ),
        for (final tarjeta in tarjetas)
          InkWell(
            onTap: () => editarEvento(
              lado,
              tarjeta['tipo'].toString(),
              existente: tarjeta,
              elegirTipoTarjeta: true,
            ),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Text(
                '${tarjeta['tipo'] == 'amarilla' ? 'AM' : 'R'} '
                '#${tarjeta['numero']} · '
                'Min. ${tarjeta['minuto']} · '
                '${tarjeta['causa']}',
                style: const TextStyle(fontSize: 10, color: Colors.black),
              ),
            ),
          ),
      ],
    );
  }

  // =========================================
  // SHOOT OUTS
  // =========================================

  Widget tablaShootouts(String lado) {
    final lista = widget.shootouts.where((e) => e['lado'] == lado).toList();

    final aciertos = lista.where((e) => e['resultado'] == 'gol').length;

    return Column(
      children: [
        tituloTabla(
          'SHOOT OUT - ${lado.toUpperCase()} · TOCAR',
          tocar: widget.onEditarShootouts,
        ),
        Table(
          border: TableBorder.all(color: Colors.black54),
          children: [
            TableRow(
              children: [
                celda('N.º'),
                for (int i = 1; i <= 8; i++) celda('$i'),
              ],
            ),
            TableRow(
              children: [
                celda('JUG.', tocar: widget.onEditarShootouts),
                for (int i = 0; i < 8; i++)
                  celda(
                    i < lista.length ? '${lista[i]['numero']}' : '+',
                    tocar: widget.onEditarShootouts,
                  ),
              ],
            ),
            TableRow(
              children: [
                celda('G/F'),
                for (int i = 0; i < 8; i++)
                  celda(
                    i < lista.length
                        ? (lista[i]['resultado'] == 'gol' ? 'G' : 'F')
                        : '',
                    tocar: widget.onEditarShootouts,
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          'Aciertos: $aciertos de ${lista.length}',
          style: const TextStyle(fontSize: 10, color: Colors.black),
        ),
      ],
    );
  }

  // =========================================
  // CUERPO TECNICO
  // =========================================

  Widget cuerpoTecnico(String lado) {
    final esLocal = lado == 'local';

    final claveDt = esLocal ? 'dtLocal' : 'dtVisitante';

    final claveAt = esLocal ? 'atLocal' : 'atVisitante';

    return Container(
      decoration: BoxDecoration(border: Border.all(color: Colors.black54)),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            ListTile(
              dense: true,
              title: Text(
                'D.T.: '
                '${dato(claveDt).isEmpty ? 'TOCAR' : dato(claveDt)}',
                style: const TextStyle(fontSize: 10, color: Colors.black),
              ),
              onTap: () => editarCampo(
                claveDt,
                'D.T. ${esLocal ? 'local' : 'visitante'}',
              ),
            ),
            ListTile(
              dense: true,
              title: Text(
                'A.T.: '
                '${dato(claveAt).isEmpty ? 'TOCAR' : dato(claveAt)}',
                style: const TextStyle(fontSize: 10, color: Colors.black),
              ),
              onTap: () => editarCampo(
                claveAt,
                'A.T. ${esLocal ? 'local' : 'visitante'}',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget seccion(String titulo) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        titulo,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Colors.black,
        ),
      ),
    );
  }

  Widget dosColumnas(Widget local, Widget visitante) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: local),
        const SizedBox(width: 12),
        Expanded(child: visitante),
      ],
    );
  }

  Widget marcador() {
    final textoMarcador = Text(
      '$marcadorLocal - $marcadorVisitante',
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.bold,
        color: Colors.black,
      ),
    );

    return Row(
      children: [
        Expanded(
          child: tituloTabla(
            '${widget.equipoLocal?['nombre'] ?? 'LOCAL'}',
            tocar: widget.onEditarEquipos,
          ),
        ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onEditarMarcador,
          child: Container(
            width: 95,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.black87),
            ),
            child: porDefault
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      textoMarcador,
                      const Text(
                        'POR DEFAULT',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w900,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  )
                : textoMarcador,
          ),
        ),
        Expanded(
          child: tituloTabla(
            '${widget.equipoVisitante?['nombre'] ?? 'VISITANTE'}',
            tocar: widget.onEditarEquipos,
          ),
        ),
      ],
    );
  }

  Widget observaciones() {
    return InkWell(
      onTap: () => editarCampo('observaciones', 'Observaciones'),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 85),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F8F3),
          border: Border.all(color: Colors.black87),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'OBSERVACIONES · TOCAR PARA ESCRIBIR',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              dato('observaciones'),
              style: const TextStyle(fontSize: 10, color: Colors.black),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================
  // HOJA VERTICAL COMPLETA
  // =========================================

  Widget hoja(double ancho) {
    return Container(
      width: ancho,
      constraints: BoxConstraints(minHeight: ancho * 1.41),
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.black),
        child: Column(
          children: [
            encabezado(),

            const SizedBox(height: 12),

            marcador(),

            const SizedBox(height: 10),

            dosColumnas(tablaJugadores('local'), tablaJugadores('visitante')),

            const SizedBox(height: 10),

            dosColumnas(cuerpoTecnico('local'), cuerpoTecnico('visitante')),

            seccion('REGISTRO DE GOLES'),

            dosColumnas(tablaGoles('local'), tablaGoles('visitante')),

            seccion('FALTAS'),

            BloquesFaltas(
              equipoLocal: widget.equipoLocal,
              equipoVisitante: widget.equipoVisitante,

              faltas: widget.faltasBloques,
              bloqueoJugador: widget.bloqueoJugador,
              marcasVisuales: widget.marcasVisuales,

              onFaltasActualizadas: widget.onFaltasBloquesActualizadas,

              onMarcasActualizadas: widget.onMarcasVisualesActualizadas,
            ),

            seccion('DEFINICIÓN EN SHOOT OUT'),

            dosColumnas(tablaShootouts('local'), tablaShootouts('visitante')),

            seccion('TARJETAS'),

            dosColumnas(panelTarjetas('local'), panelTarjetas('visitante')),

            const SizedBox(height: 16),

            observaciones(),

            const SizedBox(height: 14),

            panelFirmas(),

            const SizedBox(height: 12),

            const Text(
              'CÉDULA FÚTBOL 7',
              style: TextStyle(fontSize: 9, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, espacio) {
        final anchoHoja = (espacio.maxWidth - 24)
            .clamp(720.0, 850.0)
            .toDouble();

        final anchoOriginal = anchoHoja + 16;

        // Ajustar proporcionalmente la hoja en pantallas estrechas.
        // Se conserva el ancho interno de las tablas y el toque.
        if (espacio.maxWidth < anchoOriginal) {
          return SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: SizedBox(width: anchoOriginal, child: hoja(anchoHoja)),
              ),
            ),
          );
        }

        // Mantener la presentación original en pantallas grandes
        // y en el historial, incluida la captura para exportar PDF.
        final anchoContenedor = espacio.maxWidth > anchoOriginal
            ? espacio.maxWidth
            : anchoOriginal;

        return SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: anchoContenedor,
              child: Center(child: hoja(anchoHoja)),
            ),
          ),
        );
      },
    );
  }
}
