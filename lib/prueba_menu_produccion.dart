import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';

import 'ambiente_resultados_firebase.dart';
import 'firebase_options_produccion.dart' as produccion;
import 'main.dart' show CedulaFutbolApp;
import 'modo_catalogo_firebase.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb ||
      !AmbienteResultadosFirebase.produccion ||
      const bool.fromEnvironment('ARENA_PILOTO')) {
    throw StateError(
      'Ejecuta la comprobación en Web con ARENA_PRODUCCION=true y sin ARENA_PILOTO.',
    );
  }

  final opciones = produccion.DefaultFirebaseOptions.currentPlatform;
  if (opciones.projectId != 'arena-moustache-produccion') {
    throw StateError('Configuración de producción incorrecta.');
  }
  await Firebase.initializeApp(options: opciones);
  if (Firebase.app().options.projectId != 'arena-moustache-produccion') {
    throw StateError('La conexión no corresponde a producción.');
  }

  ModoCatalogoFirebase.activo = true;
  runApp(const CedulaFutbolApp());
}
