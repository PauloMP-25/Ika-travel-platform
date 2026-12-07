import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

/// Lee la analítica del panel de administración.
///
/// Todos los endpoints cuelgan de `/api/v1/admin/analytics` y se protegen con
/// el JWT de un usuario con rol admin DIRCETUR, igual que el listado de
/// reportes. Ninguno lanza excepción: si algo falla devuelven `null` o una
/// lista vacía y la pantalla decide qué enseñar, porque un panel a medias es
/// mejor que un panel en blanco.
class AdminAnalyticsService {
  static final AdminAnalyticsService _instancia = AdminAnalyticsService._();
  factory AdminAnalyticsService() => _instancia;
  AdminAnalyticsService._();

  static const Duration _timeout = Duration(seconds: 12);

  String get _base => '${ApiConfig.baseUrl}/api/v1/admin/analytics';

  Map<String, String>? _cabeceras() {
    final token = AuthService().usuarioActual?.token;
    if (token == null || token.isEmpty || token.startsWith('jwt_offline')) {
      return null;
    }
    return {
      ...ApiConfig.defaultHeaders,
      'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>?> _pedir(String ruta) async {
    final cabeceras = _cabeceras();
    if (cabeceras == null) {
      debugPrint('[AdminAnalytics] Sin sesión de administrador.');
      return null;
    }
    try {
      final res = await http
          .get(Uri.parse('$_base$ruta'), headers: cabeceras)
          .timeout(_timeout);
      if (res.statusCode == 200) {
        final cuerpo = jsonDecode(utf8.decode(res.bodyBytes));
        if (cuerpo is Map<String, dynamic>) return cuerpo;
      }
      debugPrint('[AdminAnalytics] $ruta respondió ${res.statusCode}.');
    } catch (e) {
      debugPrint('[AdminAnalytics] Error en $ruta: $e');
    }
    return null;
  }

  /// Indicadores generales del periodo: usuarios activos, incidencias,
  /// traducciones y tasa de resolución.
  Future<ResumenAdmin?> resumen() async {
    final datos = await _pedir('/summary');
    return datos == null ? null : ResumenAdmin.deJson(datos);
  }

  /// Destinos con más vistas y guardados, para la barra comparativa.
  Future<List<DestinoAdmin>> destinosTop({int limite = 5}) async {
    final datos = await _pedir('/attractions/top?limit=$limite');
    final items = datos?['items'];
    if (items is! List) return const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(DestinoAdmin.deJson)
        .toList();
  }

  /// Incidencias por tipo y estado, y su serie diaria.
  Future<IncidenciasAdmin?> incidencias() async {
    final datos = await _pedir('/incidents');
    return datos == null ? null : IncidenciasAdmin.deJson(datos);
  }

  /// Preferencias declaradas por los turistas registrados.
  Future<List<ParteAdmin>> preferencias() async {
    final datos = await _pedir('/preferences');
    return _partes(datos?['registered_preferences']);
  }

  /// Idiomas de interfaz de los usuarios.
  Future<List<ParteAdmin>> idiomas() async {
    final datos = await _pedir('/languages');
    return _partes(datos?['interface_languages']);
  }

  List<ParteAdmin> _partes(dynamic bruto) {
    if (bruto is! List) return const [];
    return bruto
        .whereType<Map<String, dynamic>>()
        .map(ParteAdmin.deJson)
        .toList();
  }
}

/// Indicadores del panel para un periodo.
class ResumenAdmin {
  final String desde;
  final String hasta;
  final int usuariosActivos;
  final int traducciones;
  final double aciertoCache;
  final int incidencias;
  final double tasaResolucion;

  const ResumenAdmin({
    required this.desde,
    required this.hasta,
    required this.usuariosActivos,
    required this.traducciones,
    required this.aciertoCache,
    required this.incidencias,
    required this.tasaResolucion,
  });

  factory ResumenAdmin.deJson(Map<String, dynamic> json) {
    final periodo = json['period'] as Map<String, dynamic>? ?? const {};
    final k = json['kpis'] as Map<String, dynamic>? ?? const {};
    return ResumenAdmin(
      desde: periodo['date_from']?.toString() ?? '',
      hasta: periodo['date_to']?.toString() ?? '',
      usuariosActivos: (k['active_users'] as num?)?.toInt() ?? 0,
      traducciones: (k['total_translations'] as num?)?.toInt() ?? 0,
      aciertoCache: (k['translation_cache_hit_ratio'] as num?)?.toDouble() ?? 0,
      incidencias: (k['total_incidents'] as num?)?.toInt() ?? 0,
      tasaResolucion: (k['resolution_rate'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// Un destino en el ranking de consultados y guardados.
class DestinoAdmin {
  final String id;
  final String nombre;
  final String distrito;
  final int vistas;
  final int favoritos;
  final int resenas;
  final double? valoracion;

  const DestinoAdmin({
    required this.id,
    required this.nombre,
    required this.distrito,
    required this.vistas,
    required this.favoritos,
    required this.resenas,
    this.valoracion,
  });

  factory DestinoAdmin.deJson(Map<String, dynamic> json) => DestinoAdmin(
        id: json['attraction_id']?.toString() ?? '',
        nombre: json['name']?.toString() ?? 'Sin nombre',
        distrito: json['district']?.toString() ?? '',
        vistas: (json['views'] as num?)?.toInt() ?? 0,
        favoritos: (json['favorites'] as num?)?.toInt() ?? 0,
        resenas: (json['reviews'] as num?)?.toInt() ?? 0,
        valoracion: (json['avg_rating'] as num?)?.toDouble(),
      );
}

/// Reparto de incidencias por tipo y por estado.
class IncidenciasAdmin {
  final int total;
  final List<ParteAdmin> porTipo;
  final List<ParteAdmin> porEstado;
  final double tasaResolucion;
  final double? horasMediaResolucion;

  const IncidenciasAdmin({
    required this.total,
    required this.porTipo,
    required this.porEstado,
    required this.tasaResolucion,
    this.horasMediaResolucion,
  });

  factory IncidenciasAdmin.deJson(Map<String, dynamic> json) {
    List<ParteAdmin> lista(dynamic bruto) => bruto is List
        ? bruto.whereType<Map<String, dynamic>>().map(ParteAdmin.deJson).toList()
        : const <ParteAdmin>[];
    return IncidenciasAdmin(
      total: (json['total'] as num?)?.toInt() ?? 0,
      porTipo: lista(json['by_type']),
      porEstado: lista(json['by_status']),
      tasaResolucion: (json['resolution_rate'] as num?)?.toDouble() ?? 0,
      horasMediaResolucion: (json['avg_resolution_hours'] as num?)?.toDouble(),
    );
  }
}

/// Una porción de un reparto: etiqueta, cuenta y porcentaje.
class ParteAdmin {
  final String etiqueta;
  final int cuenta;
  final double porcentaje;

  const ParteAdmin({
    required this.etiqueta,
    required this.cuenta,
    required this.porcentaje,
  });

  factory ParteAdmin.deJson(Map<String, dynamic> json) => ParteAdmin(
        etiqueta: json['label']?.toString() ?? '',
        cuenta: (json['count'] as num?)?.toInt() ?? 0,
        porcentaje: (json['percentage'] as num?)?.toDouble() ?? 0,
      );
}
