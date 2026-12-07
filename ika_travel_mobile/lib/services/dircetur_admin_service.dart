import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

class DirceturAdminService {
  /// Credenciales para los endpoints administrativos del catálogo.
  ///
  /// Van las dos: la clave de servicio y, si hay sesión, el JWT de la cuenta
  /// DIRCETUR. El servidor acepta cualquiera de las dos, y la que de verdad
  /// funciona desde el teléfono es el JWT: la clave que la app lleva escrita
  /// no coincide con la de producción (responde 403), y no se puede poner la
  /// real porque un APK se abre y esa clave da acceso a todo el catálogo.
  Map<String, String> get _cabeceras {
    final token = AuthService().usuarioActual?.token;
    final hayToken =
        token != null && token.isNotEmpty && !token.startsWith('jwt_offline');
    return {
      ...ApiConfig.adminHeaders,
      if (hayToken) 'Authorization': 'Bearer $token',
    };
  }

  // --- ATRACTIVOS ---

  Future<List<dynamic>> listarAtractivos() async {
    final resp = await http.get(
      Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/attractions?page_size=50'),
      headers: ApiConfig.defaultHeaders,
    );
    if (resp.statusCode == 200) {
      final data = jsonDecode(resp.body);
      return data['items'] ?? data ?? [];
    }
    return [];
  }

