import 'package:flutter/material.dart';

import '../config/colores_tema.dart';

/// Campo de formulario con el estilo de Ika Travel (etiqueta arriba, caja
/// redondeada con icono). Extraído de la pantalla de registro para que el
/// registro y la edición de perfil se vean igual.
///
/// Con `bloqueado: true` el campo es de solo lectura: fondo gris atenuado,
/// texto secundario, candado a la derecha y sin foco ni cursor.
class CampoFormularioIka extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData? icono;
  final Widget? sufijo;
  final String? helper;
  final String? prefijoTexto;
  final TextInputType? keyboardType;
  final bool obscure;
  final bool bloqueado;
  final bool enabled;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final Key? campoKey;

  const CampoFormularioIka({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.icono,
    this.sufijo,
    this.helper,
    this.prefijoTexto,
    this.keyboardType,
    this.obscure = false,
    this.bloqueado = false,
    this.enabled = true,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.validator,
    this.onChanged,
    this.campoKey,
  });

  @override
  Widget build(BuildContext context) {
    final colorFondo = TemaApp.fondo(context);
    final colorTexto = TemaApp.texto(context);
    final colorTextoSec = TemaApp.textoSecundario(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colorTextoSec,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: bloqueado
                ? colorTextoSec.withValues(alpha: 0.08)
                : colorFondo.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: colorTextoSec.withValues(alpha: bloqueado ? 0.08 : 0.15),
              width: 1,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (icono != null) ...[
                Icon(
                  icono,
                  color: colorTextoSec.withValues(alpha: bloqueado ? 0.6 : 1),
                  size: 22,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: TextFormField(
                  key: campoKey,
                  controller: controller,
                  keyboardType: keyboardType,
                  obscureText: obscure,
                  readOnly: bloqueado,
                  enabled: enabled,
                  enableInteractiveSelection: !bloqueado,
                  canRequestFocus: !bloqueado,
                  textCapitalization: textCapitalization,
                  textInputAction: textInputAction,
                  validator: validator,
                  onChanged: onChanged,
                  style: TextStyle(
                    color: bloqueado ? colorTextoSec : colorTexto,
                    fontSize: 15,
                  ),
                  decoration: InputDecoration(
                    hintText: hint,
                    helperText: helper,
                    helperMaxLines: 2,
                    errorMaxLines: 3,
                    prefixText: prefijoTexto,
                    prefixStyle: TextStyle(color: colorTextoSec, fontSize: 15),
                    hintStyle: TextStyle(
                      color: colorTextoSec.withValues(alpha: 0.5),
                      fontSize: 14,
                    ),
                    helperStyle: TextStyle(
                      color: colorTextoSec.withValues(alpha: 0.7),
                      fontSize: 11,
                    ),
                    suffixIcon: bloqueado
                        ? Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                            color: colorTextoSec.withValues(alpha: 0.7),
                          )
                        : sufijo,
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    filled: false,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
