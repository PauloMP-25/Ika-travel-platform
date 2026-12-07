import 'package:flutter/material.dart';

import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../services/auth_service.dart';
import '../services/preferencias_service.dart';

/// Modal (hoja inferior) que aparece la primera vez que el usuario entra a la
/// app tras iniciar sesión. Recoge sus gustos de viaje para que la IA de
/// recomendaciones personalice los consejos.
class ModalPreferencias {
  static Future<void> mostrar(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ContenidoPreferencias(),
    );
  }
}

class _Opcion {
  /// Lo que se GUARDA como preferencia del usuario. Se queda en español a
  /// propósito: es el valor que ya está en las cuentas existentes y el que
  /// espera el backend, así que traducirlo rompería la personalización de
  /// quien cambie de idioma.
  final String etiqueta;

  /// Clave de traducción de lo que se MUESTRA. Antes se enseñaba `etiqueta`
  /// tal cual, y por eso el modal salía en español aunque la persona hubiera
  /// elegido inglés al entrar con Google.
  final String clave;
  final IconData icono;
  const _Opcion(this.etiqueta, this.clave, this.icono);
}

class _ContenidoPreferencias extends StatefulWidget {
  const _ContenidoPreferencias();

  @override
  State<_ContenidoPreferencias> createState() => _ContenidoPreferenciasState();
}

class _ContenidoPreferenciasState extends State<_ContenidoPreferencias> {
  static const List<_Opcion> _intereses = [
    _Opcion('Aventura y adrenalina', 'int_aventura', Icons.surfing_rounded),
    _Opcion('Gastronomía y pisco', 'int_gastronomia', Icons.wine_bar_rounded),
    _Opcion('Cultura e historia', 'int_cultura', Icons.account_balance_rounded),
    _Opcion('Naturaleza y mar', 'int_naturaleza', Icons.waves_rounded),
    _Opcion('Relax y bienestar', 'int_relax', Icons.spa_rounded),
    _Opcion('Fotografía', 'int_fotografia', Icons.photo_camera_rounded),
    _Opcion('Playas', 'int_playas', Icons.beach_access_rounded),
    _Opcion('Vida nocturna', 'int_nocturna', Icons.nightlife_rounded),
  ];

  static const List<_Opcion> _estilos = [
    _Opcion('Tranquilo', 'est_tranquilo', Icons.self_improvement_rounded),
    _Opcion('Equilibrado', 'est_equilibrado', Icons.balance_rounded),
    _Opcion('Aventurero', 'est_aventurero', Icons.hiking_rounded),
  ];

  static const List<_Opcion> _presupuestos = [
    _Opcion('Económico', 'pre_economico', Icons.savings_rounded),
    _Opcion('Medio', 'pre_medio', Icons.payments_rounded),
    _Opcion('Premium', 'pre_premium', Icons.diamond_rounded),
  ];

  static const List<_Opcion> _companias = [
    _Opcion('Solo', 'com_solo', Icons.person_rounded),
    _Opcion('Pareja', 'com_pareja', Icons.favorite_rounded),
    _Opcion('Familia', 'com_familia', Icons.family_restroom_rounded),
    _Opcion('Amigos', 'com_amigos', Icons.groups_rounded),
  ];

  final Set<String> _interesesSel = {};
  String _estilo = '';
  String _presupuesto = '';
  String _compania = '';
  bool _guardando = false;

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    final preferencias = PreferenciasService();
    await preferencias.guardar(
      intereses: _interesesSel.toList(),
      estilo: _estilo,
      presupuesto: _presupuesto,
      compania: _compania,
    );
    // Deja el perfil del usuario con los mismos gustos, para que "Mis
    // preferencias" (Ajustes) y la IA no muestren cosas distintas.
    await AuthService().actualizarPreferencias(preferencias.clavesDePerfil);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _omitir() async {
    await PreferenciasService().omitir();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // 1 a 3 gustos para poder continuar.
    final puedeGuardar = _interesesSel.isNotEmpty &&
        _interesesSel.length <= 3 &&
        !_guardando;
    // Bloquea el cierre por gesto/botón "atrás": solo Omitir o Continuar.
    return PopScope(
      canPop: false,
      child: _hoja(puedeGuardar),
    );
  }

