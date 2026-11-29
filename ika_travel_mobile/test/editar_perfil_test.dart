// Edición de perfil: validadores centralizados, modelo, servicio y pantalla.
//
// Las llamadas HTTP se interceptan con `http.runWithClient` + `MockClient`,
// así que no dependen del backend ni de internet.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ika_travel_mobile/config/validadores.dart';
import 'package:ika_travel_mobile/models/usuario_modelo.dart';
import 'package:ika_travel_mobile/screens/pantalla_editar_perfil.dart';
import 'package:ika_travel_mobile/services/auth_service.dart';

const _tokenReal = 'eyJhbGciOiJIUzI1NiJ9.real.firma';

UsuarioModelo _usuarioConectado({
  String? firstName = 'Ana',
  String? lastName = 'Pérez',
  String? username = 'ana.perez',
}) =>
    UsuarioModelo(
      id: '7f1c0000-0000-4000-8000-000000000001',
      email: 'ana@ika.pe',
      fullName: 'Ana Pérez',
      firstName: firstName,
      lastName: lastName,
      username: username,
      phone: '+51 999 888 777',
      token: _tokenReal,
    );

Map<String, dynamic> _respuestaPerfil(Map<String, dynamic> cuerpo) => {
      'id': '7f1c0000-0000-4000-8000-000000000001',
      'email': 'ana@ika.pe',
      'full_name': '${cuerpo['first_name']} ${cuerpo['last_name']}',
      'first_name': cuerpo['first_name'],
      'last_name': cuerpo['last_name'],
      'username': cuerpo['username'],
      'phone': '+51 999 888 777',
      'role': 'tourist',
      'preferred_language': 'es',
      'preferences': <String>[],
      'created_at': '2026-11-01T00:00:00Z',
    };

