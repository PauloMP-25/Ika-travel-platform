import '../widgets/notificacion_flotante_alerta.dart';
import 'notificaciones_nativas_service.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/alerta_modelo.dart';

class ConfiguracionNotificaciones {
  bool permisosConcedidos;
  bool pushHabilitado;
  bool alertarViento;
  bool alertarOleaje;
  bool alertarUv;
  bool alertarLluvia;
  String frecuenciaRevision;

  ConfiguracionNotificaciones({
    this.permisosConcedidos = true,
    this.pushHabilitado = true,
    this.alertarViento = true,
    this.alertarOleaje = true,
    this.alertarUv = true,
    this.alertarLluvia = true,
    this.frecuenciaRevision = 'En tiempo real (API/Push)',
  });
}

/// Servicio central de alertas inteligentes.
///
/// Estrategia 100% real:
/// - Alertas activas: `GET /api/v1/weather/alerts`.
/// - Historial: `GET /api/v1/weather/alerts/history`.
/// - Marcar como leída: `PATCH /api/v1/weather/alerts/{id}`.
/// - Alternativas/recomendaciones: `GET /api/v1/weather/recommendations`.
/// - Se refresca automáticamente cada 5 minutos.
class AlertasService {
  static final AlertasService _instancia = AlertasService._interno();
  factory AlertasService() => _instancia;

  AlertasService._interno() {
    _iniciarRefrescoAutomatico();
  }

  final ValueNotifier<List<AlertaClima>> alertasNotifier = ValueNotifier([]);
  final ValueNotifier<List<AlertaClima>> historialNotifier = ValueNotifier([]);
  final ValueNotifier<List<Map<String, dynamic>>> recomendacionesNotifier =
      ValueNotifier([]);

  final ValueNotifier<Set<String>> destinosSeguidosNotifier = ValueNotifier({
    'Huacachina',
    'Paracas',
    'Ica',
  });

  final ValueNotifier<Set<String>> actividadesSeguidasNotifier = ValueNotifier({
    'Sandboarding\nen Huacachina',
    'Paseo en buggy\nen las dunas',
    'Islas Ballestas',
    'Reserva Nacional\nde Paracas',
    'Viñedos y bodegas',
  });

  final ValueNotifier<ConfiguracionNotificaciones> configNotifier =
      ValueNotifier(ConfiguracionNotificaciones());

  Timer? _refrescoTimer;
  bool _cargandoDesdeBackend = false;
  final Set<String> _alertasNotificadas = <String>{};
  bool _marcando = false;
  DateTime? _ultimaActualizacion;
  String? _ultimoError;

  List<AlertaClima> get todasLasAlertas => alertasNotifier.value;
  List<AlertaClima> get alertasActivas => alertasNotifier.value;
  List<AlertaClima> get historialAlertas => historialNotifier.value;
  List<Map<String, dynamic>> get recomendaciones =>
      recomendacionesNotifier.value;

  DateTime? get ultimaActualizacion => _ultimaActualizacion;
  String? get ultimoError => _ultimoError;
  bool get cargando => _cargandoDesdeBackend;
  bool get marcando => _marcando;
  bool get conectadoAlBackend =>
      _ultimaActualizacion != null && _ultimoError == null;

  // ---------------------------------------------------------------
  // Refresco automático
  // ---------------------------------------------------------------

