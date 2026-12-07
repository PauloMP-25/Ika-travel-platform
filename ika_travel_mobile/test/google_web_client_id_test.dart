// El login con Google en la web se quedó roto en producción por un detalle de
// Dart: pasar `--dart-define=GOOGLE_WEB_CLIENT_ID=` (vacío) NO se ignora, pisa
// el `defaultValue` con una cadena vacía. El Dockerfile de la web lo hacía
// siempre, aunque la variable no estuviera puesta en Dokploy, así que la app
// compilada se quedaba sin identificador y rechazaba el login antes de abrir
// la ventana de Google.
//
// Este test no puede reproducir el `--dart-define` (es de compilación), pero sí
// vigila lo que de verdad importa: que el identificador nunca quede vacío.
import 'package:flutter_test/flutter_test.dart';

import 'package:ika_travel_mobile/config/api_config.dart';

void main() {
  test('el identificador de Google para la web nunca queda vacío', () {
    expect(
      ApiConfig.googleWebClientId.trim(),
      isNotEmpty,
      reason: 'Sin él, "Iniciar sesión con Google" falla antes de abrir la '
          'ventana de Google. Si esto se rompe, mira el --dart-define del '
          'Dockerfile.web: no debe pasarse cuando la variable está vacía.',
    );
  });

  test('tiene la forma de un client id de Google', () {
    expect(
      ApiConfig.googleWebClientId,
      endsWith('.apps.googleusercontent.com'),
      reason: 'Un valor que no sea un client id haría que Google rechace la '
          'petición con origin_mismatch o invalid_client.',
    );
  });
}
