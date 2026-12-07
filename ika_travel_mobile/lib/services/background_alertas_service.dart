import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

import '../config/api_config.dart';
import '../models/alerta_modelo.dart';
import 'notificaciones_nativas_service.dart';
import 'persistencia_service.dart';

const String _tareaPeriodicaAlertas = 'ika_travel_chequeo_alertas_clima';
const String _nombreUnicoWorker = 'ika_travel_worker_alertas_15m';
const String _claveHuellasBg = 'alertas_bg_huellas_v1';

/// Punto de entrada ejecutado por Android WorkManager incluso con la app cerrada.
@pragma('vm:entry-point')
void callbackDispatcherAlertas() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await NotificacionesNativasService().inicializar();

      final response = await http
          .get(
            Uri.parse(ApiConfig.weatherAlerts),
            headers: ApiConfig.defaultHeaders,
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) return true;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List || decoded.isEmpty) return true;

      final ps = PersistenciaService();
      final registro = await ps.leerJson(_claveHuellasBg) ?? <String, dynamic>{};
      final ahora = DateTime.now();

      for (final raw in decoded) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        if (map['read'] == true) continue;

        final zona = (map['zone'] ?? 'Ica').toString();
        final titulo = (map['code'] ?? 'Alerta climática').toString();
        final mensaje = (map['message'] ?? '').toString();
        if (mensaje.isEmpty) continue;

        final huella =
            '${zona.trim().toLowerCase()}|${titulo.trim().toLowerCase()}|${mensaje.trim().toLowerCase()}';
        final prevStr = registro[huella]?.toString();
        final prevDt = prevStr != null ? DateTime.tryParse(prevStr) : null;
        if (prevDt != null && ahora.difference(prevDt).inMinutes < 60) {
          continue;
        }

        final sev = (map['severity'] ?? 'medium').toString().toLowerCase();
        final nivel = sev == 'high'
            ? NivelRiesgo.alto
            : (sev == 'low' ? NivelRiesgo.informativo : NivelRiesgo.precaucion);

        final alerta = AlertaClima(
          id: (map['id'] ?? huella.hashCode.toString()).toString(),
          titulo: titulo,
          destino: zona,
          actividad: zona,
          fechaHora: ahora,
          nivelRiesgo: nivel,
          motivoCambio: mensaje,
          impactoActividad: mensaje,
          recomendacionesSeguridad: const [
            'Sigue las indicaciones oficiales de DIRCETUR Ica',
          ],
          condicionAnterior: CondicionClima(
            fechaHora: ahora.subtract(const Duration(hours: 1)),
            estadoCielo: 'Previo',
            temperatura: '--',
            indiceUv: '--',
            probabilidadLluvia: '--',
            velocidadViento: '--',
          ),
          condicionActual: CondicionClima(
            fechaHora: ahora,
            estadoCielo: 'Actual',
            temperatura: '--',
            indiceUv: '--',
            probabilidadLluvia: '--',
            velocidadViento: '--',
          ),
          activa: true,
        );

        await NotificacionesNativasService().mostrarAlertaHeadsUp(alerta);
        registro[huella] = ahora.toIso8601String();
        // Notificar solo la alerta prioritaria por ciclo para no saturar
        break;
      }

      // Limpiar huellas de más de 24h
      registro.removeWhere((_, v) {
        final dt = DateTime.tryParse(v.toString());
        return dt == null || ahora.difference(dt).inHours > 24;
      });
      await ps.guardarJson(_claveHuellasBg, registro);
      return true;
    } catch (e) {
      debugPrint('[BackgroundAlertas] Error en chequeo en segundo plano: $e');
      return true;
    }
  });
}

/// Registra el servicio de alertas meteorológicas en segundo plano (Android/iOS).
class BackgroundAlertasService {
  BackgroundAlertasService._();

  static Future<void> inicializarYRegistrar() async {
    if (kIsWeb) return;
    try {
      await Workmanager().initialize(callbackDispatcherAlertas);
      await Workmanager().registerPeriodicTask(
        _nombreUnicoWorker,
        _tareaPeriodicaAlertas,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      debugPrint('[BackgroundAlertas] No se pudo registrar WorkManager: $e');
    }
  }
}