void main() {
  final auth = AuthService();

  tearDown(() => auth.usuarioNotifier.value = null);

  group('ValidadorCorreo (regla centralizada)', () {
    test('valida el formato', () {
      expect(ValidadorCorreo.validarFormato('ana@ika.pe'), isNull);
      expect(ValidadorCorreo.validarFormato(''), 'ingresa_correo');
      expect(ValidadorCorreo.validarFormato('   '), 'ingresa_correo');
      for (final malo in ['ana', 'ana@', '@ika.pe', 'ana@ika', 'a b@ika.pe', 'ana@@ika.pe', 'ana..x@ika.pe', 'ana@-ika.pe']) {
        expect(ValidadorCorreo.validarFormato(malo), 'correo_invalido', reason: malo);
      }
    });

    test('sin lista configurada no restringe dominios (política pendiente)', () {
      expect(ValidadorCorreo.dominiosPermitidos, isEmpty);
      expect(ValidadorCorreo.validarParaRegistro('x@cualquiera.com'), isNull);
    });

    test('con lista aplica el dominio, sin distinguir mayúsculas', () {
      final dominios = ValidadorCorreo.parsearDominios(' gmail.com , @Outlook.com,');
      expect(dominios, ['gmail.com', 'outlook.com']);
      expect(ValidadorCorreo.validarParaRegistro('a@GMAIL.com', dominios: dominios), isNull);
      expect(ValidadorCorreo.validarParaRegistro('a@outlook.com', dominios: dominios), isNull);
      expect(
        ValidadorCorreo.validarParaRegistro('a@yahoo.com', dominios: dominios),
        'correo_dominio_no_permitido',
      );
      // El formato se valida antes que el dominio.
      expect(ValidadorCorreo.validarParaRegistro('a@', dominios: dominios), 'correo_invalido');
    });
  });

  group('ValidadorPerfil', () {
    test('nombres y apellidos', () {
      expect(ValidadorPerfil.validarNombres('María José'), isNull);
      expect(ValidadorPerfil.validarApellidos("O'Higgins-Ñañez"), isNull);
      expect(ValidadorPerfil.validarNombres(''), 'error_nombres_vacio');
      expect(ValidadorPerfil.validarApellidos('   '), 'error_apellidos_vacio');
      expect(ValidadorPerfil.validarNombres('Ana3'), 'error_nombre_formato');
      expect(ValidadorPerfil.validarNombres('Ana_M'), 'error_nombre_formato');
      expect(ValidadorPerfil.validarNombres('a' * 51), 'error_nombre_largo');
      expect(ValidadorPerfil.normalizarNombre('  Ana   María '), 'Ana María');
    });

    test('nombre de usuario', () {
      expect(ValidadorPerfil.validarUsername('ana.perez_1'), isNull);
      expect(ValidadorPerfil.validarUsername('Ana.Perez'), isNull); // se normaliza
      expect(ValidadorPerfil.validarUsername(''), 'error_username_vacio');
      expect(ValidadorPerfil.validarUsername('ab'), 'error_username_longitud');
      expect(ValidadorPerfil.validarUsername('a' * 31), 'error_username_longitud');
      for (final malo in ['.ana', 'ana.', 'ana perez', 'ana@ika', 'añá']) {
        expect(ValidadorPerfil.validarUsername(malo), 'error_username_formato', reason: malo);
      }
    });
  });

  test('UsuarioModelo serializa nombres, apellidos y username', () {
    final original = _usuarioConectado();
    final copia = UsuarioModelo.fromJson(original.toJson());

    expect(copia.firstName, 'Ana');
    expect(copia.lastName, 'Pérez');
    expect(copia.username, 'ana.perez');
    // Sesiones guardadas antes del cambio siguen cargando.
    final antigua = UsuarioModelo.fromJson({'id': '1', 'email': 'a@ika.pe', 'full_name': 'Ana'});
    expect(antigua.firstName, isNull);
    expect(antigua.username, isNull);
  });

  group('AuthService.actualizarDatosCuenta', () {
    test('envía SOLO los campos autorizados y conserva la sesión', () async {
      auth.usuarioNotifier.value = _usuarioConectado();
      late http.Request enviada;

      final resultado = await http.runWithClient(
        () => auth.actualizarDatosCuenta(
          nombres: 'Ana María',
          apellidos: 'Pérez Soto',
          username: 'Ana.Soto',
        ),
        () => MockClient((req) async {
          enviada = req;
          final cuerpo = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(_respuestaPerfil(cuerpo)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );

      expect(resultado.exitoso, isTrue);
      expect(enviada.method, 'PUT');
      expect(enviada.url.path, '/api/v1/users/me');
      expect(enviada.headers['Authorization'], 'Bearer $_tokenReal');
      final cuerpo = jsonDecode(enviada.body) as Map<String, dynamic>;
      expect(cuerpo.keys.toSet(), {'first_name', 'last_name', 'username'});
      expect(cuerpo.containsKey('email'), isFalse);
      expect(cuerpo['username'], 'ana.soto');

      final sesion = auth.usuarioActual!;
      expect(sesion.fullName, 'Ana María Pérez Soto');
      expect(sesion.username, 'ana.soto');
      expect(sesion.email, 'ana@ika.pe');
      expect(sesion.token, _tokenReal); // la sesión sigue activa
      expect(auth.estaAutenticado, isTrue);
    });

    test('username de otra cuenta (409) devuelve un mensaje claro', () async {
      auth.usuarioNotifier.value = _usuarioConectado();

      final resultado = await http.runWithClient(
        () => auth.actualizarDatosCuenta(nombres: 'Ana', apellidos: 'Pérez', username: 'ocupado'),
        () => MockClient((_) async => http.Response(
              jsonEncode({'detail': 'Ese nombre de usuario ya está en uso.', 'codigo': 'USERNAME_NO_DISPONIBLE'}),
              409,
            )),
      );

      expect(resultado.exitoso, isFalse);
      expect(resultado.claveMensaje, 'error_username_en_uso');
      expect(auth.usuarioActual!.username, 'ana.perez'); // sin cambios locales
    });

    test('401, 422 y fallo de red no cierran la sesión', () async {
      for (final caso in <(int?, String)>[
        (401, 'perfil_sesion_expirada'),
        (422, 'perfil_datos_invalidos'),
        (500, 'perfil_error_guardar'),
        (null, 'perfil_error_conexion'),
      ]) {
        auth.usuarioNotifier.value = _usuarioConectado();
        final resultado = await http.runWithClient(
          () => auth.actualizarDatosCuenta(nombres: 'Ana', apellidos: 'Pérez', username: 'ana'),
          () => MockClient((_) async {
            if (caso.$1 == null) throw http.ClientException('sin red');
            return http.Response('{}', caso.$1!);
          }),
        );
        expect(resultado.claveMensaje, caso.$2);
        expect(auth.usuarioActual?.token, _tokenReal);
      }
    });

    test('sesiones locales o demo no llaman al servidor ni simulan éxito', () async {
      for (final usuario in [
        UsuarioModelo.demo(),
        _usuarioConectado().copyWith(token: 'jwt_offline_token'),
        UsuarioModelo.invitado(),
      ]) {
        auth.usuarioNotifier.value = usuario;
        var llamadas = 0;
        final resultado = await http.runWithClient(
          () => auth.actualizarDatosCuenta(nombres: 'Ana', apellidos: 'Pérez', username: 'ana'),
          () => MockClient((_) async {
            llamadas++;
            return http.Response('{}', 200);
          }),
        );
        expect(resultado.exitoso, isFalse);
        expect(resultado.claveMensaje, 'perfil_sesion_sin_servidor');
        expect(llamadas, 0);
      }
    });
  });

  group('PantallaEditarPerfil', () {
    Future<void> abrir(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PantallaEditarPerfil()),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
    }

    EditableText editable(WidgetTester tester, String clave) => tester.widget<EditableText>(
          find.descendant(of: find.byKey(Key(clave)), matching: find.byType(EditableText)),
        );

    testWidgets('muestra los datos actuales y el correo bloqueado', (tester) async {
      auth.usuarioNotifier.value = _usuarioConectado();
      await abrir(tester);

      expect(editable(tester, 'campo_nombres').controller.text, 'Ana');
      expect(editable(tester, 'campo_apellidos').controller.text, 'Pérez');
      expect(editable(tester, 'campo_username').controller.text, 'ana.perez');
      expect(editable(tester, 'campo_correo').controller.text, 'ana@ika.pe');
      expect(editable(tester, 'campo_correo').readOnly, isTrue);
      expect(find.text('El correo electrónico no se puede modificar.'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsWidgets);

      // Escribir sobre el correo no lo cambia.
      await tester.enterText(find.byKey(const Key('campo_correo')), 'otro@ika.pe');
      await tester.pump();
      expect(editable(tester, 'campo_correo').controller.text, 'ana@ika.pe');

      // Sin cambios, "Guardar" está deshabilitado.
      final boton = tester.widget<ElevatedButton>(find.byKey(const Key('boton_guardar_perfil')));
      expect(boton.onPressed, isNull);
    });

    testWidgets('valida campos vacíos y formato antes de enviar', (tester) async {
      auth.usuarioNotifier.value = _usuarioConectado();
      var llamadas = 0;
      await http.runWithClient(() async {
        await abrir(tester);
        await tester.enterText(find.byKey(const Key('campo_nombres')), '');
        await tester.enterText(find.byKey(const Key('campo_username')), 'a b');
        await tester.pump();
        await tester.ensureVisible(find.byKey(const Key('boton_guardar_perfil')));
        await tester.tap(find.byKey(const Key('boton_guardar_perfil')));
        await tester.pump();
      }, () => MockClient((_) async {
        llamadas++;
        return http.Response('{}', 200);
      }));

      expect(find.text('Ingresa tus nombres'), findsOneWidget);
      expect(find.textContaining('Solo minúsculas'), findsOneWidget);
      expect(llamadas, 0);
    });

    testWidgets('guarda, refleja el cambio en la sesión y regresa', (tester) async {
      auth.usuarioNotifier.value = _usuarioConectado();
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await abrir(tester);
          await tester.enterText(find.byKey(const Key('campo_nombres')), 'Lucía');
          await tester.pump();
          await tester.ensureVisible(find.byKey(const Key('boton_guardar_perfil')));
          await tester.tap(find.byKey(const Key('boton_guardar_perfil')));
          await tester.pump();
          // Indicador de carga mientras se guarda.
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          for (var i = 0; i < 100 && auth.usuarioActual!.fullName != 'Lucía Pérez'; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }, () => MockClient((req) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          final cuerpo = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(_respuestaPerfil(cuerpo)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }));
      });
      await tester.pumpAndSettle();

      expect(auth.usuarioActual!.fullName, 'Lucía Pérez');
      expect(auth.usuarioActual!.token, _tokenReal);
      expect(find.byType(PantallaEditarPerfil), findsNothing);
      expect(find.text('Perfil actualizado correctamente.'), findsOneWidget);
    });

    testWidgets('muestra el error de username en uso y no sale', (tester) async {
      auth.usuarioNotifier.value = _usuarioConectado();
      await tester.runAsync(() async {
        await http.runWithClient(() async {
          await abrir(tester);
          await tester.enterText(find.byKey(const Key('campo_username')), 'ocupado');
          await tester.pump();
          await tester.ensureVisible(find.byKey(const Key('boton_guardar_perfil')));
          await tester.tap(find.byKey(const Key('boton_guardar_perfil')));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }, () => MockClient((_) async => http.Response(
              jsonEncode({'codigo': 'USERNAME_NO_DISPONIBLE'}),
              409,
            )));
      });
      await tester.pumpAndSettle();

      expect(find.byType(PantallaEditarPerfil), findsOneWidget);
      expect(find.text('Ese nombre de usuario ya está en uso. Elige otro.'), findsOneWidget);
      expect(auth.usuarioActual!.username, 'ana.perez');
    });

    testWidgets('cancelar con cambios pide confirmación y no guarda', (tester) async {
      auth.usuarioNotifier.value = _usuarioConectado();
      await abrir(tester);
      await tester.enterText(find.byKey(const Key('campo_nombres')), 'Otra');
      await tester.pump();

      await tester.ensureVisible(find.byKey(const Key('boton_cancelar_perfil')));
      await tester.tap(find.byKey(const Key('boton_cancelar_perfil')));
      await tester.pumpAndSettle();
      expect(find.text('¿Descartar cambios?'), findsOneWidget);

      await tester.tap(find.text('Descartar'));
      await tester.pumpAndSettle();
      expect(find.byType(PantallaEditarPerfil), findsNothing);
      expect(auth.usuarioActual!.firstName, 'Ana');
    });

    testWidgets('cuenta antigua sin nombres separados propone el nombre completo', (tester) async {
      auth.usuarioNotifier.value = _usuarioConectado(firstName: null, lastName: null, username: null);
      await abrir(tester);

      expect(editable(tester, 'campo_nombres').controller.text, 'Ana Pérez');
      expect(editable(tester, 'campo_apellidos').controller.text, '');
      expect(editable(tester, 'campo_username').controller.text, '');
    });
  });
}
