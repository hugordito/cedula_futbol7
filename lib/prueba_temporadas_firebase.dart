import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'modo_catalogo_firebase.dart';
import 'selector_torneo_categoria.dart';
import 'resultados_firebase.dart';
import 'temporadas_firebase.dart';
import 'indice_encuentros_firebase.dart';
import 'disciplina_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  ModoCatalogoFirebase.activo = true;
  runApp(const PruebaTemporadasApp());
}

class PruebaTemporadasApp extends StatelessWidget {
  const PruebaTemporadasApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Arena - Temporadas Firebase',
    home: ControlSesion(pantallaPrincipal: (rol) => PantallaTemporadas(rol: rol)),
  );
}

class PantallaTemporadas extends StatefulWidget {
  final RolArena rol;
  final String? torneoInicial;
  final String? categoriaInicial;
  const PantallaTemporadas({super.key, required this.rol,
    this.torneoInicial, this.categoriaInicial});
  @override
  State<PantallaTemporadas> createState() => _PantallaTemporadasState();
}

class _PantallaTemporadasState extends State<PantallaTemporadas> {
  final campos = <String, TextEditingController>{
    'torneo': TextEditingController(), 'categoria': TextEditingController(),
  };
  ResultadoConsultaFirebase? resultado;
  List<Map<String, dynamic>> archivos = [];
  bool ocupado = false;
  String? error;
  String get torneo => campos['torneo']!.text.trim();
  String get categoria => campos['categoria']!.text.trim();

  @override
  void initState() {
    super.initState();
    campos['torneo']!.text = widget.torneoInicial ?? '';
    campos['categoria']!.text = widget.categoriaInicial ?? '';
  }

  Future<void> seleccionar(bool desdeCategoria) async {
    if (ocupado) return;
    await SelectorTorneoCategoria.seleccionar(context: context, campos: campos,
        desdeCategoria: desdeCategoria, onCamposActualizados: () {
          if (!mounted) return;
          setState(() { resultado = null; archivos = []; error = null; });
        });
  }

