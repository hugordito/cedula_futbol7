import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'catalogo_firebase.dart';
import 'equipos_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const PruebaEquiposApp());
}

class PruebaEquiposApp extends StatelessWidget {
  const PruebaEquiposApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena - Equipos Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaPruebaEquipos(rol: rol),
      ),
    );
  }
}

class PantallaPruebaEquipos extends StatefulWidget {
  final RolArena rol;

  const PantallaPruebaEquipos({super.key, required this.rol});

  @override
  State<PantallaPruebaEquipos> createState() => _PantallaPruebaEquiposState();
}

class _PantallaPruebaEquiposState extends State<PantallaPruebaEquipos> {
  final nombreController = TextEditingController();

  final jugadoresController = TextEditingController(
    text: '7, JUGADOR UNO\n10, JUGADOR DOS',
  );

  List<Map<String, dynamic>> categorias = [];

  List<Map<String, dynamic>> equipos = [];

  String? categoriaId;

  bool procesando = false;

  String mensaje = 'Sin consultas realizadas.';

  @override
  void initState() {
    super.initState();
    cargar();
  }

  @override
  void dispose() {
    nombreController.dispose();
    jugadoresController.dispose();
    super.dispose();
  }

  // ============================================
  // CONSULTAR CATALOGO Y EQUIPOS
  // ============================================

  Future<void> cargar() async {
    if (procesando) return;

    setState(() => procesando = true);

    try {
      final nuevasCategorias = await CatalogoFirebase.cargarCategorias();

      final nuevosEquipos = await EquiposFirebase.cargarEquipos();

      if (!mounted) return;

      setState(() {
        categorias = nuevasCategorias;
        equipos = nuevosEquipos;

        if (!categorias.any((c) => c['id'] == categoriaId)) {
          categoriaId = categorias.isEmpty
              ? null
              : categorias.first['id'].toString();
        }

        mensaje =
            'LECTURA CORRECTA: '
            '${equipos.length} equipos.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        mensaje = 'ERROR DE LECTURA: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  // ============================================
  // CONVERTIR JUGADORES DEL CAMPO DE PRUEBA
  // ============================================

  List<Map<String, dynamic>> obtenerJugadores() {
    final jugadores = <Map<String, dynamic>>[];

    for (final linea in jugadoresController.text.split('\n')) {
      final limpia = linea.trim();

      if (limpia.isEmpty) continue;

      final separador = limpia.indexOf(',');

      if (separador < 1) {
        throw const FormatException(
          'Escribe cada jugador como: número, nombre.',
        );
      }

      jugadores.add({
        'numero': limpia.substring(0, separador).trim(),
        'nombre': limpia.substring(separador + 1).trim(),
      });
    }

    return jugadores;
  }

  // ============================================
  // GUARDAR EQUIPO
  // ============================================

  Future<void> guardar() async {
    if (procesando) return;

    setState(() => procesando = true);

    try {
      final seleccion = categorias
          .where((c) => c['id'] == categoriaId)
          .toList();

      if (seleccion.length != 1) {
        throw const FormatException('Selecciona una categoría válida.');
      }

      final categoria = seleccion.single;

      final equipo = await EquiposFirebase.agregarEquipo(
        nombre: nombreController.text,
        torneo: categoria['torneo'].toString(),
        categoria: categoria['categoria'].toString(),
        categoriaId: categoria['id'].toString(),
        jugadores: obtenerJugadores(),
      );

      if (!mounted) return;

      setState(() {
        equipos.add(equipo);

        mensaje =
            'EQUIPO GUARDADO EN FIREBASE\n'
            '${equipo['nombre']}\n'
            'ID: ${equipo['id']}';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        mensaje = 'OPERACIÓN RECHAZADA: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  // ============================================
  // INTERFAZ DE PRUEBA
  // ============================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('EQUIPOS FIREBASE'),
        backgroundColor: const Color(0xFF1B0505),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: procesando
                ? null
                : () async {
                    await FirebaseAuth.instance.signOut();
                  },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),

      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 750),

          child: ListView(
            padding: const EdgeInsets.all(24),

            children: [
              const Icon(
                Icons.groups_rounded,
                size: 65,
                color: Color(0xFFB88622),
              ),

              const SizedBox(height: 20),

              const Text(
                'ARENA MOUSTACHE',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 12),

              Text(
                'ROL: ${widget.rol.name.toUpperCase()}',
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 24),

              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'TORNEO Y CATEGORÍA',
                  border: OutlineInputBorder(),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: categoriaId,
                    isExpanded: true,

                    items: categorias.map((c) {
                      return DropdownMenuItem<String>(
                        value: c['id'].toString(),
                        child: Text(
                          '${c['torneo']} - ${c['categoria']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),

                    onChanged: procesando
                        ? null
                        : (valor) {
                            setState(() {
                              categoriaId = valor;
                            });
                          },
                  ),
                ),
              ),

              const SizedBox(height: 14),

              TextField(
                controller: nombreController,
                enabled: !procesando,
                decoration: const InputDecoration(
                  labelText: 'NOMBRE DEL EQUIPO',
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 14),

              TextField(
                controller: jugadoresController,
                enabled: !procesando,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'JUGADORES',
                  helperText: 'Un jugador por línea: número, nombre',
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 14),

              ElevatedButton(
                onPressed: procesando ? null : guardar,
                child: const Text('GUARDAR EQUIPO EN FIREBASE'),
              ),

              ElevatedButton(
                onPressed: procesando ? null : cargar,
                child: const Text('ACTUALIZAR DESDE FIREBASE'),
              ),

              const SizedBox(height: 20),

              if (procesando) const Center(child: CircularProgressIndicator()),

              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF24191B),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  mensaje,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFFD36B)),
                ),
              ),

              const SizedBox(height: 24),

              for (final equipo in equipos)
                Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.groups_rounded),

                    title: Text(
                      '${equipo['nombre']}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),

                    subtitle: Text(
                      '${equipo['torneo']} - '
                      '${equipo['categoria']}',
                    ),

                    children: [
                      for (final jugador in equipo['jugadores'] as List)
                        ListTile(
                          leading: CircleAvatar(
                            child: Text('${jugador['numero']}'),
                          ),

                          title: Text('${jugador['nombre']}'),

                          subtitle: Text('ID: ${jugador['id']}'),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