  Future<bool> crearAtractivo(Map<String, dynamic> data) async {
    final resp = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/admin/attractions'),
      headers: _cabeceras,
      body: jsonEncode(data),
    );
    return resp.statusCode == 201;
  }

  Future<bool> actualizarAtractivo(String id, Map<String, dynamic> data) async {
    final resp = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/admin/attractions/$id'),
      headers: _cabeceras,
      body: jsonEncode(data),
    );
    return resp.statusCode == 200;
  }

  Future<bool> eliminarAtractivo(String id) async {
    final resp = await http.delete(
      Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/admin/attractions/$id'),
      headers: _cabeceras,
    );
    return resp.statusCode == 204;
  }

  /// Categorías del catálogo, con su nombre visible y su `slug`.
  ///
  /// La ficha guarda `category_slugs`, pero a la funcionaria hay que
  /// mostrarle el nombre ("Gastronomía y vino"), no el slug. Esta lista hace
  /// de puente entre ambos.
  Future<List<({String nombre, String slug})>> listarCategorias() async {
    try {
      final resp = await http
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/categories'),
            headers: ApiConfig.defaultHeaders,
          )
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        if (data is List) {
          return data
              .whereType<Map<String, dynamic>>()
              .map((c) => (
                    nombre: c['name']?.toString() ?? '',
                    slug: c['slug']?.toString() ?? '',
                  ))
              .where((c) => c.slug.isNotEmpty)
              .toList();
        }
      }
      debugPrint('[DirceturAdmin] Categorías respondió ${resp.statusCode}.');
    } catch (e) {
      debugPrint('[DirceturAdmin] Error al listar categorías: $e');
    }
    return [];
  }

  // --- AGENCIAS ---

  Future<List<dynamic>> listarAgencias() async {
    final resp = await http.get(
      Uri.parse(ApiConfig.agencies),
      headers: ApiConfig.defaultHeaders,
    );
    if (resp.statusCode == 200) {
      return jsonDecode(resp.body);
    }
    return [];
  }

  Future<bool> crearAgencia(Map<String, dynamic> data) async {
    final resp = await http.post(
      Uri.parse(ApiConfig.adminAgencies),
      headers: _cabeceras,
      body: jsonEncode(data),
    );
    return resp.statusCode == 201;
  }

  Future<bool> actualizarAgencia(String id, Map<String, dynamic> data) async {
    final resp = await http.put(
      Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/admin/agencies/$id'),
      headers: _cabeceras,
      body: jsonEncode(data),
    );
    return resp.statusCode == 200;
  }

  Future<bool> eliminarAgencia(String id) async {
    final resp = await http.delete(
      Uri.parse('${ApiConfig.baseUrl}/api/v1/catalog/admin/agencies/$id'),
      headers: _cabeceras,
    );
    return resp.statusCode == 204;
  }

  /// Marca una agencia como validada en el padrón DIRCETUR (RN-01).
  ///
  /// Es la función propia del rol: la app solo muestra al turista los
  /// prestadores con `is_validated`, así que validar o revocar aquí decide
  /// qué servicios se consideran formales.
  Future<bool> validarAgencia(String id) async {
    try {
      final resp = await http
          .post(Uri.parse(ApiConfig.adminValidateAgency(id)),
              headers: _cabeceras)
          .timeout(const Duration(seconds: 12));
      return resp.statusCode == 200 || resp.statusCode == 204;
    } catch (e) {
      debugPrint('[DirceturAdmin] Error al validar la agencia: $e');
      return false;
    }
  }

  /// Retira la validación de una agencia: deja de aparecer como formal.
  Future<bool> revocarAgencia(String id) async {
    try {
      final resp = await http
          .post(Uri.parse(ApiConfig.adminRevokeAgency(id)),
              headers: _cabeceras)
          .timeout(const Duration(seconds: 12));
      return resp.statusCode == 200 || resp.statusCode == 204;
    } catch (e) {
      debugPrint('[DirceturAdmin] Error al revocar la agencia: $e');
      return false;
    }
  }

  /// Lanza la sincronización con el padrón oficial de DIRCETUR.
  Future<bool> sincronizarPadron() async {
    try {
      final resp = await http
          .post(Uri.parse(ApiConfig.adminSyncDircetur),
              headers: _cabeceras)
          .timeout(const Duration(seconds: 30));
      return resp.statusCode == 200 || resp.statusCode == 202;
    } catch (e) {
      debugPrint('[DirceturAdmin] Error al sincronizar el padrón: $e');
      return false;
    }
  }

  // --- REPORTES DE INCIDENCIA (DIRCETUR) ---

  /// Reportes de informalidad e incidencias enviados por los turistas.
  ///
  /// Este endpoint se protege con el JWT de un usuario con rol admin
  /// (`require_dircetur_admin` en el backend), no con `X-Admin-Key` como el
  /// resto del panel. Si se envía la clave de admin en vez del token, la API
  /// responde 401 y el panel aparece vacío.
  Future<List<dynamic>> listarReportes() async {
    final token = AuthService().usuarioActual?.token;
    if (token == null || token.isEmpty || token.startsWith('jwt_offline')) {
      debugPrint('[DirceturAdmin] Sin sesión válida para listar reportes.');
      return [];
    }

    try {
      final resp = await http
          .get(
            Uri.parse(ApiConfig.adminEmergencyReports),
            headers: {
              ...ApiConfig.defaultHeaders,
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes));
        return data is List ? data : [];
      }
      debugPrint('[DirceturAdmin] El listado de reportes respondió '
          '${resp.statusCode}.');
    } catch (e) {
      debugPrint('[DirceturAdmin] Error al listar reportes: $e');
    }
    return [];
  }

  /// Cambia el estado de un reporte desde el panel (recibido → en revisión →
  /// atendido). Devuelve true si el backend lo aceptó.
  Future<bool> actualizarEstadoReporte(String id, String nuevoEstado) async {
    final token = AuthService().usuarioActual?.token;
    if (token == null || token.isEmpty) return false;

    try {
      final resp = await http
          .patch(
            Uri.parse(ApiConfig.adminEmergencyReportDetail(id)),
            headers: {
              ...ApiConfig.defaultHeaders,
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'status': nuevoEstado}),
          )
          .timeout(const Duration(seconds: 10));
      return resp.statusCode == 200;
    } catch (e) {
      debugPrint('[DirceturAdmin] Error al actualizar el reporte: $e');
      return false;
    }
  }
}
