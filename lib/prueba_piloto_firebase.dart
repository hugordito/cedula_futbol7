import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'ambiente_resultados_firebase.dart';
import 'firebase_options.dart';
import 'inicio_sesion.dart';
import 'permisos_arena.dart';
import 'arena_estilo.dart';
import 'modo_catalogo_firebase.dart';
import 'nueva_cedula.dart';
import 'historial_cedulas.dart';
import 'prueba_temporadas_firebase.dart' show PantallaTemporadas;
import 'prueba_disciplina_firebase.dart' show PantallaDisciplina;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!AmbienteResultadosFirebase.piloto) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Ejecuta este ensayo con --dart-define=ARENA_PILOTO=true',
            ),
          ),
        ),
      ),
    );
    return;
  }
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  ModoCatalogoFirebase.activo = true;
  runApp(
    const MaterialApp(debugShowCheckedModeBanner: false, home: _SesionPiloto()),
  );
}

class _SesionPiloto extends StatelessWidget {
  const _SesionPiloto();
  @override
  Widget build(BuildContext context) =>
      ControlSesion(pantallaPrincipal: (rol) => _MenuPiloto(rol: rol));
}

class _MenuPiloto extends StatelessWidget {
  final RolArena rol;
  const _MenuPiloto({required this.rol});

  Future<void> abrir(BuildContext context, Widget pantalla) async {
    try {
      await PermisosArena.exigirAdministrador();
      if (!context.mounted) return;
      await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(builder: (_) => pantalla),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const ArenaBarraSuperior(titulo: 'ARENA - PILOTO DE RESULTADOS'),
    body: ArenaFondo(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const ArenaPanel(
                child: Text(
                  'PILOTO AISLADO. Solo datos ficticios y administrador. '
                  'Admite nombres de cualquier torneo registrado. No registra resultados oficiales.',
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 16),
              if (rol == RolArena.administrador) ...[
                ElevatedButton(
                  onPressed: () => abrir(context, PantallaTemporadas(rol: rol)),
                  child: const Text('TEMPORADAS / INICIALIZAR CATEGORÍA'),
                ),
                ElevatedButton(
                  onPressed: () => abrir(context, const NuevaCedula()),
                  child: const Text('NUEVA CÉDULA'),
                ),
                ElevatedButton(
                  onPressed: () => abrir(context, PantallaDisciplina(rol: rol)),
                  child: const Text('EXPULSIONES Y SUSPENSIONES'),
                ),
                ElevatedButton(
                  onPressed: () => abrir(context, const HistorialCedulas()),
                  child: const Text('HISTORIAL Y PDF'),
                ),
              ] else
                const ArenaPanel(
                  child: Text('ACCESO RESTRINGIDO EN ESTE PILOTO.'),
                ),
              TextButton(
                onPressed: () async {
                  await FirebaseAuth.instance.signOut();
                },
                child: const Text(
                  'CERRAR SESIÓN',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
