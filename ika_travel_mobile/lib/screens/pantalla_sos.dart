import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/navegacion_service.dart';
import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../models/usuario_modelo.dart';
import '../services/auth_service.dart';
import '../services/sos_service.dart';
import '../widgets/modal_cuenta_regresiva_sos.dart';
import 'pantalla_login.dart';
import 'pantalla_reporte_incidencia.dart';

class PantallaSos extends StatefulWidget {
  final bool mostrarBotonAtras;

  const PantallaSos({super.key, this.mostrarBotonAtras = true});

  @override
  State<PantallaSos> createState() => _PantallaSosState();
}

class _PantallaSosState extends State<PantallaSos>
    with WidgetsBindingObserver {
  final SosService _sosService = SosService();
  bool _detectorChoqueActivo = false;

  String _motivoSeleccionadoKey = 'sos_motivo_default';
  final TextEditingController _motivoDetalleCtrl = TextEditingController();

  static const List<String> _opcionesAccidentesKeys = [
    'sos_motivo_tubular',
    'sos_motivo_vehicular',
    'sos_motivo_caida',
    'sos_motivo_medica',
    'sos_motivo_varado',
    'sos_motivo_general',
  ];

  void _onToggleDetectorChoque(bool val) {
    if (!val) {
      setState(() => _detectorChoqueActivo = false);
      return;
    }
    if (_sosService.contactoPrincipal == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('sos_config_contacto_primero')),
          backgroundColor: const Color(0xFFD32F2F),
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.security_rounded, color: Color(0xFFD32F2F)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('sos_monitoreo_titulo'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          context.tr('sos_monitoreo_msg'),
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('sos_cancelar')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD32F2F),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() => _detectorChoqueActivo = true);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(context.tr('sos_deteccion_activada')),
                  backgroundColor: const Color(0xFF2E7D32),
                ),
              );
            },
            child: Text(context.tr('sos_aceptar_activar')),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motivoDetalleCtrl.dispose();
    super.dispose();
  }

  String _obtenerMensajeSos({bool esModoChoque = false}) {
    final usuario = AuthService().usuarioActual;
    final nombre =
        usuario != null &&
            !usuario.esInvitado &&
            usuario.fullName.trim().isNotEmpty
        ? usuario.fullName.trim()
        : context.tr('sos_usuario_registrado');
    final telefono = usuario?.phone;

    String motivo;
    if (esModoChoque) {
      motivo = context.tr('sos_motivo_choque_auto');
    } else if (_motivoDetalleCtrl.text.trim().isNotEmpty) {
      motivo =
          '${context.tr(_motivoSeleccionadoKey)} (${_motivoDetalleCtrl.text.trim()})';
    } else {
      motivo = context.tr(_motivoSeleccionadoKey);
    }

    return _sosService.generarMensajeEmergencia(
      nombreUsuario: nombre,
      telefonoUsuario: telefono,
      motivoAccidente: motivo,
    );
  }

  bool _verificarAutenticacionOpcion() {
    final usuario = AuthService().usuarioActual;
    if (usuario == null || usuario.esInvitado) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.lock_outline_rounded, color: Color(0xFFD32F2F)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('sos_identificacion_requerida'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            context.tr('sos_identificacion_msg'),
            style: const TextStyle(fontSize: 13, height: 1.35),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(context.tr('sos_cancelar')),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColores.naranjaBoton,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const PantallaLogin(abrirComoModal: true),
                  ),
                );
              },
              child: Text(context.tr('sos_iniciar_sesion')),
            ),
          ],
        ),
      );
      return false;
    }
    return true;
  }

  Future<ResultadoRegistroSos> _registrarAlertaEnBackend({
    String? motivo,
  }) async {
    final resultado = await _sosService.registrarAlertaSos(
      mensajeAlerta: _obtenerMensajeSos(),
      motivo:
          motivo ??
          '${context.tr(_motivoSeleccionadoKey)}${_motivoDetalleCtrl.text.trim().isNotEmpty ? ' (${_motivoDetalleCtrl.text.trim()})' : ''}',
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: resultado.exitoso
              ? const Color(0xFF2E7D32)
              : const Color(0xFFE65100),
          content: Text(resultado.mensaje),
        ),
      );
    }
    return resultado;
  }

  Future<void> _iniciarCuentaRegresivaSos({bool esModoChoque = false}) async {
    if (!esModoChoque && !_verificarAutenticacionOpcion()) return;
    final contactos = _sosService.contactos;
    if (contactos.isEmpty) {
      _ejecutarAccionSos();
      return;
    }

    if (_sosService.permisoUbicacionConcedido.value) {
      await _sosService.actualizarUbicacionReal();
      if (mounted) setState(() {});
    }

    final mensaje = _obtenerMensajeSos(esModoChoque: esModoChoque);
    Clipboard.setData(ClipboardData(text: mensaje));

    if (!mounted) return;

    ModalCuentaRegresivaSos.mostrar(
      context: context,
      contactos: contactos,
      mensaje: mensaje,
      esModoChoque: esModoChoque,
      onCancelado: () {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('sos_alerta_cancelada'))),
        );
      },
      onDespachado: () {
        _registrarAlertaEnBackend(
          motivo: esModoChoque
              ? '${context.tr('sos_motivo_choque_modo')}: ${context.tr(_motivoSeleccionadoKey)}'
              : null,
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFD32F2F),
            content: Text(context.tr('sos_alerta_enviada')),
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sosService.sincronizarContactosOficiales().then((_) {
      if (mounted) setState(() {});
    });
    _sosService.refrescarEstadoSms();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver de los Ajustes del sistema hay que releer el permiso. Sin
    // esto el aviso se quedaba en "desactivado" para siempre: la pantalla
    // vive dentro de un IndexedStack y su initState no se repite.
    if (state == AppLifecycleState.resumed) {
      _sosService.refrescarEstadoSms();
    }
  }

  Widget _bannerEnvioAutomatico() {
    return ValueListenableBuilder<bool>(
      valueListenable: _sosService.smsAutomaticoDisponible,
      builder: (context, activo, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: _sosService.smsBloqueadoPorElSistema,
          builder: (context, bloqueado, _) {
            const verde = Color(0xFF2E7D32);
            const ambar = Color(0xFFB26A00);
            final color = activo ? verde : ambar;

            final String titulo;
            final String detalle;
            if (activo) {
              titulo = 'Envío automático activado';
              detalle = 'El SMS de auxilio se enviará solo, sin pasos extra.';
            } else if (bloqueado) {
              // MIUI y similares deniegan el SMS a las apps de fuera de Play
              // Store. Insistir no sirve: se explica y se deja de pedir.
              titulo = 'Tu teléfono bloquea el envío automático';
              detalle = 'No es un fallo de la app: algunos teléfonos no '
                  'permiten este permiso fuera de Play Store. El SOS seguirá '
                  'avisando por WhatsApp y abrirá Mensajes con el texto listo.';
            } else {
              titulo = 'Envío automático desactivado';
              detalle = 'Sin el permiso de SMS, la alerta abrirá la app de '
                  'mensajes para enviar a mano.';
            }

            return Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(
                    activo
                        ? Icons.bolt
                        : bloqueado
                            ? Icons.info_outline
                            : Icons.sms_failed_outlined,
                    color: color,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          detalle,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.3,
                            color: AppColores.grisTexto,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // El botón solo aparece cuando pedirlo puede servir de algo.
                  if (!activo && !bloqueado) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: ambar,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () => _sosService.asegurarPermisoSms(),
                      child: const Text('Activar'),
                    ),
                  ],
                ],
              ),
            );
          },
        final verde = const Color(0xFF2E7D32);
        final ambar = const Color(0xFFB26A00);
        final color = activo ? verde : ambar;
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(
                activo ? Icons.bolt : Icons.sms_failed_outlined,
                color: color,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      activo
                          ? context.tr('sos_envio_activado_titulo')
                          : context.tr('sos_envio_desactivado_titulo'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      activo
                          ? context.tr('sos_envio_activado_msg')
                          : context.tr('sos_envio_desactivado_msg'),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColores.grisTexto,
                      ),
                    ),
                  ],
                ),
              ),
              if (!activo) ...[
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: ambar,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () async {
                    final ok = await _sosService.asegurarPermisoSms();
                    if (!mounted) return;
                    if (!ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            context.tr('sos_permiso_sms_no_concedido'),
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(context.tr('sos_activar')),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _abrirDialogoContacto(BuildContext context, [int? indice]) {
    final contactos = _sosService.contactos;
    final ContactoEmergencia? contactoActual =
        (indice != null && indice < contactos.length)
        ? contactos[indice]
        : null;
    if (contactoActual == null && contactos.length >= SosService.maxContactos) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context
                .tr('sos_max_contactos')
                .replaceAll('{n}', '${SosService.maxContactos}'),
          ),
        ),
      );
      return;
    }
    final nombreCtrl = TextEditingController(
      text: contactoActual?.nombre ?? '',
    );
    final telCtrl = TextEditingController(text: contactoActual?.telefono ?? '');
    final relCtrl = TextEditingController(text: contactoActual?.relacion ?? '');
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFE53935).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.person_add_alt_1,
                  color: Color(0xFFE53935),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  contactoActual == null
                      ? context.tr('sos_registrar_contacto')
                      : context.tr('sos_editar_contacto'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColores.marronOscuro,
                  ),
                ),
              ),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.tr('sos_contacto_info'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColores.grisTexto,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: nombreCtrl,
                    decoration: InputDecoration(
                      labelText: context.tr('sos_nombre_apellido'),
                      prefixIcon: const Icon(Icons.person_outline),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? context.tr('sos_error_nombre_contacto')
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: telCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: context.tr('sos_numero_telefonico'),
                      hintText: '+51 987654321',
                      prefixIcon: const Icon(Icons.phone_outlined),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return context.tr('sos_error_numero_telefono');
                      }
                      if (v.trim().length < 6) {
                        return context.tr('sos_error_numero_invalido');
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: relCtrl,
                    decoration: InputDecoration(
                      labelText: context.tr('sos_parentesco'),
                      hintText: context.tr('sos_parentesco_hint'),
                      prefixIcon: const Icon(Icons.people_outline),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                context.tr('sos_cancelar'),
                style: const TextStyle(color: AppColores.grisTexto),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE53935),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  _sosService.guardarContacto(
                    indice: indice,
                    nombre: nombreCtrl.text,
                    telefono: telCtrl.text,
                    relacion: relCtrl.text,
                  );
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.tr('sos_contacto_guardado')),
                      backgroundColor: Colors.green,
                    ),
                  );
                }
              },
              child: Text(context.tr('sos_guardar')),
            ),
          ],
        );
      },
    );
  }

  void _abrirDialogoMiTelefono(BuildContext context) {
    final usuario = AuthService().usuarioActual;
    final telCtrl = TextEditingController(text: usuario?.phone ?? '');
    final nombreCtrl = TextEditingController(
      text: (usuario != null && !usuario.esInvitado) ? usuario.fullName : '',
    );
    final formKey = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColores.naranjaBoton.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.phone_android_rounded,
                  color: AppColores.naranjaBoton,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.tr('sos_mi_telefono_titulo'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColores.marronOscuro,
                  ),
                ),
              ),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('sos_mi_telefono_info'),
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColores.grisTexto,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (usuario == null || usuario.esInvitado) ...[
                    TextFormField(
                      controller: nombreCtrl,
                      decoration: InputDecoration(
                        labelText: context.tr('sos_tu_nombre_completo'),
                        prefixIcon: const Icon(Icons.person_outline),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? context.tr('sos_error_tu_nombre')
                          : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: telCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: context.tr('sos_tu_numero_celular'),
                      hintText: '+51 987 654 321',
                      prefixIcon: const Icon(Icons.phone_outlined),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return context.tr('sos_error_tu_numero');
                      }
                      if (v.trim().length < 6) {
                        return context.tr('sos_error_numero_invalido');
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                context.tr('sos_cancelar'),
                style: const TextStyle(color: AppColores.grisTexto),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColores.naranjaBoton,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () async {
                if (formKey.currentState?.validate() ?? false) {
                  await AuthService().actualizarPerfil(
                    fullName:
                        (usuario == null || usuario.esInvitado) &&
                            nombreCtrl.text.trim().isNotEmpty
                        ? nombreCtrl.text.trim()
                        : null,
                    phone: telCtrl.text.trim(),
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (context.mounted) {
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(context.tr('sos_numero_registrado')),
                        backgroundColor: const Color(0xFF2E7D32),
                      ),
                    );
                  }
                }
              },
              child: Text(context.tr('sos_guardar')),
            ),
          ],
        );
      },
    );
  }

  Future<void> _ejecutarAccionSos() async {
    if (!_verificarAutenticacionOpcion()) return;
    final contacto = _sosService.contactoPrincipal;
    final contactos = _sosService.contactos;
    if (contacto == null) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: Colors.orange,
                size: 28,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(context.tr('sos_contacto_requerido_titulo')),
              ),
            ],
          ),
          content: Text(context.tr('sos_contacto_requerido_msg')),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFE53935),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _abrirDialogoContacto(context);
              },
              child: Text(
                context.tr('sos_registrar_contacto_ahora'),
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      );
      return;
    }

    if (_sosService.permisoUbicacionConcedido.value) {
      await _sosService.actualizarUbicacionReal();
      if (mounted) setState(() {});
    }

    final mensaje = _obtenerMensajeSos(esModoChoque: false);
    Clipboard.setData(ClipboardData(text: mensaje));

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFFEBEE),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.shield_outlined,
                        color: Color(0xFFD32F2F),
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('sos_enviar_alerta'),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: AppColores.marronOscuro,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            contactos.length > 1
                                ? context
                                      .tr('sos_se_avisara_contactos')
                                      .replaceAll('{n}', '${contactos.length}')
                                : context
                                      .tr('sos_contacto_label')
                                      .replaceAll('{nombre}', contacto.nombre)
                                      .replaceAll(
                                        '{telefono}',
                                        contacto.telefono,
                                      ),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColores.grisTexto,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFA5D6A7)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.gps_fixed,
                        color: Color(0xFF2E7D32),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr('sos_coords_listas'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1B5E20),
                              ),
                            ),
                            Text(
                              _sosService.permisoUbicacionConcedido.value
                                  ? context.tr('sos_coords_en_vivo')
                                  : context.tr('sos_coords_no_concedidas'),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF2E7D32),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFD32F2F),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 3,
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      Clipboard.setData(ClipboardData(text: mensaje));
                      _registrarAlertaEnBackend();
                      await _sosService.enviarAlertaAutomatica(
                        mensaje: mensaje,
                        descripcionAccidente: _motivoDetalleCtrl.text,
                      );
                    },
                    child: Row(
                      children: [
                        const Icon(
                          Icons.flash_on,
                          size: 24,
                          color: Colors.yellowAccent,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                context.tr('sos_enviar_whatsapp_sms'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                context.tr('sos_enviar_whatsapp_sms_sub'),
                                style: const TextStyle(
                                  fontSize: 11,
                                  height: 1.25,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.chat_bubble_outline, size: 18),
                        label: Text(
                          context.tr('sos_whatsapp'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          _registrarAlertaEnBackend();
                          await _sosService.abrirWhatsApp(
                            telefono: contacto.telefono,
                            mensaje: mensaje,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1976D2),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.sms_outlined, size: 18),
                        label: Text(
                          context.tr('sos_sms'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          _registrarAlertaEnBackend();
                          await _sosService.abrirSms(
                            telefono: contacto.telefono,
                            mensaje: mensaje,
                          );
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF2E7D32),
                      side: const BorderSide(
                        color: Color(0xFF2E7D32),
                        width: 1.5,
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.phone),
                    label: Text(
                      context
                          .tr('sos_llamar_a')
                          .replaceAll('{nombre}', contacto.nombre),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _sosService.llamarNumero(telefono: contacto.telefono);
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: TextButton.icon(
                    icon: const Icon(
                      Icons.copy,
                      size: 16,
                      color: AppColores.grisTexto,
                    ),
                    label: Text(
                      context.tr('sos_copiar_manual'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColores.grisTexto,
                      ),
                    ),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: mensaje));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.tr('sos_mensaje_copiado')),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColores.arenaFondo,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  if (widget.mostrarBotonAtras)
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back,
                        color: AppColores.marronOscuro,
                      ),
                      onPressed: () {
                        if (Navigator.canPop(context)) {
                          Navigator.pop(context);
                        } else {
                          NavegacionService.irAInicio();
                        }
                      },
                    )
                  else
                    const SizedBox(width: 48),
                  Expanded(
                    child: Text(
                      context.tr('sos_titulo'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppColores.marronOscuro,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.help_outline,
                      color: AppColores.marronOscuro,
                    ),
                    onPressed: () => _mostrarModalInfoTecnica(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 6,
                ),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFD32F2F), Color(0xFFB71C1C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFD32F2F).withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.shield,
                              color: Colors.white,
                              size: 28,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                context.tr('sos_boton_emergencia'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('sos_boton_emergencia_msg'),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFFD32F2F),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 2,
                            ),
                            icon: const Icon(
                              Icons.warning_amber_rounded,
                              color: Color(0xFFD32F2F),
                              size: 24,
                            ),
                            label: Text(
                              context.tr('sos_activar_emergencia'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                            onPressed: () =>
                                _iniciarCuentaRegresivaSos(esModoChoque: false),
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.touch_app, size: 17),
                            label: Text(
                              context.tr('sos_opciones_manuales'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: _ejecutarAccionSos,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _bannerEnvioAutomatico(),
                  const SizedBox(height: 14),
                  // TARJETA REPORTE DIRCETUR
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFFC62828).withValues(alpha: 0.2),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const PantallaReporteIncidencia(),
                            ),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFC62828)
                                      .withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.campaign_outlined,
                                  color: Color(0xFFC62828),
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.tr('sos_reportar_incidencia'),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: AppColores.marronOscuro,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      context.tr('sos_reportar_incidencia_sub'),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColores.grisTexto,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.arrow_forward_ios,
                                size: 16,
                                color: Color(0xFFC62828),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // TARJETA DETECCIÓN DE CHOQUES
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _detectorChoqueActivo
                            ? const Color(0xFFD32F2F).withValues(alpha: 0.3)
                            : Colors.grey.shade300,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: _detectorChoqueActivo
                                    ? const Color(0xFFFFEBEE)
                                    : Colors.grey.shade100,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.car_crash_rounded,
                                color: _detectorChoqueActivo
                                    ? const Color(0xFFD32F2F)
                                    : Colors.grey,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    context.tr('sos_deteccion_titulo'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: AppColores.marronOscuro,
                                    ),
                                  ),
                                  Text(
                                    _detectorChoqueActivo
                                        ? context.tr('sos_deteccion_activa')
                                        : context.tr('sos_deteccion_pausada'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: _detectorChoqueActivo
                                          ? const Color(0xFF2E7D32)
                                          : AppColores.grisTexto,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _detectorChoqueActivo,
                              activeColor: const Color(0xFFD32F2F),
                              onChanged: _onToggleDetectorChoque,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('sos_deteccion_msg'),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColores.grisTexto,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFD32F2F),
                              side: const BorderSide(color: Color(0xFFD32F2F)),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: Text(
                              context.tr('sos_simular_choque'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: () =>
                                _iniciarCuentaRegresivaSos(esModoChoque: true),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _seccionContacto(context),
                  const SizedBox(height: 16),
                  _seccionUbicacion(),
                  const SizedBox(height: 16),
                  _seccionVistaPreviaMensaje(),
                  const SizedBox(height: 16),
                  _seccionNumerosOficiales(context),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _seccionContacto(BuildContext context) {
    return ValueListenableBuilder<List<ContactoEmergencia>>(
      valueListenable: _sosService.contactosNotifier,
      builder: (context, contactos, _) {
        final existe = contactos.isNotEmpty;
        final puedeAgregar = contactos.length < SosService.maxContactos;
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: existe
                  ? Colors.green.withValues(alpha: 0.4)
                  : Colors.orange.withValues(alpha: 0.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    existe ? Icons.verified_user : Icons.warning_amber_rounded,
                    color: existe ? Colors.green : Colors.orange,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${context.tr('sos_contactos_confianza')} (${contactos.length}/${SosService.maxContactos})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColores.marronOscuro,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (puedeAgregar)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: AppColores.naranjaBoton,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(context.tr('sos_agregar')),
                      onPressed: () => _abrirDialogoContacto(context),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (existe) ...[
                for (var i = 0; i < contactos.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: i == 0
                              ? const Color(0xFFFFEBEE)
                              : AppColores.arenaFondo,
                          child: Icon(
                            i == 0 ? Icons.star_rounded : Icons.person,
                            size: 20,
                            color: i == 0
                                ? const Color(0xFFD32F2F)
                                : AppColores.marronOscuro,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                contactos[i].nombre,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: AppColores.marronOscuro,
                                ),
                              ),
                              Text(
                                i == 0
                                    ? '${contactos[i].telefono} • ${context.tr('sos_principal')}'
                                    : '${contactos[i].telefono} • ${contactos[i].relacion}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColores.grisTexto,
                                ),
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: context.tr('sos_opciones_contacto'),
                          icon: const Icon(Icons.more_vert, color: Colors.grey),
                          onSelected: (accion) {
                            if (accion == 'editar') {
                              _abrirDialogoContacto(context, i);
                            } else if (accion == 'principal') {
                              _sosService.marcarComoPrincipal(i);
                            } else if (accion == 'eliminar') {
                              _sosService.eliminarContacto(i);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'editar',
                              child: Text(context.tr('sos_editar')),
                            ),
                            if (i > 0)
                              PopupMenuItem(
                                value: 'principal',
                                child: Text(context.tr('sos_marcar_principal')),
                              ),
                            PopupMenuItem(
                              value: 'eliminar',
                              child: Text(context.tr('sos_eliminar')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (contactos.length > 1)
                  Text(
                    context.tr('sos_multiples_contactos'),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColores.grisTexto,
                    ),
                  ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Color(0xFFE65100),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.tr('sos_sin_contactos'),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFFE65100),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const Divider(height: 20),
              ValueListenableBuilder<UsuarioModelo?>(
                valueListenable: AuthService().usuarioNotifier,
                builder: (context, usuario, _) {
                  final tieneNombre =
                      usuario != null &&
                      !usuario.esInvitado &&
                      usuario.fullName.trim().isNotEmpty;
                  final tieneTelefono =
                      usuario?.phone != null &&
                      usuario!.phone!.trim().isNotEmpty;

                  return Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: tieneTelefono
                              ? const Color(0xFFE8F5E9)
                              : Colors.orange.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          tieneTelefono
                              ? Icons.phone_android
                              : Icons.phone_android_outlined,
                          color: tieneTelefono
                              ? const Color(0xFF2E7D32)
                              : Colors.deepOrange,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tieneNombre
                                  ? '${context.tr('sos_remitente')}: ${usuario.fullName}'
                                  : context.tr('sos_mi_numero_remitente'),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColores.marronOscuro,
                              ),
                            ),
                            Text(
                              tieneTelefono
                                  ? '${context.tr('sos_mi_numero')}: ${usuario.phone}'
                                  : context.tr('sos_sin_numero'),
                              style: TextStyle(
                                fontSize: 11,
                                color: tieneTelefono
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFFE65100),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: AppColores.naranjaBoton,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        onPressed: () => _abrirDialogoMiTelefono(context),
                        child: Text(
                          tieneTelefono
                              ? context.tr('sos_cambiar')
                              : context.tr('sos_registrar'),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _seccionUbicacion() {
    return ValueListenableBuilder<bool>(
      valueListenable: _sosService.permisoUbicacionConcedido,
      builder: (context, tienePermiso, _) {
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          color: AppColores.marronOscuro,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            context.tr('sos_ubicacion_mensaje'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppColores.marronOscuro,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    activeThumbColor: AppColores.naranjaBoton,
                    value: tienePermiso,
                    onChanged: (val) => _sosService.setPermisoUbicacion(val),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (tienePermiso) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_circle,
                      color: Colors.green,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${context.tr('sos_ubicacion_activa')}: ${_sosService.lugarReferencia} (${_sosService.latitudActual}, ${_sosService.longitudActual})',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.black87,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.warning, color: Colors.orange, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        context.tr('sos_ubicacion_desactivada'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColores.grisTexto,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _seccionVistaPreviaMensaje() {
    return AnimatedBuilder(
      animation: Listenable.merge([
        _sosService.contactosNotifier,
        _sosService.permisoUbicacionConcedido,
        AuthService().usuarioNotifier,
      ]),
      builder: (context, _) {
        final mensaje = _obtenerMensajeSos();
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.preview_outlined,
                          color: AppColores.marronOscuro,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            context.tr('sos_vista_previa'),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppColores.marronOscuro,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: context.tr('sos_cambiar_motivo'),
                    icon: const Icon(
                      Icons.tune,
                      size: 18,
                      color: AppColores.naranjaBoton,
                    ),
                    onSelected: (val) {
                      setState(() => _motivoSeleccionadoKey = val);
                    },
                    itemBuilder: (ctx) => _opcionesAccidentesKeys.map((key) {
                      return PopupMenuItem<String>(
                        value: key,
                        child: Text(
                          context.tr(key),
                          style: const TextStyle(fontSize: 12),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber,
                    size: 13,
                    color: Color(0xFFD32F2F),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '${context.tr('sos_motivo')}: ${context.tr(_motivoSeleccionadoKey)}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFD32F2F),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColores.arenaFondo,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  mensaje,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColores.marronOscuro,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _seccionNumerosOficiales(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.local_phone_outlined,
                color: AppColores.marronOscuro,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('sos_centrales'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColores.marronOscuro,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ..._sosService.numerosOficiales.map((item) {
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColores.arenaFondo.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColores.marronOscuro.withValues(alpha: 0.08),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        child: Text(
                          item.numero,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFD32F2F),
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.phone_in_talk,
                              size: 20,
                              color: Color(0xFF2E7D32),
                            ),
                            tooltip: context.tr('sos_llamar_inmediato'),
                            onPressed: () =>
                                _sosService.llamarNumero(telefono: item.numero),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(
                              Icons.copy,
                              size: 18,
                              color: AppColores.marronOscuro,
                            ),
                            tooltip: context.tr('sos_copiar_numero'),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: item.numero),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    context
                                        .tr('sos_numero_copiado')
                                        .replaceAll('{numero}', item.numero),
                                  ),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.nombre,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppColores.marronOscuro,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.descripcion,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColores.grisTexto,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  void _mostrarModalInfoTecnica(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.security_rounded, color: Color(0xFFD32F2F)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.tr('sos_guia_titulo'),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _bullet(
                context,
                Icons.touch_app_rounded,
                AppColores.naranjaBoton,
                context.tr('sos_guia_punto_1'),
              ),
              const SizedBox(height: 12),
              _bullet(
                context,
                Icons.gps_fixed,
                const Color(0xFF2E7D32),
                context.tr('sos_guia_punto_2'),
              ),
              const SizedBox(height: 12),
              _bullet(
                context,
                Icons.phone_in_talk,
                const Color(0xFF1976D2),
                context.tr('sos_guia_punto_3'),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColores.marronOscuro,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('entendido')),
          ),
        ],
      ),
    );
  }

  Widget _bullet(
    BuildContext context,
    IconData icono,
    Color color,
    String texto,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            texto,
            style: const TextStyle(fontSize: 13, height: 1.35),
          ),
        ),
      ],
    );
  }
}
