import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../utils/validadores_form.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A7 · Configuración del panel.
///
/// La cuenta con la que se trabaja, y sus datos de contacto. Ya no se enseña
/// la URL del backend ni la etiqueta de "sesión activa": a quien fiscaliza no
/// le dicen nada, y si algo no guarda el propio aviso lo explica.
class AdminConfiguracion extends StatefulWidget {
  const AdminConfiguracion({super.key});

  @override
  State<AdminConfiguracion> createState() => _AdminConfiguracionState();
}

class _AdminConfiguracionState extends State<AdminConfiguracion> {
  bool _guardando = false;

  @override
  Widget build(BuildContext context) {
    final usuario = AuthService().usuarioActual;
    final token = usuario?.token ?? '';
    final sesionReal = token.isNotEmpty && !token.startsWith('jwt_offline');

    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: [
        const Padding(
          padding: TemaAdmin.margenPantalla,
          child: CabeceraAdmin(
            titulo: 'Configuración',
            bajada: 'Cuenta con la que trabajas y servidor al que se conecta '
                'el panel.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              TarjetaAdmin(
                titulo: 'Sesión',
                hijo: Column(
                  children: [
                    FilaDato(
                      etiqueta: 'Nombre',
                      valor: usuario?.fullName ?? 'Sin sesión',
                    ),
                    FilaDato(
                      etiqueta: 'Correo',
                      valor: usuario?.email ?? '—',
                    ),
                    FilaDato(
                      etiqueta: 'Rol declarado',
                      valor: usuario?.role ?? '—',
                    ),
                    FilaDato(
                      etiqueta: 'Sesión válida en el servidor',
                      valor: sesionReal ? 'Sí' : 'No',
                      colorValor:
                          sesionReal ? TemaAdmin.verde : TemaAdmin.rojo,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: TemaAdmin.espacioSeccion),
              SizedBox(
                width: double.infinity,
                child: _guardando
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.4, color: TemaAdmin.naranja),
                          ),
                        ),
                      )
                    : BotonAdminSecundario(
                        texto: 'Editar mis datos',
                        icono: Icons.edit_outlined,
                        onTap: _editarDatos,
                      ),
              ),
              const SizedBox(height: TemaAdmin.espacioSeccion),
              if (!sesionReal)
                const AvisoAdmin(
                  color: TemaAdmin.rojo,
                  fondo: TemaAdmin.rojoSuave,
                  titulo: 'Sin sesión válida',
                  detalle: 'Los cambios que hagas no se guardarán. Vuelve a '
                      'iniciar sesión con una cuenta de administrador '
                      'DIRCETUR.',
                )

            ],
          ),
        ),
      ],
    );
  }
  /// Edita el nombre y el teléfono de la cuenta.
  ///
  /// El correo se queda bloqueado a propósito: es con lo que se inicia
  /// sesión, y cambiarlo desde aquí dejaría a la persona fuera de su cuenta
  /// sin avisar.
  Future<void> _editarDatos() async {
    final usuario = AuthService().usuarioActual;
    if (usuario == null) return;

    final nombre = TextEditingController(text: usuario.fullName);
    final telefono = TextEditingController(text: usuario.phone ?? '');

    final guardar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaAdmin.tarjeta,
        title: const Text('Mis datos',
            style: TextStyle(fontSize: 15, color: TemaAdmin.texto)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Nombre', style: TemaAdmin.etiqueta),
            const SizedBox(height: 4),
            TextField(
              controller: nombre,
              autofocus: true,
              style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
              decoration: const InputDecoration(isDense: true),
            ),
            const SizedBox(height: 12),
            const Text('Teléfono', style: TemaAdmin.etiqueta),
            const SizedBox(height: 4),
            TextField(
              controller: telefono,
              keyboardType: TextInputType.phone,
              style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
              decoration: const InputDecoration(isDense: true),
            ),
            const SizedBox(height: 10),
            Text(
              'El correo (${usuario.email}) no se puede cambiar desde aquí: '
              'es con el que inicias sesión.',
              style: const TextStyle(
                  fontSize: 10.5, color: TemaAdmin.textoTenue),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    final nuevoNombre = nombre.text.trim();
    final nuevoTelefono = telefono.text.trim();
    nombre.dispose();
    telefono.dispose();
    if (guardar != true) return;

    final fallo = ValidadoresForm.nombreComercial(nuevoNombre) ??
        ValidadoresForm.telefono(nuevoTelefono);
    if (fallo != null) {
      _avisar(fallo, error: true);
      return;
    }

    setState(() => _guardando = true);
    final ok = await AuthService().actualizarPerfil(
      fullName: nuevoNombre,
      phone: nuevoTelefono.isEmpty ? null : nuevoTelefono,
    );
    if (!mounted) return;
    setState(() => _guardando = false);
    _avisar(
      ok ? 'Datos actualizados.' : 'El servidor rechazó el cambio.',
      error: !ok,
    );
  }

  void _avisar(String texto, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? TemaAdmin.rojo : TemaAdmin.verde,
        content: Text(texto),
      ),
    );
  }

}