  Widget _hoja(bool puedeGuardar) {
    return DraggableScrollableSheet(
      initialChildSize: 0.86,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColores.arenaFondo,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  children: [
                    _encabezado(),
                    const SizedBox(height: 22),
                    _bloque(
                      context.tr('pref_que_te_gusta'),
                      Icons.favorite_border_rounded,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _intereses
                            .map((o) => _chipMulti(o))
                            .toList(),
                      ),
                    ),
                    _bloque(
                      context.tr('pref_ritmo'),
                      Icons.speed_rounded,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _estilos
                            .map((o) => _chipUnico(
                                o, _estilo, (v) => setState(() => _estilo = v)))
                            .toList(),
                      ),
                    ),
                    _bloque(
                      context.tr('pref_presupuesto'),
                      Icons.account_balance_wallet_rounded,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _presupuestos
                            .map((o) => _chipUnico(o, _presupuesto,
                                (v) => setState(() => _presupuesto = v)))
                            .toList(),
                      ),
                    ),
                    _bloque(
                      context.tr('pref_con_quien'),
                      Icons.group_rounded,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _companias
                            .map((o) => _chipUnico(o, _compania,
                                (v) => setState(() => _compania = v)))
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
              _barraInferior(puedeGuardar),
            ],
          ),
        );
      },
    );
  }

  Widget _encabezado() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColores.naranjaBoton, AppColores.turquesaOasis],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.auto_awesome_rounded,
                color: Colors.white, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('pref_titulo'),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  context.tr('pref_sub'),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bloque(String titulo, IconData icono, Widget contenido) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icono, size: 18, color: AppColores.naranjaBoton),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColores.marronOscuro,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          contenido,
        ],
      ),
    );
  }

  Widget _chipMulti(_Opcion o) {
    final sel = _interesesSel.contains(o.etiqueta);
    return _chipBase(o, sel, () {
      if (sel) {
        setState(() => _interesesSel.remove(o.etiqueta));
      } else if (_interesesSel.length >= 3) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr('pref_max3')),
            backgroundColor: AppColores.marronOscuro,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
      } else {
        setState(() => _interesesSel.add(o.etiqueta));
      }
    });
  }

  Widget _chipUnico(_Opcion o, String valorActual, ValueChanged<String> onSel) {
    final sel = valorActual == o.etiqueta;
    return _chipBase(o, sel, () => onSel(sel ? '' : o.etiqueta));
  }

  Widget _chipBase(_Opcion o, bool sel, VoidCallback onTap) {
    // Sin este tope, un chip con texto largo y la letra del sistema en grande
    // se sale de la pantalla: dentro de un Wrap cada hijo se mide con ancho
    // infinito, así que nada lo obliga a quedarse dentro.
    final anchoMaximo = MediaQuery.sizeOf(context).width - 56;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: BoxConstraints(maxWidth: anchoMaximo),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: sel ? AppColores.naranjaBoton : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: sel
                ? AppColores.naranjaBoton
                : Colors.black.withValues(alpha: 0.10),
          ),
          boxShadow: sel
              ? [
                  BoxShadow(
                    color: AppColores.naranjaBoton.withValues(alpha: 0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              o.icono,
              size: 17,
              color: sel ? Colors.white : AppColores.turquesaOasis,
            ),
            const SizedBox(width: 7),
            // Flexible + el tope de arriba: si no cabe en una línea, el texto
            // baja a la siguiente en vez de desbordarse.
            Flexible(
              child: Text(
                context.tr(o.clave),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: sel ? Colors.white : AppColores.marronOscuro,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barraInferior(bool puedeGuardar) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + bottomInset),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: puedeGuardar ? _guardar : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColores.naranjaBoton,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppColores.naranjaBoton.withValues(alpha: 0.35),
                  disabledForegroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  elevation: 2,
                ),
                child: _guardando
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        context.tr('pref_guardar'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.bold),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _guardando ? null : _omitir,
              style: TextButton.styleFrom(
                foregroundColor: AppColores.grisTexto,
                minimumSize: const Size(double.infinity, 44),
              ),
              child: Text(
                context.tr('pref_omitir'),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
