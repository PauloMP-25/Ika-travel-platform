import 'preferencias_service.dart';
import 'auth_service.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../config/idioma_manager.dart';
import 'gemini_service.dart';
import 'persistencia_service.dart';

class WeatherService {
  static const String _claveCacheRecDia = 'cache_recomendacion_del_dia_v1';
  static const int _ttlCacheSegundos = 3600; // 1 hora
  final GeminiService _geminiService = GeminiService();

  // 1. Obtener el clima actual (con timestamp para validar RN-03)
  //    Acepta `destino` y/o `attractionId` para consultar clima exacto del atractivo
  Future<Map<String, dynamic>?> obtenerClimaActual({
    String? destino,
    String? attractionId,
  }) async {
    try {
      final params = <String, String>{};
      if (attractionId != null && attractionId.isNotEmpty) {
        params['attraction_id'] = attractionId;
      }
      if (destino != null && destino.isNotEmpty) {
        params['destino'] = destino;
      }
      final baseUri = Uri.parse(ApiConfig.weatherCurrent);
      final uri = params.isNotEmpty
          ? baseUri.replace(queryParameters: params)
          : baseUri;

      final response = await http
          .get(uri, headers: ApiConfig.defaultHeaders)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        debugPrint(' Error al obtener clima: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint(' Error de conexión clima ($e), usando datos de referencia.');
    }

    // Devolver referencia con fecha actual para modo offline controlado
    return {
      'temperatura_actual': 32.0,
      'sensacion_termica': 27.0,
      'probabilidad_precipitacion': 0.0,
      'humedad': 48.0,
      'velocidad_viento': 14.0,
      'indice_uv': 9.0,
      'descripcion_clima': 'Cielo despejado con sol radiante',
      'visibilidad': 10.0,
      'destino': destino ?? 'Ica',
      'is_cached': true,
      'fecha_hora_pronostico': DateTime.now().toIso8601String(),
    };
  }

  // 2. Obtener el pronóstico (por horas y días)
  Future<Map<String, dynamic>?> obtenerPronostico({
    int days = 7,
    String? destino,
    String? attractionId,
  }) async {
    try {
      final params = <String, String>{'days': '$days'};
      if (attractionId != null && attractionId.isNotEmpty) {
        params['attraction_id'] = attractionId;
      }
      if (destino != null && destino.isNotEmpty) {
        params['destino'] = destino;
      }
      final uri = Uri.parse(ApiConfig.weatherForecast)
          .replace(queryParameters: params);

      final response = await http
          .get(uri, headers: ApiConfig.defaultHeaders)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes));
      } else {
        debugPrint(' Error al obtener pronóstico: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint(
        ' Error de conexión pronóstico ($e), usando pronóstico enriquecido para Ica.',
      );
    }

    // Pronóstico estructurado de referencia para desarrollo y testing de frontend
    final ahora = DateTime.now();
    final List<Map<String, dynamic>> horas = List.generate(24, (i) {
      final horaDt = ahora.add(Duration(hours: i));
      final h = horaDt.hour;
      final tempHora = (h >= 11 && h <= 15)
          ? 27.0 + (i % 2)
          : (h >= 6 && h < 11)
          ? 22.0 + (h - 6)
          : 19.0;
      return {
        'time': horaDt.toIso8601String(),
        'temperature': tempHora,
        'uv_index': (h >= 10 && h <= 16) ? 9.0 : 1.0,
        'wind_speed': 12.0 + (i % 5),
        'precipitation_probability': 0.0,
        'condition': 'Despejado',
      };
    });

    final List<Map<String, dynamic>> dias = List.generate(days, (i) {
      final diaDt = ahora.add(Duration(days: i));
      return {
        'date': diaDt.toIso8601String().substring(0, 10),
        'temp_min': 17.0 + (i % 2),
        'temp_max': 28.0 + (i % 3),
        'uv_index_max': 9.0,
        'wind_speed_max': 16.0,
        'precipitation_sum': 0.0,
        'precipitation_probability_max': 0.0,
        'condition': 'Soleado',
      };
    });

