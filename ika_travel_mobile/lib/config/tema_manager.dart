import 'package:flutter/material.dart';

import '../services/persistencia_service.dart';

const String _claveTemaGuardado = 'config_tema';

// Este ValueNotifier guarda si el modo oscuro está activo o no
final ValueNotifier<bool> modoOscuroActivo = ValueNotifier(false);

/// Carga la preferencia de modo oscuro guardada al iniciar la aplicación.
Future<void> cargarTemaGuardado() async {
  final datos = await PersistenciaService().leerJson(_claveTemaGuardado);
  if (datos != null && datos['modo_oscuro'] is bool) {
    modoOscuroActivo.value = datos['modo_oscuro'] as bool;
  }
}

/// Cambia el modo visual y persiste la preferencia localmente.
Future<void> toggleModoOscuro(bool isDark) async {
  modoOscuroActivo.value = isDark;
  await PersistenciaService().guardarJson(_claveTemaGuardado, {
    'modo_oscuro': isDark,
  });
}
