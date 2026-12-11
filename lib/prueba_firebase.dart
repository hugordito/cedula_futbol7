import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const PruebaFirebaseApp());
}

class PruebaFirebaseApp extends StatelessWidget {
  const PruebaFirebaseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Arena Moustache - Prueba Firebase',
      home: ControlSesion(
        pantallaPrincipal: (rol) => PantallaPruebaFirebase(rol: rol),
      ),
    );
  }
}

class PantallaPruebaFirebase extends StatefulWidget {
  final RolArena rol;

  const PantallaPruebaFirebase({super.key, required this.rol});

  @override
  State<PantallaPruebaFirebase> createState() => _PantallaPruebaFirebaseState();
}

class _PantallaPruebaFirebaseState extends State<PantallaPruebaFirebase> {
  bool procesando = false;

  String resultado = 'Sin pruebas realizadas';

  DocumentReference<Map<String, dynamic>> get referencia => FirebaseFirestore
      .instance
      .collection('pruebas_sincronizacion')
      .doc('conexion');

  Future<void> escribir() async {
    if (procesando) return;

    setState(() => procesando = true);

    try {
      await PermisosArena.exigirAdministrador();

      final usuario = FirebaseAuth.instance.currentUser;

      if (usuario == null) {
        throw const FormatException('No existe una sesión activa.');
      }

      await referencia.set({
        'mensaje': 'Prueba Arena ${DateTime.now().toIso8601String()}',
        'actualizadoEn': FieldValue.serverTimestamp(),
        'usuario': usuario.uid,
      });

      if (!mounted) return;

      setState(() {
        resultado = 'ESCRITURA CORRECTA';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        resultado = 'ERROR DE ESCRITURA: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  Future<void> leer() async {
    if (procesando) return;

    setState(() => procesando = true);

    try {
      await PermisosArena.verificar();

      final documento = await referencia.get(
        const GetOptions(source: Source.server),
      );

      if (!mounted) return;

      if (!documento.exists) {
        setState(() {
          resultado =
              'Conexión correcta. '
              'Todavía no existe el documento.';
        });

        return;
      }

      final datos = documento.data();

      setState(() {
        resultado =
            'LECTURA CORRECTA\n\n'
            '${datos?['mensaje']}\n\n'
            'Fecha del servidor:\n'
            '${datos?['actualizadoEn']}';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        resultado = 'ERROR DE LECTURA: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  Future<void> probarEscrituraRestringida() async {
    if (procesando || widget.rol != RolArena.cronometrista) {
      return;
    }

    setState(() => procesando = true);

    try {
      final usuario = FirebaseAuth.instance.currentUser;

      if (usuario == null) {
        throw const FormatException('Sesión no disponible.');
      }

      await referencia.set({
        'mensaje': 'Prueba de permisos',
        'actualizadoEn': FieldValue.serverTimestamp(),
        'usuario': usuario.uid,
      });

      if (!mounted) return;

      setState(() {
        resultado =
            'ERROR DE SEGURIDAD: '
            'Se permitió una escritura restringida.';
      });
    } on FirebaseException catch (e) {
      if (!mounted) return;

      setState(() {
        resultado = e.code == 'permission-denied'
            ? 'PRUEBA CORRECTA: '
                  'Firestore bloqueó al cronometrista.'
            : 'ERROR INESPERADO: ${e.code}';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        resultado = 'ERROR: $e';
      });
    } finally {
      if (mounted) {
        setState(() => procesando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final esAdmin = widget.rol == RolArena.administrador;

    return Scaffold(
      appBar: AppBar(
        title: const Text('PRUEBA FIREBASE'),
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,

              children: [
                const Icon(
                  Icons.cloud_outlined,
                  color: Colors.orange,
                  size: 65,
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

                const SizedBox(height: 25),

                if (esAdmin)
                  ElevatedButton(
                    onPressed: procesando ? null : escribir,
                    child: const Text('ESCRIBIR EN FIREBASE'),
                  ),

                ElevatedButton(
                  onPressed: procesando ? null : leer,
                  child: const Text('LEER DESDE FIREBASE'),
                ),

                if (!esAdmin)
                  ElevatedButton(
                    onPressed: procesando ? null : probarEscrituraRestringida,
                    child: const Text('COMPROBAR RESTRICCIÓN'),
                  ),

                const SizedBox(height: 25),

                if (procesando)
                  const Center(child: CircularProgressIndicator()),

                const SizedBox(height: 12),

                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF21161A),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFFD36B)),
                  ),

                  child: SelectableText(
                    resultado,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