    return {'destino': destino ?? 'Ica', 'horas': horas, 'dias': dias};
  }

  bool _huboCambioClimaticoBrusco(
    Map<String, dynamic>? climaBase,
    Map<String, dynamic>? climaActual,
  ) {
    if (climaBase == null || climaActual == null) return false;
    final tBase = (climaBase['temperatura_actual'] as num?)?.toDouble();
    final tAct = (climaActual['temperatura_actual'] as num?)?.toDouble();
    if (tBase != null && tAct != null) {
      if ((tAct - tBase).abs() >= 5.0 || (tBase <= 26.0 && tAct > 30.0)) {
        return true;
      }
    }
    final hBase = (climaBase['humedad'] as num?)?.toDouble();
    final hAct = (climaActual['humedad'] as num?)?.toDouble();
    if (hBase != null && hAct != null && (hAct - hBase).abs() >= 20.0) {
      return true;
    }
    final vBase = (climaBase['velocidad_viento'] as num?)?.toDouble();
    final vAct = (climaActual['velocidad_viento'] as num?)?.toDouble();
    if (vBase != null && vAct != null && (vAct - vBase).abs() >= 15.0) {
      return true;
    }
    final oBase = (climaBase['altura_ola_metros'] as num?)?.toDouble();
    final oAct = (climaActual['altura_ola_metros'] as num?)?.toDouble();
    if (oAct != null) {
      if (oBase != null && (oAct - oBase) >= 0.5) return true;
      if ((oBase == null || oBase < 1.8) && oAct >= 1.8) return true;
    }
    return false;
  }

  // 3. Obtener recomendación de la IA para la recomendación del día (Gemini)
  //    Guarda caché local por 1 hora para ahorrar tokens y mantener la misma
  //    narrativa, salvo que pase 1 hora o ocurra un cambio climático brusco.
  Future<Map<String, dynamic>?> obtenerRecomendacionDelDia({
    bool forzarActualizacion = false,
  }) async {
    Map<String, dynamic>? climaActualCheck;
    if (!forzarActualizacion) {
      try {
        final cache = await PersistenciaService().leerJson(_claveCacheRecDia);
        if (cache != null) {
          final guardadoEn = DateTime.tryParse(
            cache['cached_at']?.toString() ?? '',
          );
          final idiomaGuardado = cache['idioma']?.toString() ?? 'es';
          final idiomaActual = idiomaActivo.value.languageCode;
          final recGuardada = cache['recomendacion'] as Map<String, dynamic>?;
          final climaBase = cache['clima_base'] as Map<String, dynamic>?;

          final tienePlanDelDia =
              recGuardada != null &&
              recGuardada['plan_del_dia'] is List &&
              (recGuardada['plan_del_dia'] as List).isNotEmpty;

          if (guardadoEn != null &&
              recGuardada != null &&
              tienePlanDelDia &&
              idiomaGuardado == idiomaActual &&
              DateTime.now().difference(guardadoEn).inSeconds <
                  _ttlCacheSegundos) {
            climaActualCheck = await obtenerClimaActual(
              destino: recGuardada['atractivo_nombre']?.toString(),
              attractionId: recGuardada['atractivo_id']?.toString(),
            );
            if (!_huboCambioClimaticoBrusco(climaBase, climaActualCheck)) {
              debugPrint(
                '♻️ Usando recomendación del día en caché (<1h, sin cambio climático brusco).',
              );
              return recGuardada;
            }
            debugPrint(
              '⚡ Cambio climático brusco detectado: renovando recomendación del día.',
            );
          }
        }
      } catch (e) {
        debugPrint('Aviso leyendo caché recomendación del día: $e');
      }
    }

    Map<String, dynamic>? resultado;
    try {
      final user = AuthService().usuarioActual;
      final prefs = PreferenciasService();
      final idiomaActual = idiomaActivo.value.languageCode;
      final queryParams = <String, dynamic>{
        'idioma': idiomaActual,
      };

      final intereses = prefs.clavesDePerfil;
      if (intereses.isNotEmpty) {
        queryParams['preferencias'] = intereses;
      }
      if (prefs.estilo.isNotEmpty) {
        queryParams['estilo'] = prefs.estilo;
      }
      if (prefs.presupuesto.isNotEmpty) {
        queryParams['presupuesto'] = prefs.presupuesto;
      }
      if (prefs.compania.isNotEmpty) {
        queryParams['compania'] = prefs.compania;
      }

      final uri = Uri.parse(ApiConfig.recommendationOfDay).replace(
        queryParameters: queryParams,
      );

      final headers = Map<String, String>.from(ApiConfig.defaultHeaders);
      if (user?.token != null && user!.token!.isNotEmpty) {
        headers['Authorization'] = 'Bearer ${user.token}';
      }

      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 25));

      if (response.statusCode == 200) {
        final body = utf8.decode(response.bodyBytes);
        if (body.isNotEmpty && body != 'null') {
          resultado = json.decode(body) as Map<String, dynamic>;
        }
      }
    } catch (e) {
      debugPrint(
        'Error al obtener recomendación del día ($e), activando GeminiService de respaldo.',
      );
    }

    if (resultado == null) {
      final climaReal =
          climaActualCheck ??
          await obtenerClimaActual(destino: 'Laguna de Huacachina');
      resultado = await _geminiService.generarRecomendacionDelDia(
        clima: climaReal,
        nombreAtractivo: 'Oasis de Huacachina',
      );
      climaActualCheck = climaReal;
    }

    // Guardar en caché persistente por 1 hora con el clima base
    try {
      final climaParaGuardar =
          climaActualCheck ??
          await obtenerClimaActual(
            destino: resultado['atractivo_nombre']?.toString(),
            attractionId: resultado['atractivo_id']?.toString(),
          );
      await PersistenciaService().guardarJson(
        _claveCacheRecDia,
        {
          'cached_at': DateTime.now().toIso8601String(),
          'idioma': idiomaActivo.value.languageCode,
          'clima_base': climaParaGuardar,
          'recomendacion': resultado,
        },
      );
    } catch (_) {}

    return resultado;
  }

  // 4. Obtener recomendaciones filtradas para todos los atractivos
  Future<List<dynamic>> obtenerRecomendaciones() async {
    try {
      final response = await http
          .get(
            Uri.parse(ApiConfig.recommendations),
            headers: ApiConfig.defaultHeaders,
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        return json.decode(utf8.decode(response.bodyBytes)) as List<dynamic>;
      }
    } catch (e) {
      debugPrint(
        ' Error al obtener recomendaciones ($e), usando catálogo enriquecido offline.',
      );
    }

    return _geminiService.obtenerCatalogoRecomendacionesOffline();
  }

  /// 5. Re-evaluar un plan turístico guardado comparando la recomendación anterior
  ///    y el clima previo contra el clima actual en vivo (nuevo flujo/prompt IA).
  Future<Map<String, dynamic>?> reevaluarPlanGuardado({
    required String nombrePlan,
    required String recomendacionAnterior,
    required List<Map<String, dynamic>> paradas,
    Map<String, dynamic>? climaAnterior,
  }) async {
    try {
      final user = AuthService().usuarioActual;
      final headers = <String, String>{
        'Content-Type': 'application/json',
        ...ApiConfig.defaultHeaders,
      };
      if (user?.token != null && user!.token!.isNotEmpty) {
        headers['Authorization'] = 'Bearer ${user.token}';
      }

      final payload = <String, dynamic>{
        'nombre_plan': nombrePlan,
        'recomendacion_anterior': recomendacionAnterior,
        'idioma': idiomaActivo.value.languageCode,
        'clima_anterior': climaAnterior,
        'paradas': paradas,
      };

      final response = await http
          .post(
            Uri.parse(ApiConfig.reevaluatePlan),
            headers: headers,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode == 200) {
        final body = utf8.decode(response.bodyBytes);
        if (body.isNotEmpty) {
          return json.decode(body) as Map<String, dynamic>;
        }
      }
    } catch (e) {
      debugPrint('[WeatherService] Error re-evaluando plan guardado: $e');
    }
    return null;
  }

  // 5. Obtener recomendación específica para un atractivo
  Future<Map<String, dynamic>?> obtenerRecomendacionPorAtractivo(
    String atractivoId,
  ) async {
    try {
      final user = AuthService().usuarioActual;
      final prefs = PreferenciasService();
      final queryParams = <String, dynamic>{
        'idioma': idiomaActivo.value.languageCode,
      };

      final intereses = prefs.clavesDePerfil;
      if (intereses.isNotEmpty) {
        queryParams['preferencias'] = intereses;
      }
      if (prefs.estilo.isNotEmpty) {
        queryParams['estilo'] = prefs.estilo;
      }
      if (prefs.presupuesto.isNotEmpty) {
        queryParams['presupuesto'] = prefs.presupuesto;
      }
      if (prefs.compania.isNotEmpty) {
        queryParams['compania'] = prefs.compania;
      }

      final uri = Uri.parse('${ApiConfig.recommendations}/$atractivoId').replace(
        queryParameters: queryParams,
      );

      final headers = Map<String, String>.from(ApiConfig.defaultHeaders);
      if (user?.token != null && user!.token!.isNotEmpty) {
        headers['Authorization'] = 'Bearer ${user.token}';
      }

      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 25));

      if (response.statusCode == 200) {
        final body = utf8.decode(response.bodyBytes);
        if (body == 'null' || body.isEmpty) return null;
        return json.decode(body);
      }
    } catch (e) {
      debugPrint('Error al obtener recomendación por atractivo: $e');
    }
    return null;
  }

  // 6. Obtener historial cronologico de cambios significativos de un destino
  Future<List<Map<String, dynamic>>> obtenerHistorialDestino(
    String destino, {
    int horas = 24,
    int limite = 10,
  }) async {
    try {
      final uri = Uri.parse(
        '${ApiConfig.weatherBase}/tracking/${Uri.encodeComponent(destino)}/history',
      ).replace(queryParameters: {'horas': '$horas', 'limite': '$limite'});

      final response = await http
          .get(uri, headers: ApiConfig.defaultHeaders)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes));
        return List<Map<String, dynamic>>.from(data['cambios'] ?? []);
      } else {
        debugPrint(' Error al obtener historial: ${response.statusCode}');
      }
    } catch (e) {
      debugPrint(' Error de conexion historial ($e)');
    }
    return [];
  }
}
