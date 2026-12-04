import 'package:material_ui/material_ui.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'permisos_arena.dart';
import 'almacen_tablas.dart';

class ControlSesion extends StatefulWidget {
  const ControlSesion({super.key, required this.pantallaPrincipal});

  final Widget Function(RolArena rol) pantallaPrincipal;

  @override
  State<ControlSesion> createState() => _ControlSesionState();
}

class _ControlSesionState extends State<ControlSesion> {
  late final Stream<User?> _sesion = FirebaseAuth.instance.authStateChanges();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _sesion,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(
            body: Center(
              child: Text('No se pudo comprobar la sesión. Reinicia la app.'),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _CargandoPermisos();
        }
        final usuario = snapshot.data;
        if (usuario == null) {
          return const InicioSesion();
        }
        return _VerificarPermisos(
          key: ValueKey(usuario.uid),
          uid: usuario.uid,
          pantallaPrincipal: widget.pantallaPrincipal,
        );
      },
    );
  }
}

class _CargandoPermisos extends StatelessWidget {
  const _CargandoPermisos();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF1B0505),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFFFFD36B)),
            SizedBox(height: 20),
            Text(
              'Comprobando acceso...',
              style: TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerificarPermisos extends StatefulWidget {
  const _VerificarPermisos({
    super.key,
    required this.uid,
    required this.pantallaPrincipal,
  });

  final String uid;
  final Widget Function(RolArena rol) pantallaPrincipal;

  @override
  State<_VerificarPermisos> createState() => _VerificarPermisosState();
}

class _VerificarPermisosState extends State<_VerificarPermisos> {
  static const _dorado = Color(0xFFFFD36B);
  late Future<DocumentSnapshot<Map<String, dynamic>>> _perfil;
  bool _cerrando = false;
  String? _errorSalida;

  @override
  void initState() {
    super.initState();
    _perfil = _consultarPerfil();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> _consultarPerfil() async {
    final documento = await FirebaseFirestore.instance
        .collection('usuarios')
        .doc(widget.uid)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 15));
    if (PermisosArena.rolDe(documento.data()) != null) {
      await AlmacenTablas.recuperarEliminacionPendiente();
    }
    return documento;
  }

  Future<void> _cerrarSesion() async {
    setState(() {
      _cerrando = true;
      _errorSalida = null;
    });
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorSalida = 'No se pudo cerrar sesión. Inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _cerrando = false);
      }
    }
  }

  Widget _bloqueo(String titulo, String mensaje, {bool reintentar = true}) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B0505),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, color: _dorado, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    titulo,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _dorado,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    mensaje,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                  if (_errorSalida != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorSalida!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                  const SizedBox(height: 24),
                  if (reintentar)
                    ElevatedButton(
                      onPressed: _cerrando
                          ? null
                          : () => setState(() => _perfil = _consultarPerfil()),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _dorado,
                        foregroundColor: const Color(0xFF191316),
                      ),
                      child: const Text('REINTENTAR'),
                    ),
                  TextButton(
                    onPressed: _cerrando ? null : _cerrarSesion,
                    child: const Text(
                      'CERRAR SESIÓN',
                      style: TextStyle(color: _dorado),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: _perfil,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _CargandoPermisos();
        }
        if (snapshot.hasError) {
          return _bloqueo(
            'NO SE PUDO VERIFICAR EL ACCESO',
            'Comprueba tu conexión y la configuración de permisos.',
          );
        }
        final documento = snapshot.data;
        final datos = documento?.data();
        if (documento == null ||
            !documento.exists ||
            datos == null ||
            datos['activo'] != true) {
          return _bloqueo(
            'ACCESO NO AUTORIZADO',
            'Tu cuenta no tiene un perfil activo. Contacta al administrador.',
          );
        }
        final rol = PermisosArena.rolDe(datos);
        if (rol != null) {
          return widget.pantallaPrincipal(rol);
        }

        return _bloqueo(
          'ACCESO NO AUTORIZADO',
          'El rol de tu cuenta no es válido. Contacta al administrador.',
        );
      },
    );
  }
}

class InicioSesion extends StatefulWidget {
  const InicioSesion({super.key});

  @override
  State<InicioSesion> createState() => _InicioSesionState();
}

class _InicioSesionState extends State<InicioSesion> {
  static const _dorado = Color(0xFFFFD36B);
  final _formulario = GlobalKey<FormState>();
  final _correo = TextEditingController();
  final _clave = TextEditingController();
  bool _oculta = true;
  bool _ocupado = false;
  String? _mensaje;

  @override
  void dispose() {
    _correo.dispose();
    _clave.dispose();
    super.dispose();
  }

