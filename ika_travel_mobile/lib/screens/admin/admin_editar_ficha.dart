import 'package:flutter/material.dart';

import '../../models/lugar_modelo.dart';
import '../../services/dircetur_admin_service.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A8 · Editar ficha.
///
/// En el diseño de escritorio el formulario ocupa dos tercios y la vista
/// previa el tercio restante. En el teléfono van uno debajo del otro, con la
/// vista previa primero: así se ve de inmediato el efecto de lo que se
/// escribe, que es el sentido de tenerla.
class AdminEditarFicha extends StatefulWidget {
  /// Ficha a editar. **Nula** significa alta nueva: la misma pantalla sirve
  /// para los dos casos porque pide exactamente los mismos datos, y tener dos
  /// formularios distintos solo garantizaba que uno se quedara atrás.
  final LugarIca? lugar;

  const AdminEditarFicha({super.key, this.lugar});

  /// `true` cuando se está dando de alta un atractivo que aún no existe.
  bool get esAlta => lugar == null;

  @override
  State<AdminEditarFicha> createState() => _AdminEditarFichaState();
}

class _AdminEditarFichaState extends State<AdminEditarFicha> {
  final _admin = DirceturAdminService();

  late final TextEditingController _nombre;
  late final TextEditingController _distrito;
  late final TextEditingController _descripcion;
  late final TextEditingController _recomendacion;
  late final TextEditingController _duracion;
  late final TextEditingController _latitud;
  late final TextEditingController _longitud;

  /// Fotos de la ficha (`attraction_image.url`). Se editan como lista porque
  /// el orden importa: la primera es la que sale en la galería del turista.
  late List<String> _fotos;

  /// Slugs de categoría marcados. La app muestra nombres, el backend recibe
  /// slugs; `_categorias` guarda la correspondencia entre ambos.
  late Set<String> _slugsElegidos;
  List<({String nombre, String slug})> _categorias = const [];
  bool _cargandoCategorias = true;

