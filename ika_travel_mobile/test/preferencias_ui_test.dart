import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ika_travel_mobile/config/idioma_manager.dart';
import 'package:ika_travel_mobile/config/tema_manager.dart';
import 'package:ika_travel_mobile/config/traducciones.dart';
import 'package:ika_travel_mobile/config/traducciones_scope.dart';
import 'package:ika_travel_mobile/screens/pantalla_inicio.dart';
import 'package:ika_travel_mobile/services/alertas_service.dart';
import 'package:ika_travel_mobile/widgets/modal_idioma_google.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Persistencia de Tema Oscuro e Idioma', () {
    test('toggleModoOscuro persiste y cargarTemaGuardado lo restaura', () async {
      await toggleModoOscuro(true);
      expect(modoOscuroActivo.value, isTrue);

      // Simular reinicio en memoria
      modoOscuroActivo.value = false;
      expect(modoOscuroActivo.value, isFalse);

      await cargarTemaGuardado();
      expect(modoOscuroActivo.value, isTrue);

      // Limpiar estado para siguientes pruebas
      await toggleModoOscuro(false);
    });

    test('cambiarIdioma persiste y cargarIdiomaGuardado lo restaura', () async {
      await cambiarIdioma('en');
      expect(idiomaActivo.value.languageCode, 'en');

      idiomaActivo.value = const Locale('es');
      await cargarIdiomaGuardado();
      expect(idiomaActivo.value.languageCode, 'en');

      await cambiarIdioma('es');
    });
  });

  group('Etiquetas UI y Limpieza de Códigos Internos', () {
    test('acc_servicios se muestra como Agencia en español', () {
      expect(Traducciones.get('acc_servicios', const Locale('es')), 'Agencia');
      expect(Traducciones.get('acc_servicios', const Locale('en')), 'Agency');
      expect(Traducciones.get('acc_servicios', const Locale('ja')), '代理店');
    });

    test('Traducciones no contiene códigos RN- o RF- visibles al usuario', () {
      final regex = RegExp(r'\b(RN|RF|RNF)-\d+\b');
      const clavesRevisadas = [
        'datos_vigentes',
        'datos_no_confirmados',
        'servicios_formalizados_sub',
        'reporte_incidencias_sub',
        'sos_reportar_incidencia_sub',
      ];

      for (final loc in Traducciones.supportedLocales) {
        for (final key in clavesRevisadas) {
          final txt = Traducciones.get(key, loc);
          expect(
            regex.hasMatch(txt),
            isFalse,
            reason: '$key (${loc.languageCode}): $txt',
          );
        }
      }
    });

    testWidgets('PantallaInicio muestra Agencia y Traducir en Accesos rápidos', (
      tester,
    ) async {
      await tester.runAsync(() => cambiarIdioma('es'));
      try {
        await tester.pumpWidget(
          TraduccionesScope(
            notifier: idiomaActivo,
            child: const MaterialApp(home: PantallaInicio()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Agencia'), findsOneWidget);
        expect(find.text('Traducir'), findsOneWidget);
        expect(find.text('Servicios'), findsNothing);
        expect(find.text('Alertas'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        AlertasService().dispose();
      }
    });
  });

  group('Modal de Selección de Idioma en Google Login', () {
    testWidgets('muestra idiomas disponibles y actualiza la app al elegir', (
      tester,
    ) async {
      await tester.runAsync(() => cambiarIdioma('es'));
      String? elegido;

      await tester.pumpWidget(
        ValueListenableBuilder<Locale>(
          valueListenable: idiomaActivo,
          builder: (context, locale, _) {
            return TraduccionesScope(
              notifier: idiomaActivo,
              child: MaterialApp(
                locale: locale,
                home: Builder(
                  builder: (ctx) => Scaffold(
                    body: ElevatedButton(
                      onPressed: () async {
                        elegido = await ModalIdiomaGoogle.mostrar(ctx);
                      },
                      child: Text(ctx.tr('inicio')),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );

      expect(find.text('Inicio'), findsOneWidget);

      await tester.tap(find.text('Inicio'));
      await tester.pumpAndSettle();

      expect(find.text('Español'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('日本語'), findsOneWidget);

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      expect(elegido, 'en');
      expect(idiomaActivo.value.languageCode, 'en');
      expect(find.text('Home'), findsOneWidget);

      await tester.runAsync(() => cambiarIdioma('es'));
    });
  });
}
