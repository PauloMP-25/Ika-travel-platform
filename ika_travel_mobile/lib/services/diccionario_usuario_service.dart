import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'persistencia_service.dart';
import 'auth_service.dart';

/// Una frase que el turista guardó en "Mis frases".
@immutable
class FraseGuardada {
  final String id;
  final String original;
  final String traducida;
  final String idiomaOrigen;
  final String idiomaDestino;

  const FraseGuardada({
    required this.id,
    required this.original,
    required this.traducida,
    required this.idiomaOrigen,
    required this.idiomaDestino,
  });

  factory FraseGuardada.desdeJson(Map<String, dynamic> j) => FraseGuardada(
        id: j['id']?.toString() ?? '',
        original: j['source_text']?.toString() ?? '',
        traducida: j['translated_text']?.toString() ?? '',
        idiomaOrigen: j['source_lang']?.toString() ?? 'es',
        idiomaDestino: j['target_lang']?.toString() ?? 'en',
      );

  Map<String, dynamic> aJson() => {
        'id': id,
        'source_text': original,
        'translated_text': traducida,
        'source_lang': idiomaOrigen,
        'target_lang': idiomaDestino,
      };
}

/// Diccionario personal de frases del turista.
///
/// Las frases viven en el servidor para que se recuperen al reinstalar o al
/// cambiar de teléfono, y además quedan copiadas en el aparato: el momento en
/// que más falta hacen es en las dunas, donde no hay cobertura, así que una
/// lista que solo funcione con internet no serviría de nada.
class DiccionarioUsuarioService {
  static final DiccionarioUsuarioService _instancia =
      DiccionarioUsuarioService._interno();
  factory DiccionarioUsuarioService() => _instancia;
  DiccionarioUsuarioService._interno();

  static const _claveLocal = 'mis_frases';

  final ValueNotifier<List<FraseGuardada>> frases =
      ValueNotifier<List<FraseGuardada>>(const []);

  String? get _token {
    final t = AuthService().usuarioActual?.token;
    if (t == null || t.isEmpty || t.startsWith('jwt_offline')) return null;
    return t;
  }

  Map<String, String> _cabeceras(String token) => {
        ...ApiConfig.defaultHeaders,
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  String get _url => '${ApiConfig.baseUrl}/api/v1/translation/my-phrases';

  /// Carga las frases: primero las del aparato, para que la lista aparezca al
  /// instante, y luego las del servidor si hay sesión y conexión.
  Future<void> cargar() async {
    await _cargarLocal();

    final token = _token;
    if (token == null) return;
    try {
      final resp = await http
          .get(Uri.parse(_url), headers: _cabeceras(token))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final datos = jsonDecode(utf8.decode(resp.bodyBytes));
        if (datos is List) {
          frases.value = datos
              .whereType<Map<String, dynamic>>()
              .map(FraseGuardada.desdeJson)
              .toList();
          await _guardarLocal();
        }
      }
    } catch (e) {
      debugPrint('[MisFrases] No se pudo sincronizar: $e. Uso la copia local.');
    }
  }

  /// Guarda una frase. Devuelve null si fue bien, o el motivo del fallo.
  Future<String?> guardar({
    required String original,
    required String traducida,
    required String idiomaOrigen,
    required String idiomaDestino,
  }) async {
    if (original.trim().isEmpty || traducida.trim().isEmpty) {
      return 'No hay nada que guardar.';
    }

    final token = _token;
    if (token == null) {
      return 'Inicia sesión para guardar tus frases.';
    }

    try {
      final resp = await http
          .post(
            Uri.parse(_url),
            headers: _cabeceras(token),
            body: jsonEncode({
              'source_text': original.trim(),
              'translated_text': traducida.trim(),
              'source_lang': idiomaOrigen,
              'target_lang': idiomaDestino,
            }),
          )
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final j = jsonDecode(utf8.decode(resp.bodyBytes));
        if (j is Map<String, dynamic>) {
          final nueva = FraseGuardada.desdeJson(j);
          // El servidor devuelve la que ya existía si se guarda dos veces, así
          // que se reemplaza por id en vez de añadir una repetida.
          final lista = [...frases.value]..removeWhere((f) => f.id == nueva.id);
          frases.value = [nueva, ...lista];
          await _guardarLocal();
        }
        return null;
      }
      debugPrint('[MisFrases] Guardar respondió ${resp.statusCode}.');
      return 'El servidor no pudo guardar la frase.';
    } catch (e) {
      debugPrint('[MisFrases] Error al guardar: $e');
      return 'Sin conexión con el servidor.';
    }
  }

  Future<bool> borrar(String id) async {
    final token = _token;
    if (token == null) return false;
    try {
      final resp = await http
          .delete(Uri.parse('$_url/$id'), headers: _cabeceras(token))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 204 || resp.statusCode == 404) {
        frases.value = frases.value.where((f) => f.id != id).toList();
        await _guardarLocal();
        return true;
      }
    } catch (e) {
      debugPrint('[MisFrases] Error al borrar: $e');
    }
    return false;
  }

  Future<void> _cargarLocal() async {
    try {
      // `PersistenciaService` guarda mapas, no listas, así que la lista va
      // dentro de una clave. Es el mismo almacén que usa el resto de la app.
      final mapa = await PersistenciaService().leerJson(_claveLocal);
      final datos = mapa?['frases'];
      if (datos is List) {
        frases.value = datos
            .whereType<Map<String, dynamic>>()
            .map(FraseGuardada.desdeJson)
            .toList();
      }
    } catch (e) {
      debugPrint('[MisFrases] Copia local ilegible: $e');
    }
  }

  Future<void> _guardarLocal() async {
    try {
      await PersistenciaService().guardarJson(_claveLocal, {
        'frases': frases.value.map((f) => f.aJson()).toList(),
      });
    } catch (e) {
      debugPrint('[MisFrases] No se pudo guardar la copia local: $e');
    }
  }
}
