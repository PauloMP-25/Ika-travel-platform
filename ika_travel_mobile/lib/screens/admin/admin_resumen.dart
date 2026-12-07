import 'package:flutter/material.dart';

import '../../services/admin_analytics_service.dart';
import '../../services/weather_service.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A1 · Resumen de la experiencia turística.
///
/// Los indicadores, el ranking de destinos y el perfil del visitante salen de
/// `/admin/analytics`; el bloque de clima, de la API meteorológica. Cuando un
/// dato no existe todavía en el backend se dice, en vez de rellenarlo con una
/// cifra inventada: en un panel de gestión un número falso es peor que un
/// hueco.
class AdminResumen extends StatefulWidget {
  const AdminResumen({super.key});

  @override
  State<AdminResumen> createState() => _AdminResumenState();
}

class _AdminResumenState extends State<AdminResumen> {
  final _analitica = AdminAnalyticsService();
  final _clima = WeatherService();

  bool _cargando = true;
  ResumenAdmin? _resumen;
  List<DestinoAdmin> _destinos = const [];
  IncidenciasAdmin? _incidencias;
  List<ParteAdmin> _preferencias = const [];
  List<ParteAdmin> _idiomas = const [];
  List<dynamic> _pronostico = const [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final resultados = await Future.wait([
      _analitica.resumen(),
      _analitica.destinosTop(),
      _analitica.incidencias(),
      _analitica.preferencias(),
      _analitica.idiomas(),
      _clima.obtenerPronostico().catchError((_) => null),
    ]);
    if (!mounted) return;
    setState(() {
      _resumen = resultados[0] as ResumenAdmin?;
      _destinos = resultados[1] as List<DestinoAdmin>;
      _incidencias = resultados[2] as IncidenciasAdmin?;
      _preferencias = resultados[3] as List<ParteAdmin>;
      _idiomas = resultados[4] as List<ParteAdmin>;
      // El pronóstico llega como mapa; los días están en la clave 'dias'.
      final pron = resultados[5];
      final dias = pron is Map ? pron['dias'] : null;
      _pronostico = dias is List ? dias : const [];
      _cargando = false;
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
              titulo: 'Resumen de la experiencia turística',
              bajada: _periodo(),
              acciones: [
                BotonAdminSecundario(
                  texto: 'Últimos 30 días',
                  icono: Icons.calendar_today_outlined,
                  onTap: _avisoPeriodoFijo,
                ),
                BotonAdminSecundario(
                  texto: 'Actualizar',
                  icono: Icons.refresh_rounded,
                  onTap: _cargar,
                ),
              ],
            ),
          ),
          FilaIndicadores(indicadores: _indicadores()),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                _destinosConsultados(),
                const SizedBox(height: TemaAdmin.espacioSeccion),
                _climaSemana(),
                const SizedBox(height: TemaAdmin.espacioSeccion),
                _perfilVisitante(),
                const SizedBox(height: TemaAdmin.espacioSeccion),
                _incidenciasBloque(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _periodo() {
    final r = _resumen;
    if (r == null || r.desde.isEmpty) {
      return 'Datos generados por el aplicativo Ika Smart Travel';
    }
    return 'Datos del aplicativo · ${_fecha(r.desde)} al ${_fecha(r.hasta)}';
  }

  String _fecha(String iso) {
    final p = iso.split('-');
    if (p.length != 3) return iso;
    const meses = [
      'ene', 'feb', 'mar', 'abr', 'may', 'jun',
      'jul', 'ago', 'set', 'oct', 'nov', 'dic',
    ];
    final m = int.tryParse(p[1]) ?? 1;
    return '${int.tryParse(p[2]) ?? p[2]} ${meses[(m - 1).clamp(0, 11)]}';
  }

  List<Widget> _indicadores() {
    final r = _resumen;
    final inc = _incidencias;
    final totalVistas = _destinos.fold<int>(0, (a, d) => a + d.vistas);
    final totalFav = _destinos.fold<int>(0, (a, d) => a + d.favoritos);
    final valoraciones =
        _destinos.where((d) => d.valoracion != null).map((d) => d.valoracion!);
    final media = valoraciones.isEmpty
        ? null
        : valoraciones.reduce((a, b) => a + b) / valoraciones.length;

    return [
      IndicadorAdmin(
        codigo: 'K-01',
        cifra: '${r?.usuariosActivos ?? 0}',
        nombre: 'Usuarios activos',
        meta: 'Meta ≥ 100',
      ),
      IndicadorAdmin(
        codigo: 'K-07',
        cifra: '${r?.traducciones ?? 0}',
        nombre: 'Traducciones pedidas',
      ),
      IndicadorAdmin(
        codigo: 'K-09',
        cifra: '${inc?.total ?? r?.incidencias ?? 0}',
        nombre: 'Incidencias reportadas',
      ),
      IndicadorAdmin(
        codigo: 'K-12',
        cifra: '${((inc?.tasaResolucion ?? 0) * 100).round()} %',
        nombre: 'Incidencias resueltas',
        meta: 'Meta ≥ 70 %',
      ),
      IndicadorAdmin(
        codigo: 'K-05',
        cifra: media == null ? '—' : '${media.toStringAsFixed(1)} / 5',
        nombre: 'Satisfacción general',
        meta: 'Meta ≥ 4,0',
      ),
      IndicadorAdmin(
        codigo: 'K-03',
        cifra: '$totalVistas',
        nombre: 'Consultas al catálogo',
      ),
      IndicadorAdmin(
        codigo: 'K-11',
        cifra: '$totalFav',
        nombre: 'Lugares guardados',
      ),
    ];
  }

  Widget _destinosConsultados() {
    if (_destinos.isEmpty) {
      return const TarjetaAdmin(
        titulo: 'Destinos más consultados y guardados',
        hijo: Text(
          'Todavía no hay consultas registradas en este periodo.',
          style: TemaAdmin.etiqueta,
        ),
      );
    }

    final maximo = _destinos
        .map((d) => d.vistas > d.favoritos ? d.vistas : d.favoritos)
        .fold<int>(1, (a, b) => b > a ? b : a);

    return TarjetaAdmin(
      titulo: 'Destinos más consultados y guardados',
      bajada: 'Consultas en catálogo, mapa e itinerarios',
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _leyenda(TemaAdmin.naranja, 'Consultas'),
              const SizedBox(width: 14),
              _leyenda(TemaAdmin.turquesa, 'Guardados'),
            ],
          ),
          const SizedBox(height: 8),
          ..._destinos.map(
            (d) => BarraComparativa(
              nombre: d.nombre,
              valor: d.vistas,
              valorSecundario: d.favoritos,
              maximo: maximo,
            ),
          ),
        ],
      ),
    );
  }

  Widget _leyenda(Color color, String texto) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(texto, style: TemaAdmin.etiqueta),
        ],
      );

  Widget _climaSemana() {
    if (_pronostico.isEmpty) {
      return const TarjetaAdmin(
        titulo: 'Clima y operación de la semana',
        hijo: Text(
          'No se pudo leer el pronóstico en este momento.',
          style: TemaAdmin.etiqueta,
        ),
      );
    }

    final dias = _pronostico.take(3).toList();
    return TarjetaAdmin(
      titulo: 'Clima y operación de la semana',
      bajada: 'Recomendaciones automáticas para reprogramar antes de cancelar',
      hijo: Column(
        children: [
          ...dias.map(_filaClima),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: BotonAdmin(
              texto: 'Avisar a los turistas con plan guardado',
              icono: Icons.send_rounded,
              color: TemaAdmin.turquesa,
              onTap: _avisoPendienteBackend,
            ),
          ),
        ],
      ),
    );
  }

  Widget _filaClima(dynamic dia) {
    if (dia is! Map) return const SizedBox.shrink();
    final max = (dia['temp_max'] as num?)?.round();
    final min = (dia['temp_min'] as num?)?.round();
    final viento = (dia['wind_speed_max'] as num?)?.round();
    final uv = (dia['uv_index_max'] as num?)?.round();
    final fecha = dia['date']?.toString() ?? '';

    final riesgoViento = (viento ?? 0) >= 25;
    final riesgoUv = (uv ?? 0) >= 10;
    final color = riesgoViento
        ? TemaAdmin.ambar
        : (riesgoUv ? TemaAdmin.rojo : TemaAdmin.verde);
    final fondo = riesgoViento
        ? TemaAdmin.ambarSuave
        : (riesgoUv ? TemaAdmin.rojoSuave : TemaAdmin.verdeSuave);
    final consejo = riesgoViento
        ? 'Viento fuerte: pasar tubulares a la mañana'
        : (riesgoUv ? 'UV extremo: bodegas al mediodía' : 'Operación normal');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            riesgoViento
                ? Icons.air_rounded
                : (riesgoUv ? Icons.wb_sunny_rounded : Icons.cloud_outlined),
            size: 17,
            color: color,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_fecha(fecha)} · ${min ?? '--'}–${max ?? '--'} °C'
                  '${viento != null ? ' · viento $viento km/h' : ''}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(consejo, style: TemaAdmin.etiqueta),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _perfilVisitante() {
    return TarjetaAdmin(
      titulo: 'Perfil del visitante',
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_idiomas.isNotEmpty) ...[
            const Text('Idioma de la interfaz', style: TemaAdmin.etiqueta),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _idiomas
                  .map((i) => DistintivoAdmin.neutro(
                        '${_nombreIdioma(i.etiqueta)} ${i.porcentaje.round()} %',
                      ))
                  .toList(),
            ),
            const Divider(height: 22, color: TemaAdmin.separador),
          ],
          if (_preferencias.isNotEmpty) ...[
            const Text('Intereses declarados', style: TemaAdmin.etiqueta),
            const SizedBox(height: 6),
            ..._preferencias.map(
              (p) => FilaDato(
                etiqueta: _nombreInteres(p.etiqueta),
                valor: '${p.porcentaje.round()} %',
              ),
            ),
          ] else
            const Text(
              'Todavía no hay intereses declarados por los turistas.',
              style: TemaAdmin.etiqueta,
            ),
        ],
      ),
    );
  }

  String _nombreIdioma(String clave) => switch (clave) {
        'es' => 'Español',
        'en' => 'Inglés',
        'ja' => 'Japonés',
        _ => clave,
      };

  String _nombreInteres(String clave) => switch (clave) {
        'aventura_desierto' => 'Aventura en el desierto',
        'naturaleza_marina' => 'Naturaleza marina',
        'vino_pisco' => 'Vino y pisco',
        'cultura' => 'Cultura e historia',
        'sol_playa' => 'Playas y descanso',
        'aventura' => 'Aventura',
        _ => clave.replaceAll('_', ' '),
      };

  Widget _incidenciasBloque() {
    final inc = _incidencias;
    if (inc == null || inc.total == 0) {
      return const TarjetaAdmin(
        titulo: 'Qué hacer con estos datos',
        hijo: Text(
          'No hay incidencias reportadas en el periodo. '
          'Nada que atender por ahora.',
          style: TemaAdmin.etiqueta,
        ),
      );
    }

    return TarjetaAdmin(
      titulo: 'Qué hacer con estos datos',
      bajada: 'Acciones sugeridas a partir de las incidencias del periodo',
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...inc.porEstado.map(
            (e) => FilaDato(
              etiqueta: _nombreEstado(e.etiqueta),
              valor: '${e.cuenta} (${e.porcentaje.round()} %)',
              colorValor: e.etiqueta == 'received'
                  ? TemaAdmin.ambar
                  : TemaAdmin.texto,
            ),
          ),
          const Divider(height: 20, color: TemaAdmin.separador),
          ...inc.porTipo.map(
            (t) => FilaDato(
              etiqueta: _nombreTipo(t.etiqueta),
              valor: '${t.cuenta}',
            ),
          ),
        ],
      ),
    );
  }

  String _nombreEstado(String clave) => switch (clave) {
        'received' => 'Recibidas, sin revisar',
        'in_review' => 'En revisión',
        'resolved' => 'Resueltas',
        'dismissed' => 'Descartadas',
        _ => clave,
      };

  String _nombreTipo(String clave) => switch (clave) {
        'informal_service' => 'Servicio informal',
        'information_error' => 'Información incorrecta',
        'route_obstruction' => 'Vía bloqueada',
        'safety_hazard' => 'Riesgo de seguridad',
        'other' => 'Otros',
        _ => clave,
      };

  void _avisoPeriodoFijo() => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'El backend calcula siempre los últimos 30 días. '
            'Elegir otro periodo está pendiente.',
          ),
        ),
      );

  void _avisoPendienteBackend() => ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('El envío de avisos masivos aún no existe en el backend.'),
        ),
      );
}
