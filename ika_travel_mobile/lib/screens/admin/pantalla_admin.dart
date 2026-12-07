import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../pantalla_bienvenida.dart';
import 'admin_alertas.dart';
import 'admin_catalogo.dart';
import 'admin_clima.dart';
import 'admin_configuracion.dart';
import 'admin_resumen.dart';
import 'tema_admin.dart';

/// Panel DIRCETUR: el armazón que sostiene las secciones de fiscalización.
///
/// El diseño de Figma está rotulado como "panel de la agencia"; aquí se usa
/// para el rol **administrador DIRCETUR**, que es el que existe en el backend
/// (`require_dircetur_admin`). Por eso quedan las secciones de supervisión
/// —catálogo, operadores, clima y alertas— y no las comerciales.
///
/// En el diseño de Figma la navegación es una columna fija a la izquierda.
/// En un teléfono esa columna se comería media pantalla, así que aquí vive
/// en un cajón lateral que se abre con el botón de las tres rayas. El orden
/// de las secciones, sus iconos y el pie con la cuenta se mantienen tal
/// cual: es lo que hace reconocible el panel.
class PantallaAdmin extends StatefulWidget {
  const PantallaAdmin({super.key});

  @override
  State<PantallaAdmin> createState() => _PantallaAdminState();
}

class _SeccionAdmin {
  final String nombre;
  final IconData icono;
  final Widget Function() construir;
  final int? insignia;

  const _SeccionAdmin(this.nombre, this.icono, this.construir, {this.insignia});
}

class _PantallaAdminState extends State<PantallaAdmin> {
  final _llaveScaffold = GlobalKey<ScaffoldState>();
  int _indice = 0;

  late final List<_SeccionAdmin> _secciones = [
    _SeccionAdmin('Resumen', Icons.bar_chart_rounded, () => const AdminResumen()),
    _SeccionAdmin('Catálogo y operadores', Icons.grid_view_rounded,
        () => const AdminCatalogo()),
    _SeccionAdmin('Clima y operación', Icons.wb_sunny_outlined,
        () => const AdminClima()),
    _SeccionAdmin('Alertas SOS', Icons.notifications_active_outlined,
        () => const AdminAlertas(), insignia: 0),
    _SeccionAdmin('Configuración', Icons.settings_outlined,
        () => const AdminConfiguracion()),
  ];

  void _ir(int i) {
    setState(() => _indice = i);
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final seccion = _secciones[_indice];

    return Scaffold(
      key: _llaveScaffold,
      backgroundColor: TemaAdmin.fondo,
      drawer: _cajon(),
      appBar: AppBar(
        backgroundColor: TemaAdmin.fondoMenu,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: TemaAdmin.texto),
        title: Row(
          children: [
            _logo(26),
            const SizedBox(width: 9),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Ika Travel',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: TemaAdmin.texto,
                    ),
                  ),
                  Text(
                    'Fiscalización DIRCETUR',
                    style: TextStyle(fontSize: 10.5, color: TemaAdmin.textoSuave),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout_rounded,
                size: 20, color: TemaAdmin.rojo),
            onPressed: _cerrarSesion,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: TemaAdmin.borde),
        ),
      ),
      body: seccion.construir(),
    );
  }

  Widget _logo(double lado) => Container(
        width: lado,
        height: lado,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [TemaAdmin.naranja, Color(0xFFFFB300)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(lado * 0.28),
        ),
        alignment: Alignment.center,
        child: Text(
          'Ica',
          style: TextStyle(
            color: Colors.white,
            fontSize: lado * 0.42,
            fontWeight: FontWeight.w800,
          ),
        ),
      );

  Widget _cajon() {
    final usuario = AuthService().usuarioActual;
    return Drawer(
      backgroundColor: TemaAdmin.fondoMenu,
      width: 272,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Row(
                children: [
                  _logo(34),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ika Travel',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: TemaAdmin.texto,
                          ),
                        ),
                        Text(
                          'Fiscalización DIRCETUR',
                          style: TextStyle(
                            fontSize: 11,
                            color: TemaAdmin.textoSuave,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: _secciones.length,
                itemBuilder: (context, i) => _itemMenu(i),
              ),
            ),
            _tarjetaMadurez(),
            const Divider(height: 1, color: TemaAdmin.borde),
            ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              leading: CircleAvatar(
                radius: 17,
                backgroundColor: TemaAdmin.textoSuave,
                child: Text(
                  _iniciales(usuario?.fullName ?? 'Admin'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              title: Text(
                usuario?.fullName ?? 'Representante',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: TemaAdmin.texto,
                ),
              ),
              subtitle: const Text(
                'Administrador',
                style: TextStyle(fontSize: 11, color: TemaAdmin.textoSuave),
              ),
              trailing: IconButton(
                tooltip: 'Cerrar sesión',
                icon: const Icon(Icons.logout_rounded,
                    size: 19, color: TemaAdmin.rojo),
                onPressed: _cerrarSesion,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// El panel es la pantalla raíz de este rol: no hay nada detrás a lo que
  /// volver, así que salir significa cerrar la sesión. El gate de arranque
  /// devuelve entonces a la pantalla de bienvenida.
  Future<void> _cerrarSesion() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('Saldrás del panel de fiscalización DIRCETUR.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: TemaAdmin.rojo),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    await AuthService().cerrarSesion();
    if (!mounted) return;

    // Hay que navegar a mano. Al iniciar sesión se limpia toda la pila para
    // que este rol no tenga debajo pantallas de turista, y eso se lleva por
    // delante el gate de arranque, que es quien normalmente reaccionaría a
    // quedarse sin sesión. Sin esto, cerrar sesión no hacía nada visible y
    // no había forma de salir del panel.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const PantallaBienvenida()),
      (_) => false,
    );
  }

  String _iniciales(String nombre) {
    final partes =
        nombre.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return 'AD';
    if (partes.length == 1) return partes.first.substring(0, 1).toUpperCase();
    return (partes[0][0] + partes[1][0]).toUpperCase();
  }

  Widget _itemMenu(int i) {
    final s = _secciones[i];
    final activo = i == _indice;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: activo ? TemaAdmin.naranjaSuave : Colors.transparent,
        borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
          onTap: () => _ir(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(
                  s.icono,
                  size: 18,
                  color: activo ? TemaAdmin.naranja : TemaAdmin.textoSuave,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    s.nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: activo ? FontWeight.w700 : FontWeight.w500,
                      color: activo ? TemaAdmin.naranja : TemaAdmin.texto,
                    ),
                  ),
                ),
                if (s.insignia != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: TemaAdmin.separador,
                      borderRadius: BorderRadius.circular(TemaAdmin.radioChip),
                    ),
                    child: Text(
                      '${s.insignia}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: TemaAdmin.textoSuave,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tarjeta de madurez digital del pie del menú (indicador K-16).
  Widget _tarjetaMadurez() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF14B8A6), Color(0xFF34D399)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(TemaAdmin.radio),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_graph_rounded, size: 15, color: Colors.white),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Madurez digital (K-16)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '1,1 → 1,6 de 5 · meta 2,0',
            style: TextStyle(fontSize: 10.5, color: Colors.white),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: 1.6 / 5,
              minHeight: 5,
              backgroundColor: Colors.white.withValues(alpha: 0.35),
              valueColor: const AlwaysStoppedAnimation(Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
