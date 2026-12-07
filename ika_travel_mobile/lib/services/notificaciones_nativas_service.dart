import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../config/navegacion_service.dart';
import '../models/alerta_modelo.dart';
import '../screens/pantalla_detalle_alerta.dart';
import 'alertas_service.dart';

/// Servicio de notificaciones nativas del sistema (Android/iOS) con estilo
/// heads-up (banner superior con sonido y vibración, igual que WhatsApp).
///
/// En Flutter Web es un no-op seguro porque allí opera `NotificacionFlotanteAlerta`.
class NotificacionesNativasService {
  static final NotificacionesNativasService _instancia =
      NotificacionesNativasService._interno();
  factory NotificacionesNativasService() => _instancia;
  NotificacionesNativasService._interno();

  static const String _canalId = 'ika_travel_alertas_heads_up';
  static const String _canalNombre = 'Alertas Climáticas Ika Travel';
  static const String _canalDescripcion =
      'Notificaciones urgentes de viento Paracas, radiación UV y cambios bruscos de clima.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _inicializado = false;

  Future<void> inicializar() async {
    if (kIsWeb || _inicializado) return;
    _inicializado = true;

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: iosInit,
      );

      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (NotificationResponse resp) {
          final alertaId = resp.payload;
          if (alertaId != null && alertaId.isNotEmpty) {
            _abrirDetalleAlerta(alertaId);
          }
        },
      );

      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (androidImpl != null) {
        await androidImpl.requestNotificationsPermission();
        await androidImpl.createNotificationChannel(
          const AndroidNotificationChannel(
            _canalId,
            _canalNombre,
            description: _canalDescripcion,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          ),
        );
      }
    } catch (e) {
      debugPrint('[NotificacionesNativas] Error al inicializar: $e');
    }
  }

  /// Dispara una notificación heads-up (banner superior tipo WhatsApp) en el celular.
  Future<void> mostrarAlertaHeadsUp(AlertaClima alerta) async {
    if (kIsWeb) return;
    await inicializar();

    try {
      final titulo = '${alerta.destino} • ${alerta.titulo}';
      final cuerpo = alerta.motivoCambio.isNotEmpty
          ? alerta.motivoCambio
          : alerta.impactoActividad;

      final androidDetails = AndroidNotificationDetails(
        _canalId,
        _canalNombre,
        channelDescription: _canalDescripcion,
        importance: Importance.max,
        priority: Priority.max,
        ticker: 'Alerta Climática Ika Travel',
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        category: AndroidNotificationCategory.message,
        color: const Color(0xFFD96B27),
        styleInformation: BigTextStyleInformation(
          cuerpo,
          contentTitle: titulo,
          summaryText: 'DIRCETUR Ica • Alerta en tiempo real',
        ),
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      );

      final details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      // ID determinista basado en destino + título + cuerpo para evitar duplicados
      // cuando el backend emite dos alertas con distinto UUID pero el mismo contenido.
      final huella =
          '${alerta.destino.trim().toLowerCase()}|${alerta.titulo.trim().toLowerCase()}|${cuerpo.trim().toLowerCase()}';
      final idNotif = huella.hashCode.abs() % 100000;
      await _plugin.show(
        idNotif,
        titulo,
        cuerpo,
        details,
        payload: alerta.id,
      );
    } catch (e) {
      debugPrint('[NotificacionesNativas] Error mostrando heads-up: $e');
    }
  }

  void _abrirDetalleAlerta(String alertaId) {
    final nav = NavegacionService.navigatorKey.currentState;
    if (nav == null) return;
    final lista = AlertasService().alertasNotifier.value;
    final encontradas = lista.where((a) => a.id == alertaId);
    if (encontradas.isEmpty) return;
    nav.push(
      MaterialPageRoute(
        builder: (_) => PantallaDetalleAlerta(alerta: encontradas.first),
      ),
    );
  }
}
