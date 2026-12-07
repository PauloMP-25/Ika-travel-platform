import 'package:flutter/material.dart';

/// Paleta y medidas del panel de administración, tomadas del diseño de Figma
/// (archivo TurismoP, marcos A1 a A8).
///
/// Vive aparte del tema de la app de turista a propósito: el panel es una
/// interfaz de trabajo, con su propio lenguaje visual (fondo crema, tarjetas
/// blancas de borde fino, mucha tabla y mucho indicador). Mezclarlos
/// terminaría arrastrando un estilo al otro.
class TemaAdmin {
  // --- Fondos ---
  /// Fondo general del panel.
  static const Color fondo = Color(0xFFFBF7F2);

  /// Fondo del menú lateral (en móvil, del cajón de navegación).
  static const Color fondoMenu = Color(0xFFFDFAF6);

  /// Tarjetas y tablas.
  static const Color tarjeta = Colors.white;

  /// Borde de las tarjetas: muy suave, casi un matiz del fondo.
  static const Color borde = Color(0xFFEFE7DE);

  /// Separadores dentro de una tarjeta.
  static const Color separador = Color(0xFFF3EDE6);

  // --- Texto ---
  static const Color texto = Color(0xFF2B2622);
  static const Color textoSuave = Color(0xFF7A6F66);
  static const Color textoTenue = Color(0xFFA4998F);

  // --- Acentos ---
  /// Naranja de marca: acciones principales y elemento activo del menú.
  static const Color naranja = Color(0xFFF97316);
  static const Color naranjaSuave = Color(0xFFFDEEE4);

  /// Turquesa: acciones de aviso a turistas.
  static const Color turquesa = Color(0xFF35B6C9);

  // --- Estados ---
  static const Color verde = Color(0xFF16A34A);
  static const Color verdeSuave = Color(0xFFDCFCE7);
  static const Color ambar = Color(0xFFB45309);
  static const Color ambarSuave = Color(0xFFFEF3C7);
  static const Color rojo = Color(0xFFDC2626);
  static const Color rojoSuave = Color(0xFFFEE2E2);
  static const Color azul = Color(0xFF2563EB);
  static const Color azulSuave = Color(0xFFDBEAFE);

  // --- Medidas ---
  static const double radio = 12;
  static const double radioChip = 20;
  static const double espacio = 12;
  static const double espacioSeccion = 16;

  /// Relleno lateral de las pantallas. En el diseño de escritorio son 24;
  /// en un teléfono 16 deja más sitio al contenido sin que apriete.
  static const EdgeInsets margenPantalla =
      EdgeInsets.symmetric(horizontal: 16, vertical: 14);

  static BoxDecoration get decoracionTarjeta => BoxDecoration(
        color: tarjeta,
        borderRadius: BorderRadius.circular(radio),
        border: Border.all(color: borde),
      );

  // --- Tipografía ---
  static const TextStyle tituloPantalla = TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.w700,
    color: texto,
    height: 1.2,
  );

  static const TextStyle subtituloPantalla = TextStyle(
    fontSize: 12.5,
    color: textoSuave,
    height: 1.35,
  );

  static const TextStyle tituloSeccion = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    color: texto,
  );

  static const TextStyle etiqueta = TextStyle(
    fontSize: 11.5,
    color: textoSuave,
  );

  static const TextStyle dato = TextStyle(
    fontSize: 13.5,
    fontWeight: FontWeight.w600,
    color: texto,
  );

  static const TextStyle cifra = TextStyle(
    fontSize: 25,
    fontWeight: FontWeight.w700,
    color: texto,
    height: 1.1,
  );
}