  Future<void> consultar() async {
    if (ocupado || torneo.isEmpty || categoria.isEmpty) return;
    setState(() { ocupado = true; resultado = null; archivos = []; error = null; });
    try {
      final r = await ResultadosFirebase.consultar(torneo: torneo, categoria: categoria);
      final a = await TemporadasFirebase.cargarArchivadas(torneo: torneo, categoria: categoria);
      if (!mounted) return;
      setState(() { resultado = r; archivos = a; });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => ocupado = false);
    }
  }

  Future<void> inicializarIndice() async {
    if (ocupado || torneo.isEmpty || categoria.isEmpty) return;
    setState(() { ocupado = true; error = null; });
    try {
      if (AmbienteResultadosFirebase.piloto) {
        await DisciplinaFirebase.cargarSanciones(
          torneo: torneo, categoria: categoria, soloActivas: false,
        );
      }
      final cantidad = await IndiceEncuentrosFirebase.inicializar(torneo: torneo, categoria: categoria);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Índice correcto: $cantidad encuentros protegidos.'),
      ));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => ocupado = false);
    }
  }

  Future<void> cerrar() async {
    final r = resultado;
    if (ocupado || r == null || r.partidos.isEmpty || r.posiblesDuplicados != 0) return;
    final confirmar = await showDialog<bool>(context: context, builder: (dialogo) => AlertDialog(
      backgroundColor: const Color(0xFF24191B),
      titleTextStyle: const TextStyle(color: ArenaColores.dorado, fontSize: 21, fontWeight: FontWeight.bold),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
      title: Text('Cerrar temporada ${r.temporada}${AmbienteResultadosFirebase.produccion ? "" : " de PRUEBA"}'),
      content: Text('Se archivarán las posiciones, el goleo y las sanciones de $torneo / $categoria. '
          'La nueva temporada comenzará sin resultados ni sanciones. Las cédulas y firmas anteriores se conservarán. '
          'El cierre no puede deshacerse desde esta pantalla.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogo, false), child: const Text('CANCELAR', style: TextStyle(color: Colors.white))),
        TextButton(onPressed: () => Navigator.pop(dialogo, true), child: const Text('CERRAR TEMPORADA', style: TextStyle(color: ArenaColores.dorado, fontWeight: FontWeight.bold))),
      ],
    ));
    if (!mounted || confirmar != true) return;
    setState(() { ocupado = true; error = null; resultado = null; });
    try {
      final n = await TemporadasFirebase.cerrar(torneo: torneo, categoria: categoria, esperado: r);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Temporada $n iniciada.')));
      setState(() => ocupado = false);
      await consultar();
    } catch (e) {
      if (mounted) setState(() { error = '$e'; ocupado = false; });
    }
  }

  static const dorado = Color(0xFFE8BD62);
  static const textoClaro = Color(0xFFF3ECE7);

  Widget panel(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFA382021), Color(0xFA181012), Color(0xFA0B0809)],
      ),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: dorado, width: 1.2),
      boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 5))],
    ),
    child: child,
  );

  Widget titulo(String texto, IconData icono) => Row(
    children: [
      Icon(icono, color: dorado, size: 24),
      const SizedBox(width: 10),
      Expanded(child: Text(texto, style: const TextStyle(
        color: dorado, fontSize: 19, fontWeight: FontWeight.w900,
      ))),
    ],
  );

  Widget boton(String texto, IconData icono, VoidCallback? accion,
      {bool principal = false}) => SizedBox(
    width: double.infinity,
    child: ElevatedButton.icon(
      onPressed: accion,
      style: ElevatedButton.styleFrom(
        backgroundColor: principal ? dorado : const Color(0xFF24191B),
        foregroundColor: principal ? const Color(0xFF1B0505) : dorado,
        disabledBackgroundColor: const Color(0xFF342C2C),
        disabledForegroundColor: Colors.white38,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: dorado),
        ),
      ),
      icon: Icon(icono),
      label: Text(texto, textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
  );

  Widget texto(String valor) => Text(valor,
      style: const TextStyle(color: textoClaro, fontSize: 14, height: 1.4));

  Widget fila(String nombre, String detalle) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFF2B2022),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: const Color(0x555C4940)),
    ),
    child: Row(children: [
      Expanded(child: Text(nombre, style: const TextStyle(
          color: textoClaro, fontWeight: FontWeight.w700))),
      const SizedBox(width: 8),
      Flexible(child: Text(detalle, textAlign: TextAlign.end,
          style: const TextStyle(color: dorado, fontWeight: FontWeight.bold))),
    ]),
  );

  Widget resumen(Map<String, dynamic> r) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      texto('Partidos: ${r['partidos']} · Defaults: ${r['defaults']}'),
      texto('Posibles duplicados: ${r['posiblesDuplicados']}'),
      const SizedBox(height: 10),
      const Divider(color: dorado),
      titulo('POSICIONES', Icons.emoji_events),
      for (final f in (r['posiciones'] as List).whereType<Map>())
        fila('${f['posicion']}. ${f['nombre']}',
            'PJ ${f['pj']} · PTS ${f['pts']} · DG ${f['dg']}'),
      const SizedBox(height: 12),
      const Divider(color: dorado),
      titulo('GOLEO INDIVIDUAL', Icons.sports_soccer),
      if ((r['goleo'] as List).isEmpty)
        texto('Sin goles individuales registrados.'),
      for (final f in (r['goleo'] as List).whereType<Map>())
        fila('${f['nombre']} (${f['equipo']})', '${f['goles']} goles'),
    ],
  );

  @override
  void dispose() {
    for (final c in campos.values) { c.dispose(); }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const ArenaBarraSuperior(titulo: AmbienteResultadosFirebase.produccion
        ? 'GESTIONAR TEMPORADAS' : AmbienteResultadosFirebase.piloto
        ? 'TEMPORADAS FIREBASE - PILOTO' : 'TEMPORADAS FIREBASE - PRUEBAS'),
    body: ArenaFondo(child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 850),
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const ArenaTextoMetalico(texto: 'TEMPORADAS', tamano: 28, dorado: true),
        const SizedBox(height: 16),
        if (!AmbienteResultadosFirebase.produccion) ...[
          panel(texto('SOLO DATOS FICTICIOS. Sin efectos oficiales.')),
          const SizedBox(height: 12),
        ],
        if (widget.rol != RolArena.administrador)
          panel(texto('ACCESO RESTRINGIDO'))
        else ...[
          panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            titulo('TORNEO Y CATEGORÍA', Icons.calendar_month),
            const SizedBox(height: 16),
            boton(torneo.isEmpty ? 'SELECCIONAR TORNEO' : torneo.toUpperCase(),
                Icons.emoji_events, ocupado ? null : () => seleccionar(false)),
            const SizedBox(height: 10),
            boton(categoria.isEmpty ? 'SELECCIONAR CATEGORÍA' : categoria.toUpperCase(),
                Icons.groups, ocupado ? null : () => seleccionar(true)),
            const SizedBox(height: 16),
            boton('CONSULTAR TEMPORADAS', Icons.search,
                ocupado || torneo.isEmpty || categoria.isEmpty ? null : consultar,
                principal: true),
            if (!AmbienteResultadosFirebase.produccion) ...[
              const SizedBox(height: 10),
              boton(AmbienteResultadosFirebase.piloto ? 'INICIALIZAR DISCIPLINA E ÍNDICE'
                  : 'INICIALIZAR / VERIFICAR ÍNDICE DE ENCUENTROS', Icons.settings,
                  ocupado || torneo.isEmpty || categoria.isEmpty ? null : inicializarIndice),
            ],
          ])),
          if (ocupado) ...[
            const SizedBox(height: 18),
            const Center(child: CircularProgressIndicator(color: dorado)),
          ],
          if (error != null) ...[
            const SizedBox(height: 14),
            panel(SelectableText(error!, style: const TextStyle(color: Color(0xFFFFB5A8)))),
          ],
          if (resultado != null) ...[
            const SizedBox(height: 18),
            panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              titulo('TEMPORADA ACTUAL: ${resultado!.temporada}', Icons.calendar_today),
              const SizedBox(height: 12),
              resumen(resultado!.resumen()),
              const SizedBox(height: 16),
              boton('CERRAR E INICIAR NUEVA TEMPORADA', Icons.restart_alt,
                  ocupado || resultado!.partidos.isEmpty || resultado!.posiblesDuplicados > 0
                      ? null : cerrar, principal: true),
            ])),
          ],
          if (archivos.isNotEmpty) ...[
            const SizedBox(height: 22),
            const ArenaTextoMetalico(texto: 'TEMPORADAS ARCHIVADAS', tamano: 21, dorado: true),
          ],
          for (final a in archivos) ...[
            const SizedBox(height: 12),
            panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              titulo('TEMPORADA ${a['temporada']} ARCHIVADA', Icons.history),
              const SizedBox(height: 12),
              texto('Sanciones archivadas: ${a['sanciones']}'),
              resumen(Map<String, dynamic>.from(a['resultados'] as Map)),
            ])),
          ],
        ],
        const SizedBox(height: 16),
        TextButton(onPressed: ocupado ? null : () async { await FirebaseAuth.instance.signOut(); },
            child: const Text('CERRAR SESIÓN', style: TextStyle(color: Colors.white))),
      ]),
    ))),
  );
}
