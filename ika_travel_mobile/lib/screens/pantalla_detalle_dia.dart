import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/colores_tema.dart';
import '../config/navegacion_service.dart';
import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../services/lugares_service.dart';
import '../services/texto_ia.dart';
import '../services/weather_service.dart';

class PantallaDetalleDia extends StatefulWidget {
  final String tituloActividad;
  final String imagenActividad;
  final String? fecha;

  /// Id del atractivo en la BD, para pedir la recomendación de ese lugar.
  /// Es null cuando el lugar viene de los mocks (no existe en el backend).
  final String? atractivoId;

  /// Id del lugar dentro del catálogo de la app, para que "Ver en el mapa"
  /// haga zoom sobre ese punto. A diferencia de [atractivoId], este sí se
  /// llena también para los mocks, porque el mapa los conoce igual.
  final String? idLugar;

  const PantallaDetalleDia({
    super.key,
    required this.tituloActividad,
    required this.imagenActividad,
    this.fecha,
    this.atractivoId,
    this.idLugar,
  });

  @override
  State<PantallaDetalleDia> createState() => _PantallaDetalleDiaState();
}

class _PantallaDetalleDiaState extends State<PantallaDetalleDia> {
  final WeatherService _weatherService = WeatherService();

  Map<String, dynamic>? _climaActual;
  bool _cargando = true;

  String? _textoRecomendacionIA;
  String? _nombreAtractivo;

  /// Id del lugar al que debe saltar el mapa.
  ///
  /// La recomendación puede hablar de un atractivo distinto al que se abrió
  /// (por ejemplo al entrar desde Inicio, donde no se trae ninguno), así que
  /// se busca por nombre en el catálogo. Si no se encuentra, se usa el que
  /// llegó por parámetro.
  String? _idLugarMapa;
  double _scoreRecomendacion = 0.0;
  String _nivelRecomendacion = '';
  List<dynamic> _consejosIA = [];

  @override
  void initState() {
    super.initState();
    _cargarDatosClima();
  }

