import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../config/colores_tema.dart';
import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../models/itinerario_modelo.dart';
import '../services/itinerario_service.dart';
import '../services/weather_service.dart';
import 'pantalla_detalle_dia.dart';
import 'pantalla_planer.dart';

/// Pantalla dedicada para consultar los planes guardados del turista,
/// revisar su recomendación IA, detectar cambios climáticos en vivo,
/// re-evaluar el plan con Gemini y abrirlo directo en el mapa para navegar por GPS.
class PantallaMisPlanes extends StatefulWidget {
  const PantallaMisPlanes({super.key});

  @override
  State<PantallaMisPlanes> createState() => _PantallaMisPlanesState();
}

class _PantallaMisPlanesState extends State<PantallaMisPlanes> {
  final _itinerarioService = ItinerarioService();

  @override
  void initState() {
    super.initState();
    _itinerarioService.cargarPlanesGuardados();
  }

  Future<void> _abrirEnPlanificar(ItinerarioViaje plan) async {
    await _itinerarioService.abrirPlanGuardado(plan);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PantallaPlaner(autoCalcularRuta: !plan.tieneRutas),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorTexto = TemaApp.texto(context);
    final colorTextoSec = TemaApp.textoSecundario(context);
    final colorTarjeta = TemaApp.tarjeta(context);

    return Scaffold(
      backgroundColor: TemaApp.fondo(context),
      appBar: AppBar(
        backgroundColor: TemaApp.fondo(context),
        elevation: 0,
        foregroundColor: colorTexto,
        title: Text(
          'Mis Planes Guardados',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 19,
            color: colorTexto,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Ir al Planificador',
            icon: const Icon(Icons.add_location_alt_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PantallaPlaner()),
              );
            },
          ),
        ],
      ),
      body: ValueListenableBuilder<List<ItinerarioViaje>>(
        valueListenable: _itinerarioService.planesGuardadosNotifier,
        builder: (context, planes, _) {
          if (planes.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColores.naranjaBoton.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.bookmarks_outlined,
                        size: 42,
                        color: AppColores.naranjaBoton,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Aún no tienes planes guardados',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: colorTexto,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Guarda un itinerario desde "Recomendación del Día" o desde el Planificador para revisarlo al día siguiente y verificar si el clima cambió.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: colorTextoSec,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColores.naranjaBoton,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.route_rounded),
                      label: const Text(
                        'Abrir Planificador',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const PantallaPlaner(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            itemCount: planes.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, index) {
              final plan = planes[index];
              final fechaTxt =
                  DateFormat('dd/MM/yyyy • HH:mm').format(plan.fechaCreacion);
              final paradasTxt =
                  plan.destinos.map((d) => d.nombre).join(' → ');

              return Container(
                decoration: BoxDecoration(
                  color: colorTarjeta,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColores.naranjaBoton.withValues(alpha: 0.2),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _PantallaDetallePlanGuardado(
                          planInicial: plan,
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColores.naranjaBoton
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.auto_awesome,
                                color: AppColores.naranjaBoton,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    plan.titulo,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: colorTexto,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$fechaTxt • ${plan.destinos.length} paradas',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colorTextoSec,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Eliminar plan',
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFD32F2F),
                                size: 20,
                              ),
                              onPressed: () =>
                                  _itinerarioService.eliminarPlanGuardado(plan.id),
                            ),
                          ],
                        ),
                        if (paradasTxt.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            paradasTxt,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colorTexto,
                            ),
                          ),
                        ],
                        if (plan.resumenIA != null &&
                            plan.resumenIA!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            plan.resumenIA!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colorTextoSec,
                              height: 1.35,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColores.naranjaBoton,
                                  side: const BorderSide(
                                    color: AppColores.naranjaBoton,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.wb_sunny_outlined,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Revisar / IA',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          _PantallaDetallePlanGuardado(
                                        planInicial: plan,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColores.naranjaBoton,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.map_outlined,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Mapa y GPS',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                onPressed: () => _abrirEnPlanificar(plan),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Detalle completo de un plan guardado con detector de cambios climáticos,
/// re-evaluación con Gemini (nuevo prompt) y botón directo al mapa/GPS.
class _PantallaDetallePlanGuardado extends StatefulWidget {
  final ItinerarioViaje planInicial;

  const _PantallaDetallePlanGuardado({required this.planInicial});

  @override
  State<_PantallaDetallePlanGuardado> createState() =>
      _PantallaDetallePlanGuardadoState();
}

class _PantallaDetallePlanGuardadoState
    extends State<_PantallaDetallePlanGuardado> {
  final _weatherService = WeatherService();
  final _itinerarioService = ItinerarioService();

  late ItinerarioViaje _plan;
  Map<String, dynamic>? _climaVivo;
  bool _cambioClimaticoDetectado = false;
  bool _climaMejoro = false;
  String? _motivoCambioVivo;

  bool _reevaluando = false;
  Map<String, dynamic>? _resultadoReevaluacion;

  @override
  void initState() {
    super.initState();
    _plan = widget.planInicial;
    _verificarClimaActual();
  }

  Future<void> _verificarClimaActual() async {
    try {
      final clima = await _weatherService.obtenerClimaActual();
      if (!mounted || clima == null) return;
      final prev = _plan.climaAlCrear;
      bool cambioCritico = false;
      bool mejoro = false;
      String? motivo;

      final tAct = (clima['temperatura_actual'] as num?)?.toDouble() ?? 0;
      final vAct = (clima['velocidad_viento'] as num?)?.toDouble() ?? 0;
      final uvAct = (clima['indice_uv'] as num?)?.toDouble() ?? 0;

      if (prev != null) {
        final tPrev = (prev['temperatura'] as num?)?.toDouble();
        final vPrev = (prev['viento'] as num?)?.toDouble();
        if (tPrev != null) {
          final empeoroCalor =
              tAct >= 34.0 || (tAct >= 31.0 && (tAct - tPrev) >= 5.0);
          final empeoroFrio = tAct <= 13.0 && (tPrev - tAct) >= 4.0;
          if (empeoroCalor || empeoroFrio) {
            cambioCritico = true;
            motivo =
                'Temperatura crítica: cambió de ${tPrev.round()}°C a ${tAct.round()}°C.';
          } else if (tPrev >= 29.0 &&
              tAct >= 18.0 &&
              tAct <= 28.0 &&
              (tPrev - tAct) >= 4.0) {
            mejoro = true;
            motivo =
                'Bajó de ${tPrev.round()}°C a ${tAct.round()}°C: condiciones aún más cómodas para tu plan.';
          }
        }
        if (!cambioCritico &&
            vPrev != null &&
            (vAct >= 30.0 || (vAct - vPrev) >= 12.0)) {
          cambioCritico = true;
          motivo =
              'El viento aumentó de ${vPrev.round()} a ${vAct.round()} km/h.';
        }
      }
      if (uvAct >= 11 || vAct >= 35 || tAct >= 34.0) {
        cambioCritico = true;
        mejoro = false;
        motivo ??=
            'Condiciones críticas ahora (${tAct.round()}°C, viento ${vAct.round()} km/h, UV ${uvAct.round()}).';
      }

      setState(() {
        _climaVivo = clima;
        _cambioClimaticoDetectado = cambioCritico;
        _climaMejoro = !cambioCritico && mejoro;
        _motivoCambioVivo = motivo;
      });
    } catch (_) {}
  }

  Future<void> _reevaluarConIA() async {
    final esIngles = TraduccionesScope.localeOf(context).languageCode == 'en';
    setState(() => _reevaluando = true);
    try {
      final paradasPayload = _plan.destinos.asMap().entries.map((entry) {
        final idx = entry.key;
        final p = entry.value;
        final horario = p.horarioSugerido ?? '';
        String franja = idx == 0 ? 'manana' : (idx == 1 ? 'tarde' : 'noche');
        final lower = horario.toLowerCase();
        if (lower.contains('mañana') || lower.contains('morning')) {
          franja = 'manana';
        } else if (lower.contains('tarde') || lower.contains('afternoon')) {
          franja = 'tarde';
        } else if (lower.contains('noche') || lower.contains('evening')) {
          franja = 'noche';
        }
        return <String, dynamic>{
          'franja': franja,
          'horario_sugerido': horario,
          'atractivo_id': p.id,
          'atractivo_nombre': p.nombre,
        };
      }).toList();

      final resp = await _weatherService.reevaluarPlanGuardado(
        nombrePlan: _plan.titulo,
        recomendacionAnterior: _plan.resumenIA ?? '',
        paradas: paradasPayload,
        climaAnterior: _plan.climaAlCrear,
      );

      if (!mounted) return;
      if (resp != null) {
        final nuevaNarrativa = resp['narrativa_actualizada']?.toString();
        final nuevoClima = resp['clima_actual_resumen'] is Map
            ? Map<String, dynamic>.from(resp['clima_actual_resumen'] as Map)
            : null;
        final actualizado = await _itinerarioService.actualizarPlanGuardado(
          planId: _plan.id,
          nuevoResumenIA: nuevaNarrativa,
          nuevoClimaBase: nuevoClima,
        );
        setState(() {
          _resultadoReevaluacion = resp;
          if (actualizado != null) _plan = actualizado;
          _cambioClimaticoDetectado = resp['hubo_cambio_climatico'] == true;
          _motivoCambioVivo = resp['resumen_cambio']?.toString();
        });

        // Abrir el módulo "Ver recomendación del día" con la narrativa completa
        // y las paradas re-evaluadas (sustituyendo en la vista cualquier parada con alternativa).
        final paradasEval = (resp['paradas_evaluadas'] as List?)
                ?.whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList() ??
            const <Map<String, dynamic>>[];

        final planDelDia = <Map<String, dynamic>>[];
        for (int i = 0; i < _plan.destinos.length; i++) {
          final p = _plan.destinos[i];
          final ev = i < paradasEval.length ? paradasEval[i] : null;
          final alt = ev?['alternativa_sugerida'] is Map
              ? Map<String, dynamic>.from(ev!['alternativa_sugerida'] as Map)
              : null;
          final usarAlt = ev?['estado'] == 'reemplazar' && alt != null;
          planDelDia.add({
            'franja': ev?['franja']?.toString() ??
                (i == 0 ? 'manana' : (i == 1 ? 'tarde' : 'noche')),
            'horario_sugerido': _normalizarHorarioPorIdioma(
              ev?['horario_sugerido']?.toString() ?? p.horarioSugerido ?? '',
              esIngles,
            ),
            'atractivo_id': usarAlt ? alt['atractivo_id'] : p.id,
            'atractivo_nombre': usarAlt ? alt['atractivo_nombre'] : p.nombre,
            'motivo': usarAlt
                ? (alt['motivo']?.toString() ?? ev?['motivo']?.toString() ?? '')
                : (ev?['motivo']?.toString() ?? p.descripcion),
            'objetos_recomendados':
                (ev?['objetos_actualizados'] as List?) ?? p.objetosRecomendados,
            'latitud': usarAlt ? alt['latitud'] : p.coordenadas.latitude,
            'longitud': usarAlt ? alt['longitud'] : p.coordenadas.longitude,
          });
        }

        final primerNombre = planDelDia.isNotEmpty
            ? (planDelDia.first['atractivo_nombre']?.toString() ?? _plan.titulo)
            : _plan.titulo;
        final estadoGen = resp['estado_general']?.toString() ?? 'optimo';
        final scoreGen = estadoGen == 'optimo'
            ? 0.92
            : (estadoGen == 'ajustar' ? 0.78 : 0.65);
        final nivelGen = estadoGen == 'optimo'
            ? 'excelente'
            : (estadoGen == 'ajustar' ? 'bueno' : 'precaucion');

        final consejos = <String>[];
        if (resp['resumen_cambio'] != null &&
            resp['resumen_cambio'].toString().trim().isNotEmpty) {
          consejos.add(resp['resumen_cambio'].toString().trim());
        }
        for (final ev in paradasEval) {
          final m = ev['motivo']?.toString().trim() ?? '';
          if (m.isNotEmpty) consejos.add(m);
        }

        final recPrecargada = <String, dynamic>{
          'atractivo_nombre': primerNombre,
          'recommendation_text': nuevaNarrativa ?? _plan.resumenIA ?? '',
          'score': scoreGen,
          'nivel': nivelGen,
          'consejos': consejos,
          'plan_del_dia': planDelDia,
        };

        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PantallaDetalleDia(
              tituloActividad: _plan.titulo,
              imagenActividad: '',
              recomendacionPrecargada: recPrecargada,
              climaPrecargado: _climaVivo,
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo conectar con la IA en este momento. Intenta de nuevo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _reevaluando = false);
    }
  }

  Future<void> _aplicarAlternativa(
    int indiceParada,
    Map<String, dynamic> alt,
    List<String> objetosActualizados,
  ) async {
    final paradaAnterior = _plan.destinos[indiceParada];
    final nuevaParada = PuntoItinerario(
      id: alt['atractivo_id']?.toString() ??
          'alt_${DateTime.now().millisecondsSinceEpoch}',
      nombre: alt['atractivo_nombre']?.toString() ?? 'Destino alternativo',
      descripcion: alt['motivo']?.toString() ??
          alt['categoria']?.toString() ??
          'Alternativa recomendada por IA',
      coordenadas: LatLng(
        (alt['latitud'] as num).toDouble(),
        (alt['longitud'] as num).toDouble(),
      ),
      tiempoVisitaMinutos: paradaAnterior.tiempoVisitaMinutos,
      horarioSugerido: paradaAnterior.horarioSugerido,
      objetosRecomendados: objetosActualizados.isNotEmpty
          ? objetosActualizados
          : paradaAnterior.objetosRecomendados,
    );

    final actualizado = await _itinerarioService.actualizarPlanGuardado(
      planId: _plan.id,
      indiceDestino: indiceParada,
      nuevaParada: nuevaParada,
    );
    if (!mounted || actualizado == null) return;
    setState(() {
      _plan = actualizado;
      // Ocultar de inmediato la caja verde y marcar esta parada como actualizada.
      final paradasRaw = _resultadoReevaluacion?['paradas_evaluadas'];
      if (paradasRaw is List && indiceParada < paradasRaw.length) {
        final lista = paradasRaw
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        lista[indiceParada]['estado'] = 'optimo';
        lista[indiceParada]['alternativa_sugerida'] = null;
        lista[indiceParada]['atractivo_nombre'] = nuevaParada.nombre;
        lista[indiceParada]['motivo'] =
            'Destino actualizado a ${nuevaParada.nombre} según recomendación IA.';
        _resultadoReevaluacion = {
          ...?_resultadoReevaluacion,
          'paradas_evaluadas': lista,
        };
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Parada ${indiceParada + 1} actualizada a "${nuevaParada.nombre}".',
        ),
      ),
    );
  }

  String _normalizarHorario(String horario, BuildContext context) {
    final esIngles = TraduccionesScope.localeOf(context).languageCode == 'en';
    return _normalizarHorarioPorIdioma(horario, esIngles);
  }

  String _normalizarHorarioPorIdioma(String horario, bool esIngles) {
    if (esIngles) {
      return horario
          .replaceFirst(RegExp(r'^Mañana\b', caseSensitive: false), 'Morning')
          .replaceFirst(RegExp(r'^Tarde\b', caseSensitive: false), 'Afternoon')
          .replaceFirst(RegExp(r'^Noche\b', caseSensitive: false), 'Evening');
    }
    return horario
        .replaceFirst(RegExp(r'^Morning\b', caseSensitive: false), 'Mañana')
        .replaceFirst(RegExp(r'^Afternoon\b', caseSensitive: false), 'Tarde')
        .replaceFirst(RegExp(r'^Evening\b', caseSensitive: false), 'Noche');
  }

  Future<void> _irAlMapaPlanificar() async {
    await _itinerarioService.abrirPlanGuardado(_plan);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PantallaPlaner(autoCalcularRuta: !_plan.tieneRutas),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorTexto = TemaApp.texto(context);
    final colorTextoSec = TemaApp.textoSecundario(context);
    final colorTarjeta = TemaApp.tarjeta(context);

    final paradasEval = (_resultadoReevaluacion?['paradas_evaluadas'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];

    final estadoGeneral =
        _resultadoReevaluacion?['estado_general']?.toString() ?? '';

    return Scaffold(
      backgroundColor: TemaApp.fondo(context),
      appBar: AppBar(
        backgroundColor: TemaApp.fondo(context),
        elevation: 0,
        foregroundColor: colorTexto,
        title: Text(
          _plan.titulo,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: colorTexto,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Banner de clima en vivo / aviso de cambio
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _cambioClimaticoDetectado || estadoGeneral == 'riesgo'
                      ? const Color(0xFFFFF3E0)
                      : colorTarjeta,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _cambioClimaticoDetectado || estadoGeneral == 'riesgo'
                        ? AppColores.naranjaBoton
                        : const Color(0xFF2E7D32).withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _cambioClimaticoDetectado || estadoGeneral == 'riesgo'
                              ? Icons.warning_amber_rounded
                              : Icons.verified_rounded,
                          color: _cambioClimaticoDetectado ||
                                  estadoGeneral == 'riesgo'
                              ? AppColores.naranjaBoton
                              : const Color(0xFF2E7D32),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _cambioClimaticoDetectado ||
                                    estadoGeneral == 'riesgo'
                                ? 'Alerta climática — conviene re-evaluar con IA'
                                : (_climaMejoro
                                    ? 'El clima mejoró — tu plan sigue óptimo'
                                    : 'Clima actual en Ica verificado'),
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: _cambioClimaticoDetectado ||
                                      estadoGeneral == 'riesgo'
                                  ? AppColores.marronOscuro
                                  : colorTexto,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _motivoCambioVivo ??
                          (_climaVivo != null
                              ? 'Ahora en Ica: ${(_climaVivo!['temperatura_actual'] as num?)?.round() ?? '--'}°C, viento ${(_climaVivo!['velocidad_viento'] as num?)?.round() ?? '--'} km/h, UV ${(_climaVivo!['indice_uv'] as num?)?.round() ?? '--'}.'
                              : 'Puedes consultar a Gemini en cualquier momento para validar tu ruta.'),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: _cambioClimaticoDetectado ||
                                estadoGeneral == 'riesgo'
                            ? AppColores.marronOscuro
                            : colorTextoSec,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Tarjeta de Recomendación IA (guardada o re-evaluada)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colorTarjeta,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColores.naranjaBoton.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.auto_awesome,
                          size: 18,
                          color: AppColores.naranjaBoton,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _resultadoReevaluacion != null
                                ? 'Recomendación IA actualizada'
                                : 'Recomendación IA guardada',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: colorTexto,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      (_plan.resumenIA != null && _plan.resumenIA!.isNotEmpty)
                          ? _plan.resumenIA!
                          : 'Este plan fue armado manualmente. Toca "Re-evaluar plan con IA" para que Gemini analice tus paradas con el clima actual.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: colorTextoSec,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              Text(
                'Paradas del plan (${_plan.destinos.length})',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: colorTexto,
                ),
              ),
              const SizedBox(height: 10),

              ..._plan.destinos.asMap().entries.map((entry) {
                final idx = entry.key;
                final p = entry.value;
                final eval = idx < paradasEval.length ? paradasEval[idx] : null;
                final estadoParada = eval?['estado']?.toString() ?? 'optimo';
                final motivoEval = eval?['motivo']?.toString();
                final alt = eval?['alternativa_sugerida'] is Map
                    ? Map<String, dynamic>.from(
                        eval!['alternativa_sugerida'] as Map,
                      )
                    : null;
                final objetos = (eval?['objetos_actualizados'] as List?)
                        ?.map((e) => e.toString())
                        .toList() ??
                    p.objetosRecomendados;

                final colorBorde = estadoParada == 'reemplazar'
                    ? const Color(0xFFD32F2F)
                    : (estadoParada == 'precaucion'
                        ? AppColores.naranjaBoton
                        : const Color(0xFF1565C0));

                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colorTarjeta,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colorBorde.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (p.horarioSugerido != null &&
                          p.horarioSugerido!.isNotEmpty) ...[
                        Text(
                          _normalizarHorario(p.horarioSugerido!, context),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colorBorde,
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        '${idx + 1}. ${p.nombre}',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: colorTexto,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        motivoEval ?? p.descripcion,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colorTextoSec,
                          height: 1.35,
                        ),
                      ),
                      if (objetos.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: objetos
                              .map(
                                (o) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorBorde.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    o,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: colorTexto,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      if (alt != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2E7D32)
                                .withValues(alpha: 0.09),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF2E7D32)
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Alternativa recomendada: ${alt['atractivo_nombre']}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF2E7D32),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                alt['motivo']?.toString() ?? '',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorTextoSec,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF2E7D32),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Aplicar esta alternativa',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  onPressed: () =>
                                      _aplicarAlternativa(idx, alt, objetos),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }),

              const SizedBox(height: 12),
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
                  icon: const Icon(Icons.map_rounded),
                  label: const Text(
                    'Abrir en mapa / Planificar (GPS)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: _irAlMapaPlanificar,
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColores.naranjaBoton,
                    side: const BorderSide(color: AppColores.naranjaBoton),
                    minimumSize: const Size(double.infinity, 50),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _reevaluando
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColores.naranjaBoton,
                          ),
                        )
                      : const Icon(Icons.auto_awesome, size: 18),
                  label: Text(
                    _reevaluando
                        ? 'Re-evaluando con Gemini...'
                        : 'Re-evaluar plan con IA (clima actual)',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  onPressed: _reevaluando ? null : _reevaluarConIA,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
