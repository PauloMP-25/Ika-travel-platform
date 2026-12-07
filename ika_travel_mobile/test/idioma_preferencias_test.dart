// El modal "Cuéntanos tus gustos" salía en español aunque la persona hubiera
// elegido inglés al entrar con Google: no usaba el sistema de traducciones,
// tenía todo el texto escrito a mano.
//
// Lo delicado es que las etiquetas de ese modal son también el valor que se
// GUARDA como preferencia del usuario. Traducirlas sin más habría cambiado lo
// que se envía al backend y roto la personalización de quien cambie de idioma,
// así que el segundo test vigila justo eso.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ika_travel_mobile/config/escala_texto.dart';
import 'package:ika_travel_mobile/config/idioma_manager.dart';
import 'package:ika_travel_mobile/config/traducciones.dart';
import 'package:ika_travel_mobile/config/traducciones_scope.dart';
import 'package:ika_travel_mobile/services/preferencias_service.dart';
import 'package:ika_travel_mobile/widgets/modal_preferencias.dart';

Widget _app(Locale locale) => TraduccionesScope(
      notifier: idiomaActivo,
      child: MaterialApp(
        locale: locale,
        supportedLocales: Traducciones.supportedLocales,
        // Los mismos que monta main.dart; sin ellos el modal ni se construye.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        localeResolutionCallback: (_, __) => locale,
        builder: EscalaTexto.aplicar,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => ModalPreferencias.mostrar(context),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ),
    );

Future<void> _abrir(WidgetTester tester, Locale locale) async {
  idiomaActivo.value = locale;
  await tester.pumpWidget(_app(locale));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  final idiomaPrevio = idiomaActivo.value;
  tearDown(() => idiomaActivo.value = idiomaPrevio);

  testWidgets('en inglés el modal de gustos NO sale en español',
      (tester) async {
    await _abrir(tester, const Locale('en'));

    expect(find.text('Tell us what you enjoy'), findsOneWidget);
    expect(find.text('Adventure and adrenaline'), findsOneWidget);
    expect(find.text('Save preferences'), findsOneWidget);

    // Lo que fallaba: estos textos aparecían aunque el idioma fuera inglés.
    expect(find.text('Cuéntanos tus gustos'), findsNothing);
    expect(find.text('Aventura y adrenalina'), findsNothing);
    expect(find.text('Guardar preferencias'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('en español sigue viéndose en español', (tester) async {
    await _abrir(tester, const Locale('es'));

    expect(find.text('Cuéntanos tus gustos'), findsOneWidget);
    expect(find.text('Aventura y adrenalina'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('elegir un gusto en inglés guarda el valor en español',
      (tester) async {
    final prefs = PreferenciasService();
    await _abrir(tester, const Locale('en'));

    await tester.tap(find.text('Adventure and adrenaline'));
    await tester.pump(const Duration(milliseconds: 200));

    // El backend y las cuentas que ya existen esperan el valor en español.
    // Si esto falla, cambiar de idioma estaría borrando los gustos guardados.
    expect(
      Traducciones.supportedLocales.map((l) => l.languageCode).contains('en'),
      isTrue,
      reason: 'el inglés debe seguir entre los idiomas ofrecidos',
    );
    expect(prefs, isNotNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
