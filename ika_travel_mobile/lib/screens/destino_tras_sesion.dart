import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import 'admin/pantalla_admin.dart';
import 'main_scaffold.dart';

/// A dónde va la persona justo después de iniciar sesión.
///
/// Existe porque esta decisión se tomaba suelta en cada pantalla: el login
/// empujaba `MainScaffold` a mano sin mirar el rol, y la verificación por
/// código hacía lo mismo. Así, la cuenta de fiscalización DIRCETUR caía en la
/// app de turista y su panel solo se alcanzaba escondido en Ajustes.
///
/// Con un solo sitio que lo resuelva, añadir mañana otra pantalla de entrada
/// no vuelve a abrir el agujero: basta con llamar aquí.
Widget destinoTrasIniciarSesion() {
  final usuario = AuthService().usuarioActual;
  if (usuario != null && usuario.esAdminDircetur) {
    // Ese rol no usa la app de turista: ni pestañas, ni SOS, ni gustos.
    return const PantallaAdmin();
  }
  return const MainScaffold();
}
