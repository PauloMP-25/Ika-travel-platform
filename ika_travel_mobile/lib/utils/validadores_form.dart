/// Validaciones de los formularios del panel DIRCETUR.
///
/// Están aquí y no repartidas por las pantallas porque las mismas reglas las
/// aplica el backend: si cada formulario improvisa la suya, acaban
/// discrepando y el servidor rechaza datos que la app dio por buenos.
class ValidadoresForm {
  const ValidadoresForm._();

  /// RUC peruano: exactamente 11 dígitos. Es lo que exige el esquema del
  /// servidor (`^\d{11}$`), así que validarlo distinto aquí solo serviría
  /// para que la persona rellene el formulario y lo pierda al guardar.
  static String? ruc(String? valor) {
    final v = (valor ?? '').trim();
    if (v.isEmpty) return 'El RUC es obligatorio.';
    if (!RegExp(r'^\d{11}$').hasMatch(v)) {
      return 'El RUC debe tener exactamente 11 dígitos.';
    }
    return null;
  }

  static String? nombreComercial(String? valor) {
    final v = (valor ?? '').trim();
    if (v.length < 2) return 'El nombre comercial es obligatorio.';
    if (v.length > 200) return 'Máximo 200 caracteres.';
    return null;
  }

  /// Opcional: vacío es válido. Solo se comprueba si hay algo escrito.
  static String? correo(String? valor) {
    final v = (valor ?? '').trim();
    if (v.isEmpty) return null;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[A-Za-z]{2,}$').hasMatch(v)) {
      return 'Ese correo no parece válido.';
    }
    return null;
  }

  static String? telefono(String? valor) {
    final v = (valor ?? '').trim();
    if (v.isEmpty) return null;
    if (v.length > 30) return 'Máximo 30 caracteres.';
    if (!RegExp(r'^[\d\s()+-]{6,}$').hasMatch(v)) {
      return 'Solo dígitos, espacios y los signos + - ( ).';
    }
    return null;
  }

  /// Coordenada escrita a mano. Vacía significa "no la cambies", nunca cero:
  /// un cero mandaría el lugar al golfo de Guinea.
  static String? coordenada(String? valor, {required double maximo, required String nombre}) {
    final v = (valor ?? '').trim().replaceAll(',', '.');
    if (v.isEmpty) return null;
    final n = double.tryParse(v);
    if (n == null) return 'La $nombre debe ser un número.';
    if (n < -maximo || n > maximo) {
      return 'La $nombre va de -$maximo a $maximo.';
    }
    return null;
  }

  static String? latitud(String? valor) =>
      coordenada(valor, maximo: 90, nombre: 'latitud');

  static String? longitud(String? valor) =>
      coordenada(valor, maximo: 180, nombre: 'longitud');
}