  bool get _correoValido =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_correo.text.trim());

  Future<void> _entrar() async {
    if (_ocupado || !(_formulario.currentState?.validate() ?? false)) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _ocupado = true;
      _mensaje = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _correo.text.trim(),
        password: _clave.text,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) {
        return;
      }
      setState(
        () => _mensaje = switch (e.code) {
          'network-request-failed' =>
            'Revisa tu conexión e inténtalo de nuevo.',
          'too-many-requests' => 'Demasiados intentos. Inténtalo más tarde.',
          'operation-not-allowed' => 'El acceso por correo no está habilitado.',
          _ => 'No se pudo iniciar sesión. Revisa tus datos o consulta al administrador.',
        },
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _mensaje = 'No se pudo iniciar sesión. Inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  Future<void> _recuperar() async {
    if (_ocupado) {
      return;
    }
    if (!_correoValido) {
      setState(
        () => _mensaje = 'Escribe primero un correo electrónico válido.',
      );
      return;
    }
    setState(() {
      _ocupado = true;
      _mensaje = null;
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(
        email: _correo.text.trim(),
      );
      if (mounted) {
        setState(
          () => _mensaje = 'Si el correo está registrado, recibirás instrucciones para recuperar tu contraseña.',
        );
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(
          () => _mensaje = e.code == 'user-not-found'
              ? 'Si el correo está registrado, recibirás instrucciones para recuperar tu contraseña.'
              : 'No se pudo solicitar la recuperación. Inténtalo más tarde.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _mensaje =
              'No se pudo solicitar la recuperación. Inténtalo más tarde.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _ocupado = false);
      }
    }
  }

  InputDecoration _decoracion(String titulo, IconData icono, {Widget? sufijo}) {
    return InputDecoration(
      labelText: titulo,
      labelStyle: const TextStyle(color: _dorado),
      prefixIcon: Icon(icono, color: _dorado),
      suffixIcon: sufijo,
      filled: true,
      fillColor: const Color(0xFF291F20),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF826B45)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _dorado, width: 2),
      ),
      errorStyle: const TextStyle(color: Color(0xFFFFB4AB)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B0505),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          image: DecorationImage(
            image: AssetImage('assets/ui/fondo_inicio.png'),
            fit: BoxFit.cover,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  children: [
                    Image.asset(
                      'assets/ui/logo_arena_moustache.png',
                      height: 155,
                      fit: BoxFit.contain,
                      errorBuilder: (_, error, stack) => const Text(
                        'ARENA MOUSTACHE',
                        style: TextStyle(
                          color: _dorado,
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF191316),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: _dorado),
                      ),
                      child: Form(
                        key: _formulario,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Icon(
                              Icons.lock_outline,
                              color: _dorado,
                              size: 34,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'INICIAR SESIÓN',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _dorado,
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Acceso exclusivo para personal autorizado',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 24),
                            TextFormField(
                              controller: _correo,
                              enabled: !_ocupado,
                              style: const TextStyle(color: Colors.white),
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autocorrect: false,
                              decoration: _decoracion(
                                'Correo electrónico',
                                Icons.email_outlined,
                              ),
                              validator: (_) => _correoValido
                                  ? null
                                  : 'Ingresa un correo válido.',
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _clave,
                              enabled: !_ocupado,
                              style: const TextStyle(color: Colors.white),
                              obscureText: _oculta,
                              enableSuggestions: false,
                              autocorrect: false,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _entrar(),
                              validator: (valor) =>
                                  valor == null || valor.isEmpty
                                  ? 'Ingresa tu contraseña.'
                                  : null,
                              decoration: _decoracion(
                                'Contraseña',
                                Icons.lock_outline,
                                sufijo: IconButton(
                                  tooltip: _oculta
                                      ? 'Mostrar contraseña'
                                      : 'Ocultar contraseña',
                                  onPressed: () =>
                                      setState(() => _oculta = !_oculta),
                                  icon: Icon(
                                    _oculta
                                        ? Icons.visibility
                                        : Icons.visibility_off,
                                    color: _dorado,
                                  ),
                                ),
                              ),
                            ),
                            if (_mensaje != null) ...[
                              const SizedBox(height: 14),
                              Text(
                                _mensaje!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                            const SizedBox(height: 24),
                            ElevatedButton(
                              onPressed: _ocupado ? null : _entrar,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _dorado,
                                foregroundColor: const Color(0xFF191316),
                                minimumSize: const Size.fromHeight(52),
                              ),
                              child: _ocupado
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text(
                                      'INICIAR SESIÓN',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                            ),
                            TextButton(
                              onPressed: _ocupado ? null : _recuperar,
                              child: const Text(
                                '¿Olvidaste tu contraseña?',
                                style: TextStyle(color: _dorado),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
