import 'package:flutter/material.dart';

import '../config/colores_tema.dart';
import '../config/idioma_manager.dart';
import '../config/tema.dart';
import '../config/traducciones.dart';
import '../config/traducciones_scope.dart';

/// Modal que se muestra tras iniciar sesión con Google para que el usuario
/// elija entre los idiomas disponibles y actualice toda la aplicación.
class ModalIdiomaGoogle {
  static Future<String?> mostrar(BuildContext context) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _DialogoIdiomaGoogle(),
    );
  }
}

class _DialogoIdiomaGoogle extends StatelessWidget {
  const _DialogoIdiomaGoogle();

  static const Map<String, String> _etiquetasCortas = {
    'es': 'ES',
    'en': 'EN',
    'ja': 'JA',
  };

  @override
  Widget build(BuildContext context) {
    final colorFondo = TemaApp.tarjeta(context);
    final colorTexto = TemaApp.texto(context);
    final colorTextoSec = TemaApp.textoSecundario(context);
    final actual = context.locale.languageCode;

    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: colorFondo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColores.naranjaBoton.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.language_rounded,
                color: AppColores.naranjaBoton,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr('seleccionar_idioma'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: colorTexto,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('selecciona_tu_idioma_desc'),
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: colorTextoSec,
              ),
            ),
            const SizedBox(height: 16),
            ...Traducciones.supportedLocales.map((loc) {
              final code = loc.languageCode;
              final nombre = Traducciones.nombresIdioma[code] ?? code;
              final seleccionado = code == actual;

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    cambiarIdioma(code);
                    Navigator.of(context).pop(code);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: seleccionado
                          ? AppColores.naranjaBoton.withValues(alpha: 0.12)
                          : TemaApp.fondo(context),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: seleccionado
                            ? AppColores.naranjaBoton
                            : colorTextoSec.withValues(alpha: 0.2),
                        width: seleccionado ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: seleccionado
                                ? AppColores.naranjaBoton
                                : colorTextoSec.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _etiquetasCortas[code] ?? code.toUpperCase(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: seleccionado ? Colors.white : colorTexto,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            nombre,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: seleccionado
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: colorTexto,
                            ),
                          ),
                        ),
                        Icon(
                          seleccionado
                              ? Icons.check_circle_rounded
                              : Icons.arrow_forward_ios_rounded,
                          size: seleccionado ? 20 : 14,
                          color: seleccionado
                              ? AppColores.naranjaBoton
                              : colorTextoSec,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
