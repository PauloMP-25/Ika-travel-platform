import 'package:flutter/material.dart';

import '../config/colores_tema.dart';
import '../config/navegacion_service.dart';
import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../models/filtros_actividades.dart';
import '../models/lugar_modelo.dart';
import '../services/lugares_service.dart';
import 'pantalla_detalle.dart';

/// Galería de lugares turísticos.
///
/// Comparte la fuente de datos con el mapa ([LugaresService], que los trae de
/// la base de datos), así que los dos muestran exactamente los mismos lugares,
/// con los mismos nombres, categorías y colores.
class PantallaActividades extends StatefulWidget {
  final VoidCallback? onVolverInicio;

  const PantallaActividades({super.key, this.onVolverInicio});

  @override
  State<PantallaActividades> createState() => _PantallaActividadesState();
}

class _PantallaActividadesState extends State<PantallaActividades> {
  final TextEditingController _buscadorController = TextEditingController();
  final LugaresService _lugaresService = LugaresService();
  final FiltrosActividades<LugarIca> _filtros = FiltrosActividades.paraLugares();

  List<LugarIca> _lugares = const [];
  List<String> _categorias = const [];

  /// Las tres filas de filtros ocupaban unos 200 px de alto, casi una cuarta
  /// parte de la pantalla, antes de que se viera la primera actividad. Van
  /// plegadas y se abren a mano; lo que esté filtrado se sigue viendo plegado,
  /// para que nadie se quede mirando una lista corta sin saber por qué.
  bool _filtrosAbiertos = false;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscadorController.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool forzar = false}) async {
    if (mounted) setState(() => _cargando = true);
    final lugares = await _lugaresService.obtenerLugares(forzarRecarga: forzar);
    final categorias = await _lugaresService.obtenerCategorias(
      forzarRecarga: forzar,
    );
    if (!mounted) return;
    setState(() {
      _lugares = lugares;
      _categorias = categorias;
      _cargando = false;
    });
  }

  /// Filtros aplicados sobre el catálogo único: OR dentro de cada grupo y AND
  /// entre grupos (incluida la búsqueda por texto).
  List<LugarIca> get _filtrados => _lugares.where(_filtros.coincide).toList();

  /// Traduce las categorías conocidas; las nuevas de la BD se muestran tal cual.
  String _etiquetaCategoria(String categoria) {
    switch (categoria.toLowerCase()) {
      case 'todas':
        return context.tr('categoria_todas');
      case 'aventura':
        return context.tr('categoria_aventura');
      case 'naturaleza':
        return context.tr('categoria_naturaleza');
      case 'cultural':
      case 'cultura':
        return context.tr('categoria_cultura');
      case 'gastronomía y vino':
      case 'gastronomia y vino':
      case 'gastronomía':
      case 'gastronomia':
        return context.tr('categoria_gastronomia');
      default:
        return categoria;
    }
  }

  void _alternarFiltro(String grupo, String valor) =>
      setState(() => _filtros.alternar(grupo, valor));

  void _limpiarGrupo(String grupo) =>
      setState(() => _filtros.limpiarGrupo(grupo));

  void _limpiarFiltros() {
    setState(() {
      _buscadorController.clear();
      _filtros.limpiarTodo();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorTexto = TemaApp.texto(context);
    final visibles = _filtrados;

    return Scaffold(
      backgroundColor: TemaApp.fondo(context),
      body: SafeArea(
        child: Column(
          children: [
            _encabezado(colorTexto, visibles.length),
            _buscador(),
            const SizedBox(height: 12),
            _filtrosVisuales(colorTexto),
            if (!_cargando && _lugaresService.usandoMocks) _avisoSinConexion(),
            const SizedBox(height: 10),
            Expanded(child: _contenido(visibles)),
          ],
        ),
      ),
    );
  }

  Widget _encabezado(Color colorTexto, int total) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_rounded, color: colorTexto),
            onPressed: () => widget.onVolverInicio?.call(),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  context.tr('actividades'),
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: colorTexto,
                  ),
                ),
                if (!_cargando)
                  Text(
                    '$total ${context.tr('lugares_en_ica')}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: TemaApp.textoSecundario(context),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: context.tr('ver_en_mapa'),
            icon: const Icon(Icons.map_rounded,
                color: AppColores.turquesaOasis),
            onPressed: () => NavegacionService.irAMapa(),
          ),
        ],
      ),
    );
  }

  Widget _buscador() {
    final colorTexto = TemaApp.texto(context);
    final colorTextoSecundario = TemaApp.textoSecundario(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: TextField(
        controller: _buscadorController,
        onChanged: (valor) =>
            setState(() => _filtros.definirTextoBusqueda(valor)),
        style: TextStyle(color: colorTexto),
        decoration: InputDecoration(
          hintText: context.tr('buscar_actividad'),
          hintStyle: TextStyle(color: colorTextoSecundario, fontSize: 14),
          prefixIcon: const Icon(Icons.search_rounded,
              color: AppColores.naranjaBoton),
          suffixIcon: _filtros.hayTextoBusqueda
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 20),
                  color: colorTextoSecundario,
                  onPressed: () {
                    _buscadorController.clear();
                    setState(() => _filtros.limpiarTextoBusqueda());
                  },
                )
              : null,
          filled: true,
          fillColor: TemaApp.tarjeta(context),
          contentPadding: const EdgeInsets.symmetric(vertical: 0),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(30),
            borderSide: const BorderSide(
              color: AppColores.naranjaBoton,
              width: 1.6,
            ),
          ),
        ),
      ),
    );
  }

  /// Fila de categorías más las de zona y tipo, derivadas de los mismos
  /// lugares. Mantiene el estilo de chips original de la pantalla.
  Widget _filtrosVisuales(Color colorTexto) {
    final activos = _filtros.hayFiltros;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _cabeceraFiltros(colorTexto, activos),
        if (!_filtrosAbiertos && activos) _resumenFiltros(),
        if (_filtrosAbiertos) ..._cuerpoFiltros(colorTexto),
      ],
    );
  }

  /// Barra que abre y cierra los filtros, con el número de filtros puestos.
  Widget _cabeceraFiltros(Color colorTexto, bool activos) {
    final total = _filtros.totalSeleccionados;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: InkWell(
        key: const Key('alternar_filtros'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _filtrosAbiertos = !_filtrosAbiertos),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(Icons.tune_rounded,
                  size: 18, color: TemaApp.textoSecundario(context)),
              const SizedBox(width: 8),
              Text(
                _filtrosAbiertos
                    ? context.tr('ocultar_filtros')
                    : context.tr('filtros'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorTexto,
                ),
              ),
              if (total > 0) ...[
                const SizedBox(width: 7),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppColores.naranjaBoton,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    '$total',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (activos)
                TextButton(
                  key: const Key('limpiar_filtros'),
                  onPressed: _limpiarFiltros,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColores.naranjaBoton,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    context.tr('limpiar_filtros'),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              Icon(
                _filtrosAbiertos
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20,
                color: TemaApp.textoSecundario(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Con los filtros plegados, se enseña qué está aplicado: una lista corta
  /// sin explicación parece un fallo de la app.
  Widget _resumenFiltros() {
    final puestos = <String>[
      for (final g in [
        FiltrosActividades.categoria,
        FiltrosActividades.zona,
        FiltrosActividades.tipo,
      ])
        ..._filtros.seleccionados(g),
    ];
    if (puestos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final v in puestos)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: AppColores.naranjaBoton.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _etiquetaCategoria(v),
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColores.naranjaBoton,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _cuerpoFiltros(Color colorTexto) {
    return [
        _filaFiltros(
          etiqueta: context.tr('filtrar_categoria'),
          grupo: FiltrosActividades.categoria,
          opciones: _categorias,
          colorTexto: colorTexto,
          etiquetaDe: _etiquetaCategoria,
          iconoDe: (valor) => CategoriasLugar.estilo(valor).icono,
          colorDe: (valor) => CategoriasLugar.estilo(valor).color,
        ),
        _filaFiltros(
          etiqueta: context.tr('filtrar_zona'),
          grupo: FiltrosActividades.zona,
          opciones: _filtros.opciones(FiltrosActividades.zona, _lugares),
          colorTexto: colorTexto,
          etiquetaDe: (valor) => valor,
          iconoDe: (_) => Icons.location_on_rounded,
          colorDe: (_) => AppColores.turquesaOasis,
        ),
        _filaFiltros(
          etiqueta: context.tr('filtrar_tipo'),
          grupo: FiltrosActividades.tipo,
          opciones: _filtros.opciones(FiltrosActividades.tipo, _lugares),
          colorTexto: colorTexto,
          etiquetaDe: _etiquetaCategoria,
          iconoDe: (_) => Icons.category_rounded,
          colorDe: (_) => AppColores.naranjaBoton,
        ),
    ];
  }

  Widget _filaFiltros({
    required String etiqueta,
    required String grupo,
    required List<String> opciones,
    required Color colorTexto,
    required String Function(String) etiquetaDe,
    required IconData Function(String) iconoDe,
    required Color Function(String) colorDe,
  }) {
    if (opciones.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              etiqueta,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: TemaApp.textoSecundario(context),
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 38,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: opciones.length + 1,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final esTodas = index == 0;
                final valor = esTodas ? 'Todas' : opciones[index - 1];
                final seleccionada = esTodas
                    ? _filtros.seleccionados(grupo).isEmpty
                    : _filtros.estaSeleccionado(grupo, valor);
                final color = esTodas ? AppColores.naranjaBoton : colorDe(valor);
                final icono = esTodas ? Icons.apps_rounded : iconoDe(valor);

                return InkWell(
                  key: ValueKey('filtro_${grupo}_${esTodas ? 'todas' : valor}'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => esTodas
                      ? _limpiarGrupo(grupo)
                      : _alternarFiltro(grupo, valor),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: seleccionada ? color : TemaApp.tarjeta(context),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: seleccionada
                            ? color
                            : color.withValues(alpha: 0.35),
                        width: 1.3,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          icono,
                          size: 15,
                          color: seleccionada ? Colors.white : color,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          esTodas
                              ? context.tr('categoria_todas')
                              : etiquetaDe(valor),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: seleccionada
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: seleccionada ? Colors.white : colorTexto,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _avisoSinConexion() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4E0),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: AppColores.naranjaBoton.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_rounded,
                size: 16, color: AppColores.naranjaBoton),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                context.tr('modo_sin_conexion_lugares'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColores.marronOscuro,
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => _cargar(forzar: true),
              child: Text(
                context.tr('reintentar'),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenido(List<LugarIca> visibles) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: AppColores.naranjaBoton),
      );
    }

    if (visibles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.search_off_rounded,
                  size: 58, color: TemaApp.textoSecundario(context)),
              const SizedBox(height: 12),
              Text(
                context.tr('no_actividades'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: TemaApp.textoSecundario(context),
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: _limpiarFiltros,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(context.tr('limpiar')),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      color: AppColores.naranjaBoton,
      onRefresh: () => _cargar(forzar: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        itemCount: visibles.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) => _tarjetaLugar(visibles[index]),
      ),
    );
  }

  Widget _tarjetaLugar(LugarIca lugar) {
    final colorTexto = TemaApp.texto(context);
    final colorTextoSecundario = TemaApp.textoSecundario(context);
    final estilo = lugar.estilo;

    return Material(
      color: TemaApp.tarjeta(context),
      borderRadius: BorderRadius.circular(16),
      elevation: 1.5,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => PantallaDetalle(lugar: lugar)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _miniatura(lugar),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      lugar.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                        height: 1.25,
                        color: colorTexto,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.location_on_rounded,
                            size: 13, color: colorTextoSecundario),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            lugar.distrito,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colorTextoSecundario,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: estilo.color.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(estilo.icono,
                                    size: 11, color: estilo.color),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    _etiquetaCategoria(lugar.categoriaPrincipal),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: estilo.color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColores.naranjaBoton.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 11,
                                color: AppColores.naranjaBoton,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                lugar.duracionVisitaFormateada,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppColores.naranjaBoton,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (lugar.tieneCoordenadas) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: context.tr('ver_en_mapa'),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            icon: const Icon(Icons.map_rounded, size: 17),
                            color: AppColores.turquesaOasis,
                            onPressed: () => NavegacionService.irAMapaConLugar(
                              lugar.id,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded,
                  size: 15, color: colorTextoSecundario),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniatura(LugarIca lugar) {
    final imagen = lugar.imagenPrincipal;
    final estilo = lugar.estilo;

    Widget respaldo() => Container(
      width: 76,
      height: 76,
      color: estilo.color.withValues(alpha: 0.15),
      child: Icon(estilo.icono, color: estilo.color, size: 28),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: imagen.startsWith('assets/')
          ? Image.asset(
              imagen,
              width: 76,
              height: 76,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => respaldo(),
            )
          : Image.network(
              imagen,
              width: 76,
              height: 76,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => respaldo(),
              loadingBuilder: (context, child, progress) =>
                  progress == null ? child : respaldo(),
            ),
    );
  }
}
