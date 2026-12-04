import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

enum RolArena { administrador, cronometrista }

class PermisosArena {
  static const mensaje =
      'No tienes permiso para acceder a estas funciones. '
      'Contacta con el administrador.';

  static RolArena? rolDe(Map<String, dynamic>? datos) {
    if (datos == null || datos['activo'] != true) return null;
    return switch (datos['rol']) {
      'administrador' => RolArena.administrador,
      'cronometrista' => RolArena.cronometrista,
      _ => null,
    };
  }

  static Future<RolArena> verificar() async {
    final usuario = FirebaseAuth.instance.currentUser;
    if (usuario == null) throw const FormatException(mensaje);
    final doc = await FirebaseFirestore.instance
        .collection('usuarios')
        .doc(usuario.uid)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    final rol = rolDe(doc.data());
    if (FirebaseAuth.instance.currentUser?.uid != usuario.uid || rol == null) {
      throw const FormatException(mensaje);
    }
    return rol;
  }

  static Future<void> exigirAdministrador() async {
    if (await verificar() != RolArena.administrador) {
      throw const FormatException(mensaje);
    }
  }

  static Future<void> aviso(
    BuildContext context, {
    String texto = mensaje,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (dialogo) => AlertDialog(
        backgroundColor: const Color(0xFF24191B),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFFFD36B)),
        ),
        icon: const Icon(
          Icons.lock_outline,
          color: Color(0xFFFFD36B),
          size: 42,
        ),
        title: const Text(
          'ACCESO RESTRINGIDO',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xFFFFD36B),
            fontWeight: FontWeight.w900,
          ),
        ),
        content: Text(
          texto,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogo),
            child: const Text(
              'ACEPTAR',
              style: TextStyle(color: Color(0xFFFFD36B)),
            ),
          ),
        ],
      ),
    );
  }
}
