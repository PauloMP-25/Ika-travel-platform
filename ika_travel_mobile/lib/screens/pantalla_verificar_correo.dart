import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../config/colores_tema.dart';
import '../config/tema.dart';
import '../services/auth_service.dart';
import 'destino_tras_sesion.dart';

class PantallaVerificarCorreo extends StatefulWidget {
  final String email;
  final String password;

  const PantallaVerificarCorreo({
    super.key,
    required this.email,
    required this.password,
  });

  @override
  State<PantallaVerificarCorreo> createState() =>
      _PantallaVerificarCorreoState();
}

class _PantallaVerificarCorreoState extends State<PantallaVerificarCorreo> {
  final List<TextEditingController> _controllers = List.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _focusNodes = List.generate(6, (_) => FocusNode());

  Timer? _timer;
  int _segundosRestantes = 600; // 10 minutos máximo
  bool _verificando = false;
  bool _reenviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _iniciarContador();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNodes[0].requestFocus();
    });
  }

  void _iniciarContador() {
    _timer?.cancel();
    setState(() => _segundosRestantes = 600);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_segundosRestantes > 0) {
        setState(() => _segundosRestantes--);
      } else {
        timer.cancel();
      }
    });
  }

  String get _tiempoFormateado {
    final min = (_segundosRestantes ~/ 60).toString().padLeft(2, '0');
    final seg = (_segundosRestantes % 60).toString().padLeft(2, '0');
    return '$min:$seg';
  }

  String get _codigoActual => _controllers.map((c) => c.text.trim()).join();

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in _controllers) {
      c.dispose();
    }
    for (final f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _onDigitoChanged(int index, String value) {
    if (value.length > 1) {
      // Si el usuario pega los 6 dígitos de golpe
      final digitos = value.replaceAll(RegExp(r'\D'), '');
      for (int i = 0; i < 6 && i < digitos.length; i++) {
        _controllers[i].text = digitos[i];
      }
      if (digitos.length >= 6) {
        _focusNodes[5].unfocus();
        _verificarCodigo();
      }
      return;
    }

    if (value.isNotEmpty) {
      if (index < 5) {
        _focusNodes[index + 1].requestFocus();
      } else {
        _focusNodes[index].unfocus();
        if (_codigoActual.length == 6) {
          _verificarCodigo();
        }
      }
    } else if (index > 0) {
      _focusNodes[index - 1].requestFocus();
    }
  }

  Future<void> _verificarCodigo() async {
    final codigo = _codigoActual;
    if (codigo.length != 6) {
      setState(() => _error = 'Ingresa los 6 dígitos del código.');
      return;
    }
    if (_segundosRestantes <= 0) {
      setState(
        () => _error = 'El código ha expirado. Solicita uno nuevo.',
      );
      return;
    }

    setState(() {
      _verificando = true;
      _error = null;
    });

    try {
      final resp = await http
          .post(
            Uri.parse(ApiConfig.authVerifyEmail),
            headers: {
              ...ApiConfig.defaultHeaders,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'email': widget.email.trim().toLowerCase(),
              'code': codigo,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode == 200) {
        // Inicia sesión automáticamente ahora que la cuenta está verificada
        await AuthService().login(
          widget.email.trim(),
          widget.password,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('¡Cuenta verificada correctamente!'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.of(context).pushAndRemoveUntil(
          // Normalmente aquí llega un turista recién registrado, pero la
          // decisión se delega igual: si algún día se verifica por código una
          // cuenta de fiscalización, tampoco debe caer en la app de turista.
          MaterialPageRoute(builder: (_) => destinoTrasIniciarSesion()),
          (_) => false,
        );
      } else {
        String msg = 'Código incorrecto o expirado.';
        try {
          final body = jsonDecode(utf8.decode(resp.bodyBytes));
          if (body['detail'] != null) msg = body['detail'].toString();
        } catch (_) {}
        setState(() => _error = msg);
      }
    } catch (_) {
      setState(
        () => _error = 'Error de conexión con el servidor. Intenta nuevamente.',
      );
    } finally {
      if (mounted) setState(() => _verificando = false);
    }
  }

  Future<void> _reenviarCodigo() async {
    setState(() {
      _reenviando = true;
      _error = null;
    });
    try {
      final resp = await http
          .post(
            Uri.parse(ApiConfig.authResendVerification),
            headers: {
              ...ApiConfig.defaultHeaders,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'email': widget.email.trim().toLowerCase()}),
          )
          .timeout(const Duration(seconds: 15));

      if (resp.statusCode == 202 || resp.statusCode == 200) {
        for (final c in _controllers) {
          c.clear();
        }
        _iniciarContador();
        if (mounted) {
          _focusNodes[0].requestFocus();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Nuevo código enviado a tu correo (válido 10 min).'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        setState(() => _error = 'No se pudo reenviar el código.');
      }
    } catch (_) {
      setState(() => _error = 'Error de conexión al reenviar el código.');
    } finally {
      if (mounted) setState(() => _reenviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorFondo = TemaApp.fondo(context);
    final colorTarjeta = TemaApp.tarjeta(context);
    final colorTexto = TemaApp.texto(context);
    final colorSec = TemaApp.textoSecundario(context);

    return Scaffold(
      backgroundColor: colorFondo,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: colorTexto),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: colorTarjeta,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColores.naranjaBoton.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.mark_email_read_rounded,
                        color: AppColores.naranjaBoton,
                        size: 42,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Verifica tu correo',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: colorTexto,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Enviamos un código único de 6 dígitos a:\n${widget.email}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: colorSec),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: (_segundosRestantes > 60
                                ? AppColores.naranjaBoton
                                : Colors.red)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.timer_outlined,
                            size: 16,
                            color: _segundosRestantes > 60
                                ? AppColores.naranjaBoton
                                : Colors.red,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _segundosRestantes > 0
                                ? 'Expira en $_tiempoFormateado'
                                : 'Código expirado',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: _segundosRestantes > 60
                                  ? AppColores.naranjaBoton
                                  : Colors.red,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: List.generate(6, (index) {
                        return SizedBox(
                          width: 46,
                          height: 56,
                          child: TextField(
                            controller: _controllers[index],
                            focusNode: _focusNodes[index],
                            textAlign: TextAlign.center,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: colorTexto,
                            ),
                            decoration: InputDecoration(
                              counterText: '',
                              filled: true,
                              fillColor: colorFondo,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: const BorderSide(
                                  color: AppColores.naranjaBoton,
                                  width: 2,
                                ),
                              ),
                            ),
                            onChanged: (v) => _onDigitoChanged(index, v),
                          ),
                        );
                      }),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red, fontSize: 13),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColores.naranjaBoton,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _verificando ? null : _verificarCodigo,
                        child: _verificando
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2.5,
                                ),
                              )
                            : const Text(
                                'Verificar cuenta',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _reenviando ? null : _reenviarCodigo,
                      child: Text(
                        _reenviando
                            ? 'Reenviando...'
                            : '¿No recibiste el código? Reenviar',
                        style: const TextStyle(
                          color: AppColores.naranjaBoton,
                          fontWeight: FontWeight.w600,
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
