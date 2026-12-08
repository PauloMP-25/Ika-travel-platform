import 'package:flutter/material.dart';

import '../../data/lugares_mock.dart';
import '../../services/lugares_service.dart';
import '../../services/weather_service.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A5 · Clima y operación.
///
/// El pronóstico de 7 días viene de la API meteorológica. La columna
/// "Recomendación" no la inventa la pantalla: se calcula con los mismos
/// umbrales que usa la app del turista (viento ≥ 25 km/h, UV ≥ 10), para que
/// la agencia y el turista no vean consejos distintos para el mismo día.
class AdminClima extends StatefulWidget {
  const AdminClima({super.key});

  @override
  State<AdminClima> createState() => _AdminClimaState();
}

class _AdminClimaState extends State<AdminClima> {
  final _clima = WeatherService();

  bool _cargando = true;
  bool _cargandoPronostico = false;
  List<dynamic> _dias = const [];
  List<String> _destinos = const [];
  int _destino = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final lugares = await LugaresService().obtenerLugares();
    final nombres = lugares.isEmpty
        ? LugaresMock.lugares.map((l) => l.nombre).toList()
        : lugares.map((l) => l.nombre).toList();
    final listaDestinos = nombres.take(6).toList();
    final indiceValido =
        listaDestinos.isEmpty ? 0 : _destino.clamp(0, listaDestinos.length - 1);
    final destinoActual =
        listaDestinos.isEmpty ? null : listaDestinos[indiceValido];

