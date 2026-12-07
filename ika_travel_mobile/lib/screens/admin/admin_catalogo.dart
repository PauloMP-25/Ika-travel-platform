import 'package:flutter/material.dart';

import '../../models/lugar_modelo.dart';
import '../../services/dircetur_admin_service.dart';
import '../../services/lugares_service.dart';
import 'admin_editar_ficha.dart';
import 'admin_operadores.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A3 · Catálogo y operadores.
///
/// El diseño de escritorio es una tabla de siete columnas. En un teléfono una
/// tabla así obliga a desplazarse en horizontal y se vuelve ilegible, así que
/// cada fila pasa a ser una tarjeta con la misma información y el mismo
/// orden de lectura: foto, nombre, operador, categoría, precio, horario,
/// estado y última revisión.
class AdminCatalogo extends StatelessWidget {
  const AdminCatalogo({super.key});

  @override
  Widget build(BuildContext context) {
    // Dos pestañas, como dice el título del diseño: las fichas que ve el
    // turista y los prestadores que DIRCETUR valida en el padrón.
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Container(
            color: TemaAdmin.fondoMenu,
            child: const TabBar(
              labelColor: TemaAdmin.naranja,
              unselectedLabelColor: TemaAdmin.textoSuave,
              indicatorColor: TemaAdmin.naranja,
              indicatorSize: TabBarIndicatorSize.tab,
              labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              unselectedLabelStyle:
                  TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              tabs: [
                Tab(text: 'Fichas del catálogo'),
                Tab(text: 'Operadores'),
              ],
            ),
          ),
          const Expanded(
            child: TabBarView(
              children: [_CatalogoFichas(), AdminOperadores()],
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogoFichas extends StatefulWidget {
  const _CatalogoFichas();

  @override
  State<_CatalogoFichas> createState() => _AdminCatalogoState();
}

class _AdminCatalogoState extends State<_CatalogoFichas> {
  final _lugares = LugaresService();
  final _admin = DirceturAdminService();
  final _buscador = TextEditingController();

  bool _cargando = true;
  List<LugarIca> _todos = const [];
  List<String> _categorias = const [];
  String _categoria = '';
  String _texto = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscador.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool forzar = false}) async {
    setState(() => _cargando = true);
    final lugares = await _lugares.obtenerLugares(forzarRecarga: forzar);
    final cats = await _lugares.obtenerCategorias(forzarRecarga: forzar);
    if (!mounted) return;
    setState(() {
      _todos = lugares;
      _categorias = cats;
      _cargando = false;
    });
  }

  List<LugarIca> get _filtrados =>
      _lugares.filtrar(_todos, categoria: _categoria, texto: _texto);

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: TemaAdmin.naranja),
      );
    }

    final lista = _filtrados;
    final sinRevisar = _todos.where((l) => l.descripcion.trim().isEmpty).length;

    return RefreshIndicator(
      color: TemaAdmin.naranja,
      onRefresh: () => _cargar(forzar: true),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Padding(
            padding: TemaAdmin.margenPantalla,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CabeceraAdmin(
                  titulo: 'Catálogo y operadores',
                  bajada: 'Actualiza precios, horarios y datos de contacto. '
                      'Lo que publiques aquí se descarga en la app para uso '
                      'sin conexión.',
                  acciones: [
                    BotonAdmin(
                      texto: 'Nueva ficha',
                      icono: Icons.add_rounded,
                      onTap: _crear,
                    ),
                    BotonAdminSecundario(
                      texto: 'Recargar',
                      icono: Icons.sync_rounded,
                      onTap: () => _cargar(forzar: true),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_lugares.usandoMocks)
                  const AvisoAdmin(
                    icono: Icons.cloud_off_rounded,
                    titulo: 'Mostrando el catálogo guardado',
                    detalle: 'No se pudo contactar con la base de datos. '
                        'Los cambios que hagas no se guardarán hasta que '
                        'vuelva el servicio.',
                  )
                else if (sinRevisar > 0)
                  AvisoAdmin(
                    titulo: '$sinRevisar fichas sin descripción',
                    detalle: 'La información incompleta afecta a la confianza '
                        'del turista. Revísalas y publícalas.',
                  ),
                const SizedBox(height: 12),
                _buscadorCampo(),
                const SizedBox(height: 10),
                _filtrosCategoria(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Mostrando ${lista.length} de ${_todos.length} fichas',
              style: TemaAdmin.etiqueta,
            ),
          ),
          const SizedBox(height: 10),
          if (lista.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'Ninguna ficha coincide con la búsqueda.',
                  style: TemaAdmin.etiqueta,
                ),
              ),
            )
          else
            ...lista.map(_tarjetaFicha),
        ],
      ),
    );
  }

  Widget _buscadorCampo() {
    return TextField(
      controller: _buscador,
      onChanged: (v) => setState(() => _texto = v),
      style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Buscar actividad u operador',
        hintStyle: const TextStyle(fontSize: 13.5, color: TemaAdmin.textoTenue),
        prefixIcon:
            const Icon(Icons.search_rounded, size: 19, color: TemaAdmin.textoSuave),
        filled: true,
        fillColor: TemaAdmin.tarjeta,
        contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
          borderSide: const BorderSide(color: TemaAdmin.borde),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
          borderSide: const BorderSide(color: TemaAdmin.borde),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
          borderSide: const BorderSide(color: TemaAdmin.naranja),
        ),
      ),
    );
  }

  Widget _filtrosCategoria() {
    final opciones = ['', ..._categorias];
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: opciones.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, i) {
          final cat = opciones[i];
          final activo = _categoria == cat;
          final nombre = cat.isEmpty ? 'Todas (${_todos.length})' : cat;
          return GestureDetector(
            onTap: () => setState(() => _categoria = cat),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(
                color: activo ? TemaAdmin.naranja : TemaAdmin.tarjeta,
                borderRadius: BorderRadius.circular(TemaAdmin.radioChip),
                border: Border.all(
                  color: activo ? TemaAdmin.naranja : TemaAdmin.borde,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                nombre,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: activo ? FontWeight.w700 : FontWeight.w500,
                  color: activo ? Colors.white : TemaAdmin.texto,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _tarjetaFicha(LugarIca lugar) {
    final verificado = lugar.descripcion.trim().isNotEmpty &&
        lugar.recomendacionOficial != null;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      decoration: TemaAdmin.decoracionTarjeta,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(TemaAdmin.radio),
          onTap: () => _editar(lugar),
          child: Padding(
            padding: const EdgeInsets.all(11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _miniatura(lugar),
                ),
                const SizedBox(width: 11),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lugar.nombre,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: TemaAdmin.texto,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(lugar.distrito, style: TemaAdmin.etiqueta),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          DistintivoAdmin.neutro(lugar.categoriaPrincipal),
                          DistintivoAdmin.neutro(
                            _duracion(lugar.duracionVisitaMinutos),
                            icono: Icons.schedule_rounded,
                          ),
                          if (verificado)
                            DistintivoAdmin.exito('Verificado')
                          else
                            DistintivoAdmin.aviso('Por verificar'),
                        ],
                      ),
                    ],
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.edit_outlined,
                        size: 17, color: TemaAdmin.textoSuave),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => _eliminar(lugar),
                      borderRadius: BorderRadius.circular(16),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.delete_outline_rounded,
                            size: 17, color: TemaAdmin.rojo),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniatura(LugarIca lugar) {
    final url = lugar.imagenPrincipal;
    const lado = 54.0;
    if (url.startsWith('http')) {
      return Image.network(
        url,
        width: lado,
        height: lado,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _miniaturaVacia(lado),
      );
    }
    return Image.asset(
      url,
      width: lado,
      height: lado,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => _miniaturaVacia(lado),
    );
  }

  Widget _miniaturaVacia(double lado) => Container(
        width: lado,
        height: lado,
        color: TemaAdmin.separador,
        child: const Icon(Icons.photo_outlined,
            size: 20, color: TemaAdmin.textoTenue),
      );

  String _duracion(int minutos) {
    if (minutos < 60) return '$minutos min';
    final h = minutos ~/ 60;
    final m = minutos % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  Future<void> _editar(LugarIca lugar) async {
    final cambiado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AdminEditarFicha(lugar: lugar)),
    );
    if (cambiado == true) _cargar(forzar: true);
  }

  /// Alta de un atractivo. Reusa el mismo formulario que la edición, que ya
  /// pide todos los campos que el servidor acepta.
  Future<void> _crear() async {
    final creado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AdminEditarFicha()),
    );
    if (creado == true) _cargar(forzar: true);
  }

  /// Baja de un atractivo. Se pide confirmación escribiendo nada, solo
  /// pulsando, pero el texto deja claro que no hay vuelta atrás: para
  /// retirarlo temporalmente está el interruptor de visibilidad de la ficha,
  /// que no pierde los datos.
  Future<void> _eliminar(LugarIca lugar) async {
    if (lugar.esMock) {
      _avisar(
        'Esta ficha viene del catálogo guardado, no de la base de datos.',
        error: true,
      );
      return;
    }

    final seguro = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaAdmin.tarjeta,
        title: const Text(
          'Eliminar del catálogo',
          style: TextStyle(fontSize: 15, color: TemaAdmin.texto),
        ),
        content: Text(
          '"${lugar.nombre}" desaparecerá para siempre, con sus fotos y su '
          'descripción. Si solo quieres que deje de verse, abre la ficha y '
          'apaga "Visible para el turista".',
          style: const TextStyle(fontSize: 12.5, color: TemaAdmin.textoTenue),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: TemaAdmin.rojo),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (seguro != true) return;

    final ok = await _admin.eliminarAtractivo(lugar.id);
    if (!mounted) return;
    _avisar(
      ok
          ? 'Atractivo eliminado.'
          : 'El servidor rechazó la eliminación. Revisa que tu sesión siga '
              'activa.',
      error: !ok,
    );
    if (ok) _cargar(forzar: true);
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
