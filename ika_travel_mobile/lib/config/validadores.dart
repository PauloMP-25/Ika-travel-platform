/// Validadores centralizados de formularios.
///
/// Replican las reglas del backend (`ika-backend/src/modules/users/validacion.py`)
/// para que todos los formularios usen exactamente la misma regla. Cada método
/// devuelve `null` si el valor es válido o la **clave de traducción** del
/// error (se muestra con `context.tr(clave)`).
library;

class ValidadorCorreo {
  ValidadorCorreo._();

  /// Dominios autorizados para crear cuentas nuevas, separados por comas.
  ///
  /// PENDIENTE DE DEFINIR: el proyecto aún no tiene una política aprobada.
  /// Vacío significa "sin restricción de dominio" (solo se valida el formato).
  /// Se inyecta al compilar y debe coincidir con `CORREO_DOMINIOS_PERMITIDOS`
  /// del backend:
  ///   flutter build apk --dart-define=CORREO_DOMINIOS_PERMITIDOS=gmail.com,outlook.com
  static const String _dominiosConfigurados = String.fromEnvironment(
    'CORREO_DOMINIOS_PERMITIDOS',
  );

  static List<String> get dominiosPermitidos => parsearDominios(_dominiosConfigurados);

  static List<String> parsearDominios(String valor) => valor
      .split(',')
      .map((d) => d.trim().toLowerCase().replaceFirst(RegExp(r'^@'), ''))
      .where((d) => d.isNotEmpty)
      .toList();

  // usuario@dominio.tld: sin espacios, un solo @, dominio con al menos un punto
  // y etiquetas que no empiezan ni terminan en guion.
  static final RegExp _formato = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@"
    r'(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z]{2,}$',
  );

  static bool formatoValido(String correo) {
    final c = correo.trim();
    return _formato.hasMatch(c) && !c.contains('..');
  }

  static bool dominioPermitido(String correo, {List<String>? dominios}) {
    final lista = dominios ?? dominiosPermitidos;
    if (lista.isEmpty) return true;
    final dominio = correo.trim().split('@').last.toLowerCase();
    return lista.contains(dominio);
  }

  /// Para formularios que **crean** una cuenta: formato + dominio permitido.
  static String? validarParaRegistro(String? valor, {List<String>? dominios}) {
    final base = validarFormato(valor);
    if (base != null) return base;
    if (!dominioPermitido(valor!, dominios: dominios)) {
      return 'correo_dominio_no_permitido';
    }
    return null;
  }

  /// Para formularios de cuentas que **ya existen** (login, recuperación):
  /// solo formato, para no bloquear a nadie por la política de dominios.
  static String? validarFormato(String? valor) {
    if (valor == null || valor.trim().isEmpty) return 'ingresa_correo';
    if (!formatoValido(valor)) return 'correo_invalido';
    return null;
  }
}

class ValidadorPerfil {
  ValidadorPerfil._();

  static const int nombreMax = 50;
  static const int usernameMin = 3;
  static const int usernameMax = 30;

  static final RegExp _nombre = RegExp(r"^\p{L}+(?:[ '\-]\p{L}+)*$", unicode: true);
  static final RegExp _username = RegExp(r'^[a-z0-9](?:[a-z0-9._]*[a-z0-9])?$');

  /// Recorta y colapsa espacios internos (igual que el backend).
  static String normalizarNombre(String valor) =>
      valor.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');

  static String normalizarUsername(String valor) => valor.trim().toLowerCase();

  static String? validarNombres(String? valor) =>
      _validarNombre(valor, vacio: 'error_nombres_vacio');

  static String? validarApellidos(String? valor) =>
      _validarNombre(valor, vacio: 'error_apellidos_vacio');

  static String? _validarNombre(String? valor, {required String vacio}) {
    final limpio = normalizarNombre(valor ?? '');
    if (limpio.isEmpty) return vacio;
    if (limpio.length > nombreMax) return 'error_nombre_largo';
    if (!_nombre.hasMatch(limpio)) return 'error_nombre_formato';
    return null;
  }

  static String? validarUsername(String? valor) {
    final limpio = normalizarUsername(valor ?? '');
    if (limpio.isEmpty) return 'error_username_vacio';
    if (limpio.length < usernameMin || limpio.length > usernameMax) {
      return 'error_username_longitud';
    }
    if (!_username.hasMatch(limpio)) return 'error_username_formato';
    return null;
  }
}