    List<dynamic> dias = const [];
    try {
      final p = await _clima.obtenerPronostico(destino: destinoActual);
      final lista = p?['dias'];
      if (lista is List) dias = lista;
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _dias = dias;
      _destinos = listaDestinos;
      _destino = indiceValido;
      _cargando = false;
    });
  }

  Future<void> _seleccionarDestino(int indice) async {
    if (indice == _destino || indice < 0 || indice >= _destinos.length) return;
    setState(() {
      _destino = indice;
      _cargandoPronostico = true;
    });
    List<dynamic> dias = const [];
    try {
      final p = await _clima.obtenerPronostico(destino: _destinos[indice]);
      final lista = p?['dias'];
      if (lista is List) dias = lista;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      if (dias.isNotEmpty) _dias = dias;
      _cargandoPronostico = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: TemaAdmin.naranja),
      );
    }

    return RefreshIndicator(
      color: TemaAdmin.naranja,
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Padding(
            padding: TemaAdmin.margenPantalla,
            child: CabeceraAdmin(
              titulo: 'Clima y operación',
              bajada: 'Pronóstico por destino y recomendaciones para '
                  'reprogramar antes de cancelar.',
              acciones: [
                BotonAdminSecundario(
                  texto: 'Actualizar',
                  icono: Icons.refresh_rounded,
                  onTap: _cargar,
                ),
              ],
            ),
          ),
          if (_destinos.isNotEmpty) _selectorDestino(),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                _tablaPronostico(),
                const SizedBox(height: TemaAdmin.espacioSeccion),
                _toursAfectados(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _selectorDestino() {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _destinos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, i) {
          final activo = i == _destino;
          return GestureDetector(
            onTap: () => _seleccionarDestino(i),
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
                _destinos[i],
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

  Widget _tablaPronostico() {
    if (_dias.isEmpty) {
      return const TarjetaAdmin(
        titulo: 'Pronóstico de 7 días',
        hijo: Text(
          'No se pudo leer el pronóstico. Revisa la conexión con el servidor.',
          style: TemaAdmin.etiqueta,
        ),
      );
    }

    return TarjetaAdmin(
      titulo: 'Pronóstico de 7 días',
      bajada: _destinos.isEmpty ? null : _destinos[_destino],
      relleno: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      hijo: _cargandoPronostico
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CircularProgressIndicator(color: TemaAdmin.naranja),
              ),
            )
          : Column(
              children: _dias.take(7).map(_filaDia).toList(),
            ),
    );
  }

  Widget _filaDia(dynamic dia) {
    if (dia is! Map) return const SizedBox.shrink();
    final max = (dia['temp_max'] as num?)?.round();
    final min = (dia['temp_min'] as num?)?.round();
    final viento = (dia['wind_speed_max'] as num?)?.round() ?? 0;
    final uv = (dia['uv_index_max'] as num?)?.round() ?? 0;

    final _Aptitud a = _aptitud(viento, uv);

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: TemaAdmin.fondo,
        borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _diaSemana(dia['date']?.toString() ?? ''),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: TemaAdmin.texto,
                  ),
                ),
              ),
              Text(
                '${min ?? '--'}° – ${max ?? '--'}°',
                style: TemaAdmin.dato,
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              _mini(Icons.air_rounded, '$viento km/h',
                  viento >= 25 ? TemaAdmin.rojo : TemaAdmin.textoSuave),
              const SizedBox(width: 14),
              _mini(Icons.wb_sunny_outlined, 'UV $uv',
                  uv >= 10 ? TemaAdmin.rojo : TemaAdmin.textoSuave),
            ],
          ),
          const SizedBox(height: 8),
          DistintivoAdmin(
            texto: a.texto,
            color: a.color,
            fondo: a.fondo,
          ),
        ],
      ),
    );
  }

  Widget _mini(IconData icono, String texto, Color color) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            texto,
            style: TextStyle(
              fontSize: 11.5,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );

  _Aptitud _aptitud(int viento, int uv) {
    if (viento >= 25) {
      return const _Aptitud('Tubulares solo de 8:00 a 11:00',
          TemaAdmin.ambar, TemaAdmin.ambarSuave);
    }
    if (uv >= 10) {
      return const _Aptitud('Bodegas al mediodía, dunas al atardecer',
          TemaAdmin.rojo, TemaAdmin.rojoSuave);
    }
    return const _Aptitud(
        'Operación normal', TemaAdmin.verde, TemaAdmin.verdeSuave);
  }

  String _diaSemana(String iso) {
    final partes = iso.split('-');
    if (partes.length != 3) return iso;
    final fecha = DateTime.tryParse(iso);
    if (fecha == null) return iso;
    const dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
    return '${dias[(fecha.weekday - 1).clamp(0, 6)]} ${fecha.day}';
  }

  Widget _toursAfectados() {
    final conRiesgo = _dias.where((d) {
      if (d is! Map) return false;
      final v = (d['wind_speed_max'] as num?)?.round() ?? 0;
      final u = (d['uv_index_max'] as num?)?.round() ?? 0;
      return v >= 25 || u >= 10;
    }).toList();

    if (conRiesgo.isEmpty) {
      return const TarjetaAdmin(
        titulo: 'Tours afectados',
        hijo: Text(
          'Ningún día de la semana supera los umbrales de viento o UV. '
          'No hace falta reprogramar nada.',
          style: TemaAdmin.etiqueta,
        ),
      );
    }

    return TarjetaAdmin(
      titulo: 'Tours afectados',
      bajada: '${conRiesgo.length} día(s) con condiciones que obligan a '
          'reprogramar',
      hijo: Column(
        children: [
          ...conRiesgo.take(3).map((d) {
            final mapa = d as Map;
            return Container(
              margin: const EdgeInsets.only(bottom: 9),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: TemaAdmin.ambarSuave,
                borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _diaSemana(mapa['date']?.toString() ?? ''),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: TemaAdmin.ambar,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Conviene adelantar los tubulares a la mañana y mover '
                    'las bodegas al mediodía.',
                    style: TemaAdmin.etiqueta,
                  ),
                ],
              ),
            );
          }),
          const AvisoDemostracion(
            queFalta: 'Reprogramar un tour y avisar a los turistas inscritos '
                'necesita que el backend guarde reservas, que todavía no '
                'existen.',
          ),
        ],
      ),
    );
  }
}

class _Aptitud {
  final String texto;
  final Color color;
  final Color fondo;
  const _Aptitud(this.texto, this.color, this.fondo);
}
