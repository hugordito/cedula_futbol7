import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'ambiente_resultados_firebase.dart';
import 'modo_catalogo_firebase.dart';
import 'main.dart' show CedulaFutbolApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Protección: únicamente Web en modo de depuración.
  if (!kIsWeb || !kDebugMode || !AmbienteResultadosFirebase.produccion) {
    throw StateError('Esta entrada es exclusiva para pruebas locales.');
  }

  // Configuración exclusivamente para el emulador.
  // No utiliza credenciales reales de Firebase.
  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'ADemoProjectApiKey000000000000000000000',
      appId: '1:1:web:1',
      messagingSenderId: '1',
      projectId: 'demo-arena-reglas',
    ),
  );

  final app = Firebase.app();

  // Impedir conexiones accidentales a producción.
  if (app.options.projectId != 'demo-arena-reglas') {
    throw StateError('Proyecto local incorrecto.');
  }

  // Conectar Authentication al emulador local.
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);

  // Conectar Firestore al emulador local.
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8080);

  ModoCatalogoFirebase.activo = true;

  debugPrint('====================================');
  debugPrint('ARENA MOUSTACHE - EMULADOR LOCAL');
  debugPrint('Proyecto: ${app.options.projectId}');
  debugPrint('Instancia: ${app.name}');
  debugPrint('Authentication: 127.0.0.1:9099');
  debugPrint('Firestore: 127.0.0.1:8080');
  debugPrint('====================================');

  runApp(const CedulaFutbolApp());
}
