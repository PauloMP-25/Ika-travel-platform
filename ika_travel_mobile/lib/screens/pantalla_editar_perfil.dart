import 'package:flutter/material.dart';

import '../config/colores_tema.dart';
import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../config/validadores.dart';
import '../models/usuario_modelo.dart';
import '../services/auth_service.dart';
import '../widgets/campo_formulario_ika.dart';

/// Edición de perfil: nombres, apellidos y nombre de usuario.
///
/// El correo electrónico se muestra bloqueado y **no** se envía al backend
/// (que además rechaza cualquier intento de cambiarlo). Al guardar, la sesión
/// se actualiza con la respuesta del servidor y sigue activa.
class PantallaEditarPerfil extends StatefulWidget {
  const PantallaEditarPerfil({super.key});

  @override
  State<PantallaEditarPerfil> createState() => _PantallaEditarPerfilState();
}

class _PantallaEditarPerfilState extends State<PantallaEditarPerfil> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombresCtrl;
  late final TextEditingController _apellidosCtrl;
  late final TextEditingController _usernameCtrl;
  late final TextEditingController _correoCtrl;

  late final String _nombresIniciales;
  late final String _apellidosIniciales;
  late final String _usernameInicial;

  bool _guardando = false;
  String? _claveError;

  @override
  void initState() {
    super.initState();
    final usuario = AuthService().usuarioActual;
    // Cuentas anteriores al cambio no tienen nombres/apellidos separados: se
    // propone el nombre completo en "Nombres" para que el usuario lo ajuste.
    _nombresIniciales = usuario?.firstName ??
        (usuario?.lastName == null ? (usuario?.fullName ?? '') : '');
    _apellidosIniciales = usuario?.lastName ?? '';
    _usernameInicial = usuario?.username ?? '';

    _nombresCtrl = TextEditingController(text: _nombresIniciales);
    _apellidosCtrl = TextEditingController(text: _apellidosIniciales);
    _usernameCtrl = TextEditingController(text: _usernameInicial);
    _correoCtrl = TextEditingController(text: usuario?.email ?? '');
  }

  @override
  void dispose() {
    _nombresCtrl.dispose();
    _apellidosCtrl.dispose();
    _usernameCtrl.dispose();
    _correoCtrl.dispose();
    super.dispose();
  }

  bool get _hayCambios =>
      ValidadorPerfil.normalizarNombre(_nombresCtrl.text) !=
          ValidadorPerfil.normalizarNombre(_nombresIniciales) ||
      ValidadorPerfil.normalizarNombre(_apellidosCtrl.text) !=
          ValidadorPerfil.normalizarNombre(_apellidosIniciales) ||
      ValidadorPerfil.normalizarUsername(_usernameCtrl.text) !=
          ValidadorPerfil.normalizarUsername(_usernameInicial);

  Future<void> _guardar() async {
    FocusScope.of(context).unfocus();
    setState(() => _claveError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _guardando = true);
    final resultado = await AuthService().actualizarDatosCuenta(
      nombres: ValidadorPerfil.normalizarNombre(_nombresCtrl.text),
      apellidos: ValidadorPerfil.normalizarNombre(_apellidosCtrl.text),
      username: ValidadorPerfil.normalizarUsername(_usernameCtrl.text),
    );
    if (!mounted) return;
    setState(() => _guardando = false);

    if (resultado.exitoso) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.white, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(context.tr(resultado.claveMensaje))),
            ],
          ),
          backgroundColor: const Color(0xFF2E7D32),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } else {
      setState(() => _claveError = resultado.claveMensaje);
    }
  }

  Future<void> _cancelar() async {
    if (_guardando) return;
    if (!_hayCambios) {
      Navigator.of(context).pop(false);
      return;
    }
    final descartar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaApp.tarjeta(ctx),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          context.tr('descartar_cambios'),
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: TemaApp.texto(ctx),
          ),
        ),
        content: Text(
          context.tr('descartar_cambios_msg'),
          style: TextStyle(color: TemaApp.textoSecundario(ctx)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.tr('seguir_editando')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColores.naranjaBoton,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.tr('descartar')),
          ),
        ],
      ),
    );
    if (descartar == true && mounted) Navigator.of(context).pop(false);
  }

  String? _traducir(String? clave) => clave == null ? null : context.tr(clave);

  @override
  Widget build(BuildContext context) {
    final colorFondo = TemaApp.fondo(context);
    final colorTarjeta = TemaApp.tarjeta(context);
    final colorTexto = TemaApp.texto(context);
    final colorTextoSec = TemaApp.textoSecundario(context);
    final usuario = AuthService().usuarioActual;
    final conectado = AuthService().sesionConectadaAlServidor;

    return PopScope(
      canPop: !_guardando && !_hayCambios,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancelar();
      },
      child: Scaffold(
        backgroundColor: colorFondo,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: colorTexto),
            tooltip: context.tr('cancelar'),
            onPressed: _cancelar,
          ),
          title: Text(
            context.tr('editar_perfil'),
            style: TextStyle(
              color: colorTexto,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Form(
              key: _formKey,
              onChanged: () => setState(() {}),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cabecera(usuario, colorTexto, colorTextoSec),
                  const SizedBox(height: 20),
                  if (!conectado) ...[
                    _aviso(
                      context.tr('perfil_sesion_sin_servidor'),
                      icono: Icons.cloud_off_rounded,
                      color: Colors.orange,
                    ),
                    const SizedBox(height: 16),
                  ],
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colorTarjeta,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _tituloSeccion(
                          context.tr('datos_editables'),
                          Icons.edit_outlined,
                          colorTexto,
                        ),
                        const SizedBox(height: 14),
                        CampoFormularioIka(
                          campoKey: const Key('campo_nombres'),
                          controller: _nombresCtrl,
                          label: context.tr('nombres'),
                          hint: context.tr('ej_nombres'),
                          icono: Icons.person_outline,
                          enabled: !_guardando,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          validator: (v) =>
                              _traducir(ValidadorPerfil.validarNombres(v)),
                        ),
                        const SizedBox(height: 14),
                        CampoFormularioIka(
                          campoKey: const Key('campo_apellidos'),
                          controller: _apellidosCtrl,
                          label: context.tr('apellidos'),
                          hint: context.tr('ej_apellidos'),
                          icono: Icons.badge_outlined,
                          enabled: !_guardando,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          validator: (v) =>
                              _traducir(ValidadorPerfil.validarApellidos(v)),
                        ),
                        const SizedBox(height: 14),
                        CampoFormularioIka(
                          campoKey: const Key('campo_username'),
                          controller: _usernameCtrl,
                          label: context.tr('nombre_usuario'),
                          hint: context.tr('ej_username'),
                          helper: context.tr('username_ayuda'),
                          prefijoTexto: '@',
                          icono: Icons.alternate_email_rounded,
                          enabled: !_guardando,
                          keyboardType: TextInputType.visiblePassword,
                          textInputAction: TextInputAction.done,
                          validator: (v) =>
                              _traducir(ValidadorPerfil.validarUsername(v)),
                        ),
                        const SizedBox(height: 22),
                        Divider(color: colorTextoSec.withValues(alpha: 0.2)),
                        const SizedBox(height: 14),
                        _tituloSeccion(
                          context.tr('datos_no_editables'),
                          Icons.lock_outline_rounded,
                          colorTextoSec,
                        ),
                        const SizedBox(height: 14),
                        CampoFormularioIka(
                          campoKey: const Key('campo_correo'),
                          controller: _correoCtrl,
                          label: context.tr('correo_electronico'),
                          icono: Icons.email_outlined,
                          bloqueado: true,
                          helper: context.tr('correo_no_editable'),
                        ),
                        if (_claveError != null) ...[
                          const SizedBox(height: 16),
                          _aviso(
                            context.tr(_claveError!),
                            icono: Icons.error_outline,
                            color: Colors.red,
                          ),
                        ],
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            key: const Key('boton_guardar_perfil'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColores.naranjaBoton,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor:
                                  AppColores.naranjaBoton.withValues(alpha: 0.45),
                              disabledForegroundColor: Colors.white,
                              elevation: 2,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: (_guardando || !_hayCambios || !conectado)
                                ? null
                                : _guardar,
                            child: _guardando
                                ? Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                            Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Flexible(
                                        child: Text(
                                          context.tr('guardando'),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    context.tr('guardar_cambios'),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: OutlinedButton(
                            key: const Key('boton_cancelar_perfil'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colorTextoSec,
                              side: BorderSide(
                                color: colorTextoSec.withValues(alpha: 0.3),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: _guardando ? null : _cancelar,
                            child: Text(
                              context.tr('cancelar'),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cabecera(
    UsuarioModelo? usuario,
    Color colorTexto,
    Color colorTextoSec,
  ) {
    return Row(
      children: [
        CircleAvatar(
          radius: 30,
          backgroundColor: AppColores.naranjaBoton,
          child: Text(
            usuario?.iniciales ?? 'IT',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('tus_datos'),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: colorTexto,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                context.tr('editar_perfil_subtitulo'),
                style: TextStyle(fontSize: 13, color: colorTextoSec),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tituloSeccion(String texto, IconData icono, Color color) {
    return Row(
      children: [
        Icon(icono, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            texto,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _aviso(
    String mensaje, {
    required IconData icono,
    required MaterialColor color,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.shade200),
      ),
      child: Row(
        children: [
          Icon(icono, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              mensaje,
              style: TextStyle(fontSize: 12, color: color.shade800),
            ),
          ),
        ],
      ),
    );
  }
}
