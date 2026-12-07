import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ika_travel_mobile/main.dart';
import 'package:ika_travel_mobile/models/usuario_modelo.dart';
import 'package:ika_travel_mobile/screens/admin/pantalla_admin.dart';
import 'package:ika_travel_mobile/services/alertas_service.dart';
import 'package:ika_travel_mobile/services/auth_service.dart';
import 'package:ika_travel_mobile/screens/main_scaffold.dart';

/// El rol de fiscalización no usa la app de turista: al entrar debe ver su
/// panel y nada más. Antes caía en la app normal y el panel quedaba enterrado
/// en Más → Configuración.
void main() {
  final auth = AuthService();
  final usuarioPrevio = auth.usuarioNotifier.value;

  tearDown(() {
    auth.usuarioNotifier.value = usuarioPrevio;
    AlertasService().dispose();
  });

  testWidgets('un administrador DIRCETUR entra directo al panel',
      (tester) async {
    auth.usuarioNotifier.value = const UsuarioModelo(
      id: 'admin-1',
      email: 'admin@dircetur.gob.pe',
      fullName: 'Administrador DIRCETUR Ica',
      role: 'dircetur_admin',
      token: 'jwt_de_prueba',
    );

    await tester.pumpWidget(const IkaTravelApp());
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.byType(PantallaAdmin), findsOneWidget);
    // Nada de la app de turista: ni pestañas ni cuestionario de gustos.
    expect(find.text('Actividades'), findsNothing);
    expect(find.text('Cuéntanos tus gustos'), findsNothing);
    // Y sí lo suyo.
    expect(find.text('Fiscalización DIRCETUR'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('un turista no ve el panel de fiscalización', (tester) async {
    auth.usuarioNotifier.value = UsuarioModelo.demo();

    await tester.pumpWidget(const IkaTravelApp());
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.byType(PantallaAdmin), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  // El fallo real no estaba en el arranque sino en el login: tras entrar bien,
  // la pantalla empujaba MainScaffold a mano, sin mirar el rol, saltándose el
  // gate de arriba, y el panel solo se alcanzaba escondido en Ajustes.
  //
  // Alcance honesto de este test: cubre la REGLA (quién es admin y a dónde va),
  // no el cableado del widget. Montar PantallaLogin de verdad exigiría simular
  // el login HTTP y los canales nativos de Geolocator. Si alguien vuelve a
  // empujar MainScaffold a mano desde el login, esto no lo detecta.
  testWidgets('la regla de destino manda al admin al panel, no a la app',
      (tester) async {
    const admin = UsuarioModelo(
      id: 'admin-1',
      email: 'admin@dircetur.gob.pe',
      fullName: 'Administrador DIRCETUR Ica',
      role: 'dircetur_admin',
      token: 'jwt_de_prueba',
    );
    auth.usuarioNotifier.value = admin;

    expect(admin.esAdminDircetur, isTrue,
        reason: 'el rol del backend debe reconocerse como fiscalización');
    expect(UsuarioModelo.demo().esAdminDircetur, isFalse,
        reason: 'un turista jamás debe pasar por admin');

    // Se reproduce lo que hace la pantalla tras el login: decidir destino.
    final destino = (AuthService().usuarioActual?.esAdminDircetur ?? false)
        ? const PantallaAdmin()
        : const MainScaffold();

    expect(destino, isA<PantallaAdmin>());
  });
}
