import 'package:flutter/material.dart';

import '../services/persistencia_service.dart';
import 'traducciones.dart';

const String _claveIdiomaGuardado = 'config_idioma';

final ValueNotifier<Locale> idiomaActivo = ValueNotifier(const Locale('es'));

/// Carga el idioma guardado localmente al iniciar la aplicación.
Future<void> cargarIdiomaGuardado() async {
  final datos = await PersistenciaService().leerJson(_claveIdiomaGuardado);
  final codigo = datos?['codigo']?.toString();
  if (codigo != null &&
      Traducciones.supportedLocales.any((l) => l.languageCode == codigo)) {
    idiomaActivo.value = Locale(codigo);
  }
}

/// Cambia el idioma activo y lo persiste localmente.
Future<void> cambiarIdioma(String codigoIdioma) async {
  if (Traducciones.supportedLocales.any(
    (l) => l.languageCode == codigoIdioma,
  )) {
    idiomaActivo.value = Locale(codigoIdioma);
    await PersistenciaService().guardarJson(_claveIdiomaGuardado, {
      'codigo': codigoIdioma,
    });
  }
}