  Future<void> _cargarDatosClima() async {
    try {
      final clima = await _weatherService.obtenerClimaActual(
        destino: widget.tituloActividad,
        attractionId: widget.atractivoId,
      );
      await _weatherService.obtenerPronostico(
        destino: widget.tituloActividad,
        attractionId: widget.atractivoId,
      );

      // NUEVO: si hay atractivoId, usa el endpoint específico
      final recIA = widget.atractivoId != null
          ? await _weatherService.obtenerRecomendacionPorAtractivo(
              widget.atractivoId!,
            )
          : await _weatherService.obtenerRecomendacionDelDia();

      if (mounted) {
        setState(() {
          _climaActual = clima;
          if (recIA != null) {
            // La IA y el backend suelen devolver el texto salpicado de
            // emojis; se limpian antes de mostrarlos en la tarjeta.
            _textoRecomendacionIA =
                TextoIA.limpiar(recIA['recommendation_text'] as String?);
            _consejosIA = TextoIA.limpiarLista(recIA['consejos'] as List?);
            _nombreAtractivo = TextoIA.limpiar(
              recIA['atractivo_nombre'] as String?,
            );
            _scoreRecomendacion = (recIA['score'] as num?)?.toDouble() ?? 0.0;
            _nivelRecomendacion = (recIA['nivel'] as String?) ?? '';
          }
          _cargando = false;
        });
        _resolverLugarDelMapa();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  /// Busca en el catálogo el lugar que nombra la recomendación.
  Future<void> _resolverLugarDelMapa() async {
    final nombre = _nombreAtractivo?.trim();
    if (nombre == null || nombre.isEmpty) return;
    try {
      final lugares = await LugaresService().obtenerLugares();
      for (final l in lugares) {
        if (l.coincideCon(nombre) ||
            l.nombre.toLowerCase() == nombre.toLowerCase()) {
          if (mounted) setState(() => _idLugarMapa = l.id);
          return;
        }
      }
    } catch (_) {
      // Sin catálogo se usa el id que llegó por parámetro.
    }
  }

  String _obtenerFechaFormateada(BuildContext context) {
    if (widget.fecha != null && widget.fecha!.isNotEmpty) {
      return widget.fecha!;
    }
    final ahora = DateTime.now();
    final diaSemana = DateFormat(
      'EEEE',
      context.locale.languageCode,
    ).format(ahora);
    final mes = DateFormat('MMMM', context.locale.languageCode).format(ahora);
    final hora = DateFormat('hh:mm a').format(ahora);
    final diaCapitalizado = diaSemana[0].toUpperCase() + diaSemana.substring(1);
    final mesCapitalizado = mes[0].toUpperCase() + mes.substring(1);

    return '$diaCapitalizado, ${ahora.day} ${context.tr('de')} $mesCapitalizado ${context.tr('de')} ${ahora.year} - $hora';
  }

  Widget _buildImagenCabecera() {
    if (widget.imagenActividad.startsWith('assets/')) {
      return Image.asset(
        widget.imagenActividad,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Image.asset(
          'assets/images/carrusel_1_huacachina.jpg',
          fit: BoxFit.cover,
        ),
      );
    }
    return Image.network(
      widget.imagenActividad,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Image.asset(
        'assets/images/carrusel_1_huacachina.jpg',
        fit: BoxFit.cover,
      ),
    );
  }

  Color _colorScore(double score) {
    if (score >= 0.7) return const Color(0xFF2E7D32);
    if (score >= 0.4) return const Color(0xFFE65100);
    return const Color(0xFFC62828);
  }

  @override
  Widget build(BuildContext context) {
    final colorTexto = TemaApp.texto(context);
    final colorTextoSecundario = TemaApp.textoSecundario(context);
    final colorTarjeta = TemaApp.tarjeta(context);

    final temp = _climaActual != null
        ? '${(_climaActual!['temperatura_actual'] as num?)?.round() ?? 22}°C'
        : '22°C';
    final viento = _climaActual != null
        ? '${(_climaActual!['velocidad_viento'] as num?)?.round() ?? 5} km/h'
        : '5 km/h';
    final humedad = _climaActual != null
        ? '${(_climaActual!['humedad'] as num?)?.round() ?? 70}%'
        : '70%';
    final lluvia = _climaActual != null
        ? '${(_climaActual!['probabilidad_precipitacion'] as num?)?.round() ?? 10}%'
        : '10%';
    final uv = _climaActual != null
        ? '${(_climaActual!['indice_uv'] as num?)?.round() ?? 0}'
        : '0';
    final descripcion = _climaActual != null
        ? (_climaActual!['descripcion_clima'] ?? context.tr('cielo_claro'))
        : context.tr('cielo_despejado');

    return Scaffold(
      backgroundColor: TemaApp.fondo(context),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Stack(
              children: [
                SizedBox(
                  height: 220,
                  width: double.infinity,
                  child: _buildImagenCabecera(),
                ),
                Container(
                  height: 220,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.5),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  child: IconButton(
                    icon: const Icon(
                      Icons.arrow_back,
                      color: Colors.white,
                      size: 28,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('detalle_dia'),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: colorTexto,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.tituloActividad.replaceAll('\n', ' '),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colorTexto,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _obtenerFechaFormateada(context),
                    style: TextStyle(
                      fontSize: 13,
                      color: colorTextoSecundario,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorTarjeta,
                  borderRadius: BorderRadius.circular(15),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: _buildTarjetaMomento(
                  context,
                  colorTexto,
                  colorTextoSecundario,
                  temp,
                  humedad,
                  uv,
                  descripcion,
                ),
              ),
            ),
            const SizedBox(height: 25),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _seccionPlanIdeal(
                colorTexto,
                colorTextoSecundario,
                colorTarjeta,
                temp,
                humedad,
              ),
            ),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }

  /// "Tu plan ideal para hoy", repartido en varias tarjetas.
  ///
  /// Antes todo vivía en un único recuadro: el lugar, la puntuación, el texto
  /// de la IA, los consejos y el botón. Separarlo deja leer cada cosa por su
  /// cuenta y permite que el bloque de la IA muestre su propia carga sin
  /// bloquear el resto.
  Widget _seccionPlanIdeal(
    Color colorTexto,
    Color colorTextoSecundario,
    Color colorTarjeta,
    String temp,
    String humedad,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('tu_plan_ideal_hoy'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: colorTexto,
          ),
        ),
        const SizedBox(height: 12),
        if (_cargando)
          _planCargando(colorTarjeta, colorTextoSecundario)
        else ...[
          _tarjetaLugarPropuesto(colorTexto, colorTextoSecundario, colorTarjeta),
          const SizedBox(height: 12),
          _tarjetaExplicacion(
              colorTexto, colorTextoSecundario, colorTarjeta, temp, humedad),
          if (_consejosIA.isNotEmpty) ...[
            const SizedBox(height: 12),
            _tarjetaConsejos(colorTexto, colorTextoSecundario, colorTarjeta),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColores.naranjaBoton,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.explore_outlined),
              label: Text(
                context.tr('ver_en_mapa'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
              onPressed: () {
                // Con el lugar conocido, el mapa centra y amplía ese punto
                // en vez de abrirse en toda la región.
                final id = _idLugarMapa ?? widget.idLugar;
                if (id != null && id.isNotEmpty) {
                  NavegacionService.irAMapaConLugar(id, context);
                } else {
                  NavegacionService.irAMapa(context);
                }
              },
            ),
          ),
        ],
      ],
    );
  }

  /// Carga del plan: se dibuja la forma de lo que va a llegar, para que se
  /// vea que el servidor está trabajando y no que la pantalla está vacía.
  Widget _planCargando(Color colorTarjeta, Color colorTextoSecundario) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorTarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorTextoSecundario.withValues(alpha: 0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: AppColores.naranjaBoton,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.tr('consultando_sensores'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colorTextoSecundario,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _lineaFantasma(colorTextoSecundario, 0.62, 20),
          const SizedBox(height: 12),
          _lineaFantasma(colorTextoSecundario, 1, 11),
          const SizedBox(height: 8),
          _lineaFantasma(colorTextoSecundario, 0.9, 11),
          const SizedBox(height: 8),
          _lineaFantasma(colorTextoSecundario, 0.45, 11),
        ],
      ),
    );
  }

  Widget _lineaFantasma(Color color, double fraccion, double alto) {
    return LayoutBuilder(
      builder: (context, c) => Container(
        width: c.maxWidth * fraccion,
        height: alto,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }

  /// Tarjeta 1: el lugar propuesto y su puntuación.
  Widget _tarjetaLugarPropuesto(
    Color colorTexto,
    Color colorTextoSecundario,
    Color colorTarjeta,
  ) {
    final color = _colorScore(_scoreRecomendacion);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorTarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1.6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: AppColores.naranjaBoton.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_awesome,
                  color: AppColores.naranjaBoton,
                  size: 20,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  context.tr('recomendacion_ia_titulo'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colorTextoSecundario,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  _nombreAtractivo ?? widget.tituloActividad,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                    color: colorTexto,
                    height: 1.2,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color),
                ),
                child: Text(
                  '${(_scoreRecomendacion * 100).toStringAsFixed(0)}/100',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          if (_nivelRecomendacion.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              _nivelRecomendacion.toUpperCase(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: color,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Tarjeta 2: por qué lo recomienda.
  Widget _tarjetaExplicacion(
    Color colorTexto,
    Color colorTextoSecundario,
    Color colorTarjeta,
    String temp,
    String humedad,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorTarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorTextoSecundario.withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        _textoRecomendacionIA ??
            '${context.tr('recomendacion_ia_default_1')} $temp '
                '${context.tr('y_humedad_de')} $humedad, '
                '${context.tr('recomendacion_ia_default_2')}',
        style: TextStyle(fontSize: 14, color: colorTexto, height: 1.5),
      ),
    );
  }

  /// Tarjeta 3: los consejos, cada uno en su línea.
  Widget _tarjetaConsejos(
    Color colorTexto,
    Color colorTextoSecundario,
    Color colorTarjeta,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorTarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorTextoSecundario.withValues(alpha: 0.12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('consejos'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: colorTextoSecundario,
            ),
          ),
          const SizedBox(height: 10),
          ..._consejosIA.map(
            (consejo) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.check_circle,
                      size: 16, color: AppColores.naranjaBoton),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      consejo.toString(),
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: colorTexto,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTarjetaMomento(
    BuildContext context,
    Color colorTexto,
    Color colorTextoSecundario,
    String temp,
    String humedad,
    String uv,
    String descripcion,
  ) {
    final horaActual = DateTime.now().hour;
    final esNoche = horaActual < 6 || horaActual >= 18;
    final iconoMomento = esNoche ? Icons.nights_stay : Icons.wb_sunny;
    final tituloMomento = esNoche
        ? context.tr('condicion_nocturna')
        : context.tr('condicion_diurna');
    final descMomento = esNoche
        ? '${context.tr('estado_actual')} $descripcion. ${context.tr('temp_templada')} ($temp, ${context.tr('humedad')} $humedad).'
        : '${context.tr('estado_actual')} $descripcion. ${context.tr('temp_de')} $temp ${context.tr('con_radiacion')} $uv.';

    return Row(
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: AppColores.naranjaBoton.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(iconoMomento, color: AppColores.naranjaBoton, size: 28),
        ),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tituloMomento,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colorTexto,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _cargando ? context.tr('consultando_sensores') : descMomento,
                style: TextStyle(fontSize: 12, color: colorTextoSecundario),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MiniFactor extends StatelessWidget {
  final IconData icono;
  final String valor;
  final String etiqueta;
  final Color colorTexto;
  final Color colorTextoSecundario;

  const _MiniFactor({
    required this.icono,
    required this.valor,
    required this.etiqueta,
    required this.colorTexto,
    required this.colorTextoSecundario,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icono, color: AppColores.naranjaBoton, size: 24),
        const SizedBox(height: 6),
        Text(
          valor,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: colorTexto,
          ),
        ),
        Text(
          etiqueta,
          style: TextStyle(fontSize: 11, color: colorTextoSecundario),
        ),
      ],
    );
  }
}
