import 'lugar_modelo.dart';

/// Estado reutilizable de los filtros de la vista de Actividades.
///
/// Cada grupo de filtros (categoría, zona, tipo, ...) almacena un conjunto de
/// valores seleccionados:
///
/// * dentro de un grupo se aplica lógica **OR** (Aventura O Cultural);
/// * entre grupos se aplica lógica **AND** (Aventura O Cultural Y zona Ica);
/// * la búsqueda por texto se combina también con lógica **AND**.
///
/// El modelo es genérico: basta con indicar cómo extraer los valores de cada
/// grupo para usarlo con cualquier lista (en la app, [LugarIca]). Los valores
/// se comparan normalizados (minúsculas y sin acentos) para que los nombres de
/// la BD y las etiquetas traducidas coincidan.
class FiltrosActividades<T> {
  static const String categoria = 'categoria';
  static const String zona = 'zona';
  static const String tipo = 'tipo';

  /// Grupo reservado para la búsqueda por texto (comparación por `contains`).
  static const String texto = 'texto';

  /// Categorías "paraguas": el grupo [tipo] usa el resto como modalidades.
  static const Set<String> _categoriasGenerales = {
    'aventura',
    'naturaleza',
    'cultural',
    'cultura',
    'gastronomia y vino',
    'gastronomia',
    'turismo',
  };

  final Map<String, List<String> Function(T)> _extractores;
  final Map<String, Set<String>> _seleccion = <String, Set<String>>{};

  String _textoBusqueda = '';

  // ignore: prefer_initializing_formals
  FiltrosActividades({required Map<String, List<String> Function(T)> extractores})
      : _extractores = extractores;

  /// Configuración lista para usar con el catálogo único de lugares.
  static FiltrosActividades<LugarIca> paraLugares() => FiltrosActividades<LugarIca>(
        extractores: {
          categoria: (lugar) => lugar.categorias,
          zona: (lugar) => lugar.distrito.isEmpty
              ? const <String>[]
              : <String>[lugar.distrito],
          tipo: (lugar) => lugar.categorias
              .where((c) => !_categoriasGenerales.contains(normalizar(c)))
              .toList(),
          texto: (lugar) => <String>[
                lugar.nombre,
                lugar.distrito,
                lugar.descripcion,
                ...lugar.categorias,
              ],
        },
      );

  String get textoBusqueda => _textoBusqueda;

  bool get hayTextoBusqueda => _textoBusqueda.trim().isNotEmpty;

  bool get hayFiltros =>
      _seleccion.values.any((valores) => valores.isNotEmpty) || hayTextoBusqueda;

  /// Cuántos filtros hay puestos, sumando todos los grupos.
  ///
  /// Lo usa la insignia de la barra de filtros plegada: sin un número ahí,
  /// quien pliega los filtros pierde de vista que la lista está recortada.
  /// El texto de búsqueda no cuenta: ya se ve escrito en su propia caja.
  int get totalSeleccionados =>
      _seleccion.values.fold(0, (suma, valores) => suma + valores.length);

  Set<String> seleccionados(String grupo) =>
      Set<String>.unmodifiable(_seleccion[grupo] ?? const <String>{});

  bool estaSeleccionado(String grupo, String valor) =>
      (_seleccion[grupo] ?? const <String>{})
          .any((seleccionado) => normalizar(seleccionado) == normalizar(valor));

  /// Valores disponibles de [item] para un grupo de filtros.
  List<String> valoresDe(T item, String grupo) =>
      _extractores[grupo]?.call(item) ?? const <String>[];

  /// Opciones distintas de un grupo, ordenadas, a partir de una colección.
  List<String> opciones(String grupo, Iterable<T> items) {
    final vistos = <String, String>{};
    for (final item in items) {
      for (final valor in valoresDe(item, grupo)) {
        vistos.putIfAbsent(normalizar(valor), () => valor.trim());
      }
    }
    final resultado = vistos.values.toList();
    resultado.sort((a, b) => normalizar(a).compareTo(normalizar(b)));
    return resultado;
  }

  /// Añade o quita [valor] del grupo, conservando el resto de selecciones.
  void alternar(String grupo, String valor) {
    if (normalizar(valor).isEmpty) return;

    final valores = _seleccion.putIfAbsent(grupo, () => <String>{});
    if (estaSeleccionado(grupo, valor)) {
      valores.removeWhere(
        (seleccionado) => normalizar(seleccionado) == normalizar(valor),
      );
    } else {
      valores.add(valor);
    }
    if (valores.isEmpty) _seleccion.remove(grupo);
  }

  void limpiarGrupo(String grupo) => _seleccion.remove(grupo);

  void definirTextoBusqueda(String valor) => _textoBusqueda = valor;

  void limpiarTextoBusqueda() => _textoBusqueda = '';

  /// Limpia todos los grupos y la búsqueda por texto.
  void limpiarTodo() {
    _seleccion.clear();
    _textoBusqueda = '';
  }

  /// `true` cuando el item cumple todos los filtros activos.
  bool coincide(T item) {
    for (final entrada in _seleccion.entries) {
      if (entrada.value.isEmpty) continue;

      final valoresItem =
          valoresDe(item, entrada.key).map(normalizar).toList();
      final coincideConGrupo = entrada.value
          .map(normalizar)
          .any((valor) => valoresItem.contains(valor));
      if (!coincideConGrupo) return false;
    }

    final busqueda = normalizar(_textoBusqueda);
    if (busqueda.isEmpty) return true;

    return valoresDe(item, texto)
        .any((valor) => normalizar(valor).contains(busqueda));
  }

  static String normalizar(String valor) {
    final texto = valor.toLowerCase().trim();
    const reemplazos = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
      'ñ': 'n',
    };
    final resultado = StringBuffer();
    for (final codigo in texto.runes) {
      final caracter = String.fromCharCode(codigo);
      resultado.write(reemplazos[caracter] ?? caracter);
    }
    return resultado.toString();
  }
}