  void _iniciarRefrescoAutomatico() {
    Future.microtask(() async {
      await cargarDesdeBackend();
      await cargarHistorial();
      await cargarRecomendaciones();
    });
    _refrescoTimer?.cancel();
    _refrescoTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      await cargarDesdeBackend();
      await cargarHistorial();
      await cargarRecomendaciones();
    });
  }

  // ---------------------------------------------------------------
  // Alertas activas
  // ---------------------------------------------------------------

  Future<void> cargarDesdeBackend() async {
    if (_cargandoDesdeBackend) return;
    _cargandoDesdeBackend = true;

    try {
      final response = await http
          .get(
            Uri.parse(ApiConfig.weatherAlerts),
            headers: ApiConfig.defaultHeaders,
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        _ultimoError = 'HTTP ${response.statusCode}';
        debugPrint('[AlertasService] Backend respondió ${response.statusCode}');
        return;
      }

      final decoded = json.decode(response.body);
      if (decoded is! List) {
        _ultimoError = 'Formato de respuesta inválido';
        return;
      }

      final alertasBackend = decoded
          .whereType<Map<String, dynamic>>()
          .map(_alertaDesdeBackend)
          .whereType<AlertaClima>()
          .toList();

      alertasNotifier.value = alertasBackend;
      _ultimoError = null;
      _ultimaActualizacion = DateTime.now();

      // Detección proactiva de alertas nuevas en Paracas o destinos seguidos
      _evaluarYNotificarNuevasAlertas(alertasBackend);

      debugPrint(
        '[AlertasService] ${alertasBackend.length} alertas activas cargadas',
      );
    } on TimeoutException {
      _ultimoError = 'Timeout al consultar alertas';
      debugPrint('[AlertasService] Timeout');
    } catch (e) {
      _ultimoError = e.toString();
      debugPrint('[AlertasService] Error al cargar alertas: $e');
    } finally {
      _cargandoDesdeBackend = false;
    }
  }

  // ---------------------------------------------------------------
  // Historial
  // ---------------------------------------------------------------

  Future<void> cargarHistorial() async {
    try {
      final response = await http
          .get(
            Uri.parse(ApiConfig.weatherAlertsHistory),
            headers: ApiConfig.defaultHeaders,
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        debugPrint(
          '[AlertasService] Historial respondió ${response.statusCode}',
        );
        return;
      }

      final decoded = json.decode(response.body);
      if (decoded is! List) return;

      final alertas = decoded
          .whereType<Map<String, dynamic>>()
          .map(_alertaDesdeBackend)
          .whereType<AlertaClima>()
          .toList();

      historialNotifier.value = alertas;
      debugPrint('[AlertasService] ${alertas.length} alertas en historial');
    } catch (e) {
      debugPrint('[AlertasService] Error al cargar historial: $e');
    }
  }

  // ---------------------------------------------------------------
  // Marcar como leída
  // ---------------------------------------------------------------

  Future<bool> marcarComoLeida(String alertaId) async {
    if (_marcando) return false;
    _marcando = true;
    try {
      final response = await http
          .patch(
            Uri.parse(ApiConfig.weatherAlertById(alertaId)),
            headers: {
              ...ApiConfig.defaultHeaders,
              'Content-Type': 'application/json',
            },
            body: json.encode({'read': true}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        debugPrint(
          '[AlertasService] Error al marcar como leída: ${response.statusCode}',
        );
        return false;
      }

      await cargarDesdeBackend();
      await cargarHistorial();
      return true;
    } catch (e) {
      debugPrint('[AlertasService] Error al marcar como leída: $e');
      return false;
    } finally {
      _marcando = false;
    }
  }

  // ---------------------------------------------------------------
  // Recomendaciones (alternativas) desde el backend
  // ---------------------------------------------------------------

  Future<void> cargarRecomendaciones() async {
    try {
      final response = await http
          .get(
            Uri.parse(ApiConfig.recommendations),
            headers: ApiConfig.defaultHeaders,
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode != 200) {
        debugPrint(
          '[AlertasService] Recomendaciones respondió ${response.statusCode}',
        );
        return;
      }

      final decoded = json.decode(response.body);
      if (decoded is! List) return;

      recomendacionesNotifier.value = decoded
          .whereType<Map<String, dynamic>>()
          .toList();

      debugPrint(
        '[AlertasService] ${recomendacionesNotifier.value.length} recomendaciones cargadas',
      );
    } catch (e) {
      debugPrint('[AlertasService] Error al cargar recomendaciones: $e');
    }
  }

  // ---------------------------------------------------------------
  // Parseo del JSON del backend
  // ---------------------------------------------------------------

  AlertaClima? _alertaDesdeBackend(Map<String, dynamic> json) {
    try {
      final id = (json['id'] ?? '').toString();
      if (id.isEmpty) return null;

      final code = (json['code'] ?? '').toString();
      final severity = (json['severity'] ?? 'low').toString();
      final zone = (json['zone'] ?? 'Ica').toString();
      final message = (json['message'] ?? '').toString();
      final read = json['read'] == true;

      final nivelRiesgo = _nivelDesdeSeveridad(severity);
      final (titulo, actividad) = _traducirCodigoAlerta(code);

      final inicio =
          DateTime.tryParse((json['starts_at'] ?? '').toString())?.toLocal() ??
          DateTime.now();

      final condicionPlaceholder = CondicionClima(
        fechaHora: inicio,
        estadoCielo: '--',
        temperatura: '--',
        velocidadViento: '--',
        probabilidadLluvia: '--',
        indiceUv: '--',
        estadoMar: 'No aplica',
      );

      return AlertaClima(
        id: id,
        titulo: titulo,
        destino: zone,
        actividad: actividad,
        fechaHora: inicio,
        nivelRiesgo: nivelRiesgo,
        motivoCambio: message,
        impactoActividad: '',
        condicionAnterior: condicionPlaceholder,
        condicionActual: condicionPlaceholder,
        recomendacionesSeguridad: _recomendacionesPorCodigo(code),
        esMock: false,
        activa: !read,
      );
    } catch (e) {
      debugPrint('[AlertasService] Error al parsear alerta: $e');
      return null;
    }
  }

  NivelRiesgo _nivelDesdeSeveridad(String severity) {
    switch (severity.toLowerCase()) {
      case 'high':
      case 'extreme':
      case 'critical':
        return NivelRiesgo.critico;
      case 'medium':
        return NivelRiesgo.alto;
      case 'low':
        return NivelRiesgo.precaucion;
      default:
        return NivelRiesgo.informativo;
    }
  }

  (String, String) _traducirCodigoAlerta(String code) {
    switch (code) {
      case 'extreme_uv':
        return ('Radiación UV extrema', 'Actividades al aire libre');
      case 'strong_wind':
        return ('Vientos fuertes', 'Paseo en buggy\nen las dunas');
      case 'heavy_rain':
        return ('Lluvia intensa', 'Actividades al aire libre');
      case 'high_waves':
        return ('Oleaje alto', 'Islas Ballestas');
      case 'heat_wave':
        return ('Ola de calor', 'Actividades al aire libre');
      default:
        return ('Alerta climática', 'Actividades turísticas');
    }
  }

  List<String> _recomendacionesPorCodigo(String code) {
    switch (code) {
      case 'extreme_uv':
        return [
          'Usar protector solar SPF 50+ y reaplicar cada 2 horas.',
          'Llevar sombrero de ala ancha y gafas con filtro UV.',
          'Evitar exposición directa entre las 11:00 y las 14:00.',
        ];
      case 'strong_wind':
        return [
          'Asegurar objetos personales y usar gafas antipolvo.',
          'Suspender actividades de altura (sandboarding, parapente).',
          'Consultar con operadores locales antes de salir.',
        ];
      case 'heavy_rain':
        return [
          'Evitar zonas inundables y cauces secos.',
          'Llevar ropa impermeable y calzado antideslizante.',
          'Postergar actividades al aire libre.',
        ];
      case 'high_waves':
        return [
          'Verificar estatus de zarpe con la Capitanía de Puerto.',
          'Usar chaleco salvavidas durante todo el trayecto.',
          'Personas propensas a mareos: tomar medicación previa.',
        ];
      default:
        return [
          'Consultar con operadores locales.',
          'Mantenerse informado del pronóstico.',
        ];
    }
  }

  // ---------------------------------------------------------------
  // API pública
  // ---------------------------------------------------------------

  AlertaClima? obtenerAlertaPorId(String id) {
    try {
      return alertasNotifier.value.firstWhere((a) => a.id == id);
    } catch (_) {
      try {
        return historialNotifier.value.firstWhere((a) => a.id == id);
      } catch (_) {
        return null;
      }
    }
  }

  List<AlertaClima> obtenerAlertasParaUsuario({bool soloActivas = true}) {
    final destinos = destinosSeguidosNotifier.value;
    final actividades = actividadesSeguidasNotifier.value;
    final fuente = soloActivas
        ? alertasNotifier.value
        : historialNotifier.value;

    return fuente.where((alerta) {
      final sigueDestino = destinos.contains(alerta.destino);
      final sigueActividad = actividades.any(
        (act) =>
            act.replaceAll('\n', ' ') == alerta.actividad.replaceAll('\n', ' '),
      );
      return sigueDestino || sigueActividad;
    }).toList();
  }

  void toggleSeguirDestino(String destino) {
    final actual = Set<String>.from(destinosSeguidosNotifier.value);
    if (actual.contains(destino)) {
      actual.remove(destino);
    } else {
      actual.add(destino);
    }
    destinosSeguidosNotifier.value = actual;
  }

  bool estaSiguiendoDestino(String destino) =>
      destinosSeguidosNotifier.value.contains(destino);

  void toggleSeguirActividad(String actividad) {
    final actual = Set<String>.from(actividadesSeguidasNotifier.value);
    final limpia = actividad.replaceAll('\n', ' ');
    final encontrado = actual.any((a) => a.replaceAll('\n', ' ') == limpia);
    if (encontrado) {
      actual.removeWhere((a) => a.replaceAll('\n', ' ') == limpia);
    } else {
      actual.add(actividad);
    }
    actividadesSeguidasNotifier.value = actual;
  }

  bool estaSiguiendoActividad(String actividad) {
    final limpia = actividad.replaceAll('\n', ' ');
    return actividadesSeguidasNotifier.value.any(
      (a) => a.replaceAll('\n', ' ') == limpia,
    );
  }

  void actualizarConfiguracion(ConfiguracionNotificaciones nuevaConfig) {
    configNotifier.value = nuevaConfig;
  }


  // ---------------------------------------------------------------
  // Notificación Flotante In-App (Estilo WhatsApp)
  // ---------------------------------------------------------------

  final Map<String, DateTime> _huellasNotificadas = {};

  String _huellaAlerta(AlertaClima alerta) {
    return '${alerta.destino.trim().toLowerCase()}|'
        '${alerta.titulo.trim().toLowerCase()}|'
        '${alerta.motivoCambio.trim().toLowerCase()}';
  }

  void _evaluarYNotificarNuevasAlertas(List<AlertaClima> alertas) {
    if (!configNotifier.value.pushHabilitado) return;
    final ahora = DateTime.now();

    for (final alerta in alertas) {
      if (!alerta.activa) continue;
      if (_alertasNotificadas.contains(alerta.id)) continue;

      final huella = _huellaAlerta(alerta);
      final ultimaVez = _huellasNotificadas[huella];
      if (ultimaVez != null && ahora.difference(ultimaVez).inMinutes < 30) {
        _alertasNotificadas.add(alerta.id);
        continue;
      }

      // Registrar por ID y por huella de contenido para evitar notificaciones duplicadas
      _alertasNotificadas.add(alerta.id);
      _huellasNotificadas[huella] = ahora;

      final destino = alerta.destino.toLowerCase();
      final esParacas = destino.contains('paracas');
      final sigueDestino = estaSiguiendoDestino(alerta.destino);
      final sigueAct = estaSiguiendoActividad(alerta.actividad);

      // Si es Paracas (alta prioridad) o un destino/actividad seguida, notificar
      if (esParacas || sigueDestino || sigueAct) {
        debugPrint(
          '[AlertasService] 🚨 Disparando notificación flotante para ${alerta.titulo} en ${alerta.destino}',
        );
        NotificacionesNativasService().mostrarAlertaHeadsUp(alerta);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          NotificacionFlotanteAlerta.mostrar(alerta: alerta);
        });
        break; // Mostrar la más prioritaria primero
      }
    }
  }

  /// Permite simular y probar de forma inmediata una alerta de Paracas
  /// mostrando el banner flotante estilo WhatsApp que lleva a PantallaDetalleAlerta.
  void simularAlertaParacas() {
    final alertaPrueba = AlertaClima(
      id: 'alerta-sim-paracas-${DateTime.now().millisecondsSinceEpoch}',
      titulo: 'Vientos Paracas en Reserva Nacional',
      destino: 'Paracas',
      actividad: 'Reserva Nacional\nde Paracas',
      fechaHora: DateTime.now(),
      nivelRiesgo: NivelRiesgo.alto,
      motivoCambio:
          'Ráfagas de viento de hasta 48 km/h en la zona costera. Capitanía de Puerto restringe zarpes a Islas Ballestas.',
      impactoActividad:
          'Se suspenden temporalmente actividades marítimas y se recomienda precaución en senderos desérticos.',
      condicionAnterior: CondicionClima(
        fechaHora: DateTime.now().subtract(const Duration(hours: 2)),
        estadoCielo: 'Despejado',
        temperatura: '24°C',
        velocidadViento: '18 km/h',
        probabilidadLluvia: '0%',
        indiceUv: '8.0',
        estadoMar: 'Calmo',
      ),
      condicionActual: CondicionClima(
        fechaHora: DateTime.now(),
        estadoCielo: 'Ventoso',
        temperatura: '22°C',
        velocidadViento: '48 km/h',
        probabilidadLluvia: '0%',
        indiceUv: '7.5',
        estadoMar: 'Oleaje moderado',
      ),
      recomendacionesSeguridad: [
        'Proteger ojos con gafas cerradas ante tormentas de arena.',
        'No acercarse a bordes de acantilados en la Reserva de Paracas.',
        'Atender disposiciones de guardaparques de SERNANP.',
      ],
      esMock: false,
      activa: true,
    );

    // Agregar temporalmente al notifier para que el detalle la reconozca
    alertasNotifier.value = [alertaPrueba, ...alertasNotifier.value];
    NotificacionesNativasService().mostrarAlertaHeadsUp(alertaPrueba);
    NotificacionFlotanteAlerta.mostrar(alerta: alertaPrueba);
  }

  void dispose() {
    _refrescoTimer?.cancel();
  }
}
