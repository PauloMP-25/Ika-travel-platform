import 'package:flutter/material.dart';

import '../../config/api_config.dart';
import '../../services/auth_service.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A7 · Configuración del panel.
///
/// Muestra con qué cuenta y contra qué servidor se está trabajando. Es la
/// pantalla que primero se mira cuando algo "no guarda": casi siempre es que
/// la sesión no tiene rol de administrador, o que la app apunta a otro
/// backend del que se cree.
class AdminConfiguracion extends StatelessWidget {
  const AdminConfiguracion({super.key});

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
              TarjetaAdmin(
                titulo: 'Servidor',
                hijo: Column(
                  children: [
                    FilaDato(
                      etiqueta: 'URL del backend',
                      valor: ApiConfig.baseUrl.replaceFirst('https://', ''),
                    ),
                    const FilaDato(
                      etiqueta: 'Prefijo de la API',
                      valor: '/api/v1',
                    ),
                  ],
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
              else
                const AvisoAdmin(
                  icono: Icons.verified_user_outlined,
                  color: TemaAdmin.verde,
                  fondo: TemaAdmin.verdeSuave,
                  titulo: 'Sesión activa',
                  detalle: 'Si una acción devuelve error de permisos, es que '
                      'la cuenta no tiene el rol de administrador DIRCETUR '
                      'en la base de datos.',
                ),
            ],
          ),
        ),
      ],
    );
  }
}