  /// `attraction.is_active`: si se apaga, la ficha deja de verse en la app
  /// del turista sin borrarla. Es lo que pide la fiscalización cuando un
  /// atractivo cierra temporalmente.
  late bool _visible;

  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    final l = widget.lugar;
    _nombre = TextEditingController(text: l?.nombre ?? '');
    _distrito = TextEditingController(text: l?.distrito ?? '');
    _descripcion = TextEditingController(text: l?.descripcion ?? '');
    _recomendacion = TextEditingController(text: l?.recomendacionOficial ?? '');
    // 60 minutos es el mismo valor por defecto que usa el modelo cuando el
    // backend no especifica duración.
    _duracion = TextEditingController(text: '${l?.duracionVisitaMinutos ?? 60}');
    _latitud = TextEditingController(text: l?.latitud?.toString() ?? '');
    _longitud = TextEditingController(text: l?.longitud?.toString() ?? '');
    _fotos = List<String>.from(l?.imagenes ?? const <String>[]);
    _slugsElegidos = <String>{};
    _visible = true;
    _cargarCategorias();
  }

  /// Trae las categorías del catálogo y marca las que ya tiene la ficha.
  ///
  /// El listado del turista entrega **nombres** de categoría, no slugs, así
  /// que la correspondencia se hace por nombre. Si una categoría de la ficha
  /// ya no existe en el catálogo, simplemente no queda marcada: no se
  /// inventa un slug que el servidor rechazaría.
  Future<void> _cargarCategorias() async {
    final lista = await _admin.listarCategorias();
    if (!mounted) return;
    final porNombre = {
      for (final c in lista) c.nombre.toLowerCase().trim(): c.slug,
    };
    setState(() {
      _categorias = lista;
      _cargandoCategorias = false;
      _slugsElegidos = (widget.lugar?.categorias ?? const <String>[])
          .map((n) => porNombre[n.toLowerCase().trim()])
          .whereType<String>()
          .toSet();
    });
  }

  @override
  void dispose() {
    _nombre.dispose();
    _distrito.dispose();
    _descripcion.dispose();
    _recomendacion.dispose();
    _duracion.dispose();
    _latitud.dispose();
    _longitud.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TemaAdmin.fondo,
      appBar: AppBar(
        backgroundColor: TemaAdmin.fondoMenu,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: TemaAdmin.texto),
        title: Text(
          widget.esAlta ? 'Nueva ficha' : 'Editar ficha',
          style: const TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            color: TemaAdmin.texto,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: TemaAdmin.borde),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Text(
            widget.lugar?.nombre ?? 'Atractivo nuevo',
            style: TemaAdmin.tituloPantalla,
          ),
          const SizedBox(height: 4),
          Text(
            widget.esAlta
                ? 'Se publicará en la app en cuanto la guardes.'
                : 'Al guardar, la ficha se marca como revisada hoy.',
            style: TemaAdmin.subtituloPantalla,
          ),
          const SizedBox(height: 14),
          _vistaPrevia(),
          const SizedBox(height: TemaAdmin.espacioSeccion),
          TarjetaAdmin(
            titulo: 'Información para el turista',
            hijo: Column(
              children: [
                _campo('Nombre de la actividad', _nombre),
                _campo('Distrito', _distrito),
                _campo(
                  'Duración de la visita (minutos)',
                  _duracion,
                  teclado: TextInputType.number,
                ),
                _campo('Descripción', _descripcion, lineas: 4),
                _campo(
                  'Recomendación oficial',
                  _recomendacion,
                  lineas: 3,
                  ayuda: 'Se muestra en verde en la ficha del turista.',
                ),
              ],
            ),
          ),
          const SizedBox(height: TemaAdmin.espacioSeccion),
          TarjetaAdmin(titulo: 'Fotos', hijo: _seccionFotos()),
          const SizedBox(height: TemaAdmin.espacioSeccion),
          TarjetaAdmin(titulo: 'Categorías', hijo: _seccionCategorias()),
          const SizedBox(height: TemaAdmin.espacioSeccion),
          TarjetaAdmin(
            titulo: 'Ubicación en el mapa',
            hijo: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _campo('Latitud', _latitud,
                          teclado: const TextInputType.numberWithOptions(
                              decimal: true, signed: true)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _campo('Longitud', _longitud,
                          teclado: const TextInputType.numberWithOptions(
                              decimal: true, signed: true)),
                    ),
                  ],
                ),
                const Text(
                  'Es el punto al que lleva el botón "Ver en el mapa" del '
                  'turista. Si se deja en blanco, no se cambia.',
                  style: TextStyle(fontSize: 11, color: TemaAdmin.textoTenue),
                ),
              ],
            ),
          ),
          const SizedBox(height: TemaAdmin.espacioSeccion),
          TarjetaAdmin(
            titulo: 'Visibilidad',
            hijo: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _visible
                            ? 'Visible para el turista'
                            : 'Oculta para el turista',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: TemaAdmin.texto,
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Ocultarla no la borra: deja de aparecer en la app y '
                        'se puede volver a mostrar cuando reabra.',
                        style: TextStyle(
                            fontSize: 11, color: TemaAdmin.textoTenue),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Switch(
                    value: _visible,
                    activeThumbColor: TemaAdmin.naranja,
                    onChanged: (v) => setState(() => _visible = v),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: BotonAdminSecundario(
                  texto: 'Cancelar',
                  onTap: () => Navigator.pop(context, false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: _guardando
                    ? const Center(
                        child: SizedBox(
                          height: 22,
                          width: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: TemaAdmin.naranja,
                          ),
                        ),
                      )
                    : BotonAdmin(
                        texto: widget.esAlta ? 'Crear y publicar' : 'Guardar y publicar',
                        icono: Icons.check_rounded,
                        onTap: _guardar,
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _vistaPrevia() {
    return TarjetaAdmin(
      titulo: 'Así se ve en la app',
      hijo: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _imagen(),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _nombre.text.trim().isEmpty ? 'Sin nombre' : _nombre.text,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: TemaAdmin.texto,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _distrito.text,
                  style: TemaAdmin.etiqueta,
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    DistintivoAdmin.neutro(
                      widget.lugar?.categoriaPrincipal ?? 'Sin categoría',
                    ),
                    DistintivoAdmin.exito('Operador verificado'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _imagen() {
    const lado = 66.0;
    // En un alta la portada es la primera foto que se vaya añadiendo.
    final url = _fotos.isNotEmpty
        ? _fotos.first
        : (widget.lugar?.imagenPrincipal ?? '');
    final vacia = Container(
      width: lado,
      height: lado,
      color: TemaAdmin.separador,
      child: const Icon(Icons.photo_outlined,
          size: 22, color: TemaAdmin.textoTenue),
    );
    if (url.startsWith('http')) {
      return Image.network(url,
          width: lado, height: lado, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => vacia);
    }
    return Image.asset(url,
        width: lado, height: lado, fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => vacia);
  }

  Widget _campo(
    String etiqueta,
    TextEditingController controlador, {
    int lineas = 1,
    String? ayuda,
    TextInputType? teclado,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: TemaAdmin.etiqueta),
          const SizedBox(height: 5),
          TextField(
            controller: controlador,
            maxLines: lineas,
            keyboardType: teclado,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: TemaAdmin.fondo,
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 11, horizontal: 11),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
                borderSide: const BorderSide(color: TemaAdmin.borde),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
                borderSide: const BorderSide(color: TemaAdmin.borde),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
                borderSide: const BorderSide(color: TemaAdmin.naranja),
              ),
            ),
          ),
          if (ayuda != null) ...[
            const SizedBox(height: 4),
            Text(
              ayuda,
              style: const TextStyle(fontSize: 11, color: TemaAdmin.textoTenue),
            ),
          ],
        ],
      ),
    );
  }

  /// Lista de fotos con su orden. La primera es la de portada, y por eso se
  /// puede subir una foto a ese puesto en vez de solo añadir y quitar.
  Widget _seccionFotos() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_fotos.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Esta ficha no tiene fotos. El turista verá un recuadro vacío.',
              style: TextStyle(fontSize: 12, color: TemaAdmin.textoTenue),
            ),
          ),
        for (var i = 0; i < _fotos.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: _miniatura(_fotos[i]),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (i == 0)
                        const Text(
                          'Portada',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: TemaAdmin.naranja,
                          ),
                        ),
                      Text(
                        _fotos[i],
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11, color: TemaAdmin.textoTenue),
                      ),
                    ],
                  ),
                ),
                if (i > 0)
                  IconButton(
                    tooltip: 'Usar como portada',
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    color: TemaAdmin.textoTenue,
                    onPressed: () => setState(() {
                      final f = _fotos.removeAt(i);
                      _fotos.insert(0, f);
                    }),
                  ),
                IconButton(
                  tooltip: 'Quitar foto',
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  color: TemaAdmin.rojo,
                  onPressed: () => setState(() => _fotos.removeAt(i)),
                ),
              ],
            ),
          ),
        BotonAdminSecundario(
          texto: 'Añadir foto',
          onTap: _pedirUrlDeFoto,
        ),
        const SizedBox(height: 6),
        const Text(
          'Se pega la dirección de una imagen ya publicada en internet. '
          'El servidor guarda la dirección, no el archivo.',
          style: TextStyle(fontSize: 11, color: TemaAdmin.textoTenue),
        ),
      ],
    );
  }

  Widget _miniatura(String url) {
    const lado = 44.0;
    final vacia = Container(
      width: lado,
      height: lado,
      color: TemaAdmin.separador,
      child: const Icon(Icons.photo_outlined,
          size: 18, color: TemaAdmin.textoTenue),
    );
    if (url.startsWith('http')) {
      return Image.network(url,
          width: lado,
          height: lado,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => vacia);
    }
    return Image.asset(url,
        width: lado,
        height: lado,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => vacia);
  }

  Future<void> _pedirUrlDeFoto() async {
    final control = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaAdmin.tarjeta,
        title: const Text('Añadir foto',
            style: TextStyle(fontSize: 15, color: TemaAdmin.texto)),
        content: TextField(
          controller: control,
          autofocus: true,
          keyboardType: TextInputType.url,
          style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
          decoration: const InputDecoration(
            hintText: 'https://...',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, control.text.trim()),
            child: const Text('Añadir'),
          ),
        ],
      ),
    );
    control.dispose();
    if (url == null || url.isEmpty) return;
    if (!url.startsWith('http')) {
      _avisar('La dirección debe empezar por http o https.', error: true);
      return;
    }
    setState(() => _fotos.add(url));
  }

  Widget _seccionCategorias() {
    if (_cargandoCategorias) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(
                strokeWidth: 2.2, color: TemaAdmin.naranja),
          ),
        ),
      );
    }
    if (_categorias.isEmpty) {
      return const Text(
        'No se pudieron cargar las categorías. Al guardar se dejarán como '
        'están, sin tocarlas.',
        style: TextStyle(fontSize: 12, color: TemaAdmin.textoTenue),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final c in _categorias)
              FilterChip(
                label: Text(c.nombre, style: const TextStyle(fontSize: 12)),
                selected: _slugsElegidos.contains(c.slug),
                showCheckmark: false,
                backgroundColor: TemaAdmin.fondo,
                selectedColor: TemaAdmin.naranja.withValues(alpha: 0.16),
                side: BorderSide(
                  color: _slugsElegidos.contains(c.slug)
                      ? TemaAdmin.naranja
                      : TemaAdmin.borde,
                ),
                onSelected: (sel) => setState(() {
                  sel ? _slugsElegidos.add(c.slug) : _slugsElegidos.remove(c.slug);
                }),
              ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Deciden en qué filtros aparece la ficha y qué recomienda la app '
          'según los gustos del turista.',
          style: TextStyle(fontSize: 11, color: TemaAdmin.textoTenue),
        ),
      ],
    );
  }

  Future<void> _guardar() async {
    if (_nombre.text.trim().isEmpty) {
      _avisar('El nombre no puede quedar vacío.', error: true);
      return;
    }
    if (widget.lugar?.esMock ?? false) {
      _avisar(
        'Esta ficha viene del catálogo guardado, no de la base de datos. '
        'Conéctate al servidor para poder editarla.',
        error: true,
      );
      return;
    }

    // Las coordenadas se validan antes de salir: el servidor rechaza el
    // cuerpo entero si una viene mal, y se perderían también los textos.
    final lat = _coordenada(_latitud.text, maximo: 90, nombre: 'latitud');
    final lon = _coordenada(_longitud.text, maximo: 180, nombre: 'longitud');
    if (lat.invalida || lon.invalida) {
      _avisar(
        'Revisa ${lat.invalida ? 'la latitud' : 'la longitud'}: debe ser un '
        'número dentro del rango del mapa.',
        error: true,
      );
      return;
    }

    // En un alta, el servidor exige descripción y coordenadas; en una edición
    // no, porque lo que no se manda se queda como está. Se avisa aquí para no
    // gastar un viaje al servidor y recibir un 422 sin explicación.
    if (widget.esAlta) {
      if (_descripcion.text.trim().isEmpty) {
        _avisar('Un atractivo nuevo necesita descripción.', error: true);
        return;
      }
      if (lat.valor == null || lon.valor == null) {
        _avisar(
          'Un atractivo nuevo necesita latitud y longitud: sin ellas no se '
          'puede situar en el mapa.',
          error: true,
        );
        return;
      }
    }

    setState(() => _guardando = true);

    final cuerpo = <String, dynamic>{
      'name': _nombre.text.trim(),
      'district': _distrito.text.trim(),
      'description': _descripcion.text.trim(),
      'official_recommendation': _recomendacion.text.trim(),
      'visit_duration_minutes': int.tryParse(_duracion.text.trim()) ??
          widget.lugar?.duracionVisitaMinutos ??
          60,
      'image_urls': _fotos,
      'is_active': _visible,
      // Campos que solo se mandan si hay algo que mandar: el esquema del
      // servidor trata cada clave ausente como "no tocar", y enviar null
      // borraría datos buenos.
      if (lat.valor != null) 'latitude': lat.valor,
      if (lon.valor != null) 'longitude': lon.valor,
      // Si las categorías no se pudieron cargar, no se mandan: sustituirlas
      // por un conjunto vacío dejaría la ficha sin ninguna.
      if (_categorias.isNotEmpty) 'category_slugs': _slugsElegidos.toList(),
    };

    final ok = widget.esAlta
        ? await _admin.crearAtractivo(cuerpo)
        : await _admin.actualizarAtractivo(widget.lugar!.id, cuerpo);
    if (!mounted) return;
    setState(() => _guardando = false);

    if (ok) {
      _avisar(widget.esAlta
          ? 'Atractivo creado y publicado.'
          : 'Ficha guardada y publicada.');
      Navigator.pop(context, true);
    } else {
      _avisar(
        'El servidor rechazó el cambio. Revisa que tu sesión de '
        'administrador siga activa.',
        error: true,
      );
    }
  }

  /// Interpreta una coordenada escrita a mano.
  ///
  /// Vacía significa "no la cambies", no "ponla en cero": un cero mandaría el
  /// atractivo al golfo de Guinea.
  ({double? valor, bool invalida}) _coordenada(
    String texto, {
    required double maximo,
    required String nombre,
  }) {
    final limpio = texto.trim().replaceAll(',', '.');
    if (limpio.isEmpty) return (valor: null, invalida: false);
    final n = double.tryParse(limpio);
    if (n == null || n < -maximo || n > maximo) {
      return (valor: null, invalida: true);
    }
    return (valor: n, invalida: false);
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
