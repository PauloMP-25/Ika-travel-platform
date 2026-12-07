import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Servicio de síntesis de voz (Text-to-Speech) para el módulo de traducción.
///
/// Selecciona automáticamente un idioma/voz natural acorde al idioma del texto
/// (`es`, `en`, `ja`) y funciona tanto en Android/iOS como en Flutter Web.
class TtsService {
  static final TtsService _instancia = TtsService._interno();
  factory TtsService() => _instancia;
  TtsService._interno();

  final FlutterTts _tts = FlutterTts();
  bool _inicializado = false;
  bool _hablando = false;
  String? _claveActiva;

  final ValueNotifier<String?> claveHablandoNotifier = ValueNotifier<String?>(null);

  bool get estaHablando => _hablando;
  String? get claveActiva => _claveActiva;

  Future<void> _asegurarInicializado() async {
    if (_inicializado) return;
    _inicializado = true;
    try {
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.setSpeechRate(kIsWeb ? 0.95 : 0.48);

      _tts.setStartHandler(() {
        _hablando = true;
      });
      _tts.setCompletionHandler(() {
        _hablando = false;
        _claveActiva = null;
        claveHablandoNotifier.value = null;
      });
      _tts.setCancelHandler(() {
        _hablando = false;
        _claveActiva = null;
        claveHablandoNotifier.value = null;
      });
      _tts.setErrorHandler((msg) {
        debugPrint('[TTS] Error de voz: $msg');
        _hablando = false;
        _claveActiva = null;
        claveHablandoNotifier.value = null;
      });
    } catch (e) {
      debugPrint('[TTS] Error al inicializar FlutterTts: $e');
    }
  }

  /// Resuelve el mejor locale disponible en el dispositivo/navegador para un idioma.
  Future<String> _resolverLocale(String codigoIdioma) async {
    final base = codigoIdioma.trim().toLowerCase();
    final candidatos = switch (base) {
      'es' => ['es-PE', 'es-ES', 'es-MX', 'es-419', 'es-US', 'es'],
      'en' => ['en-US', 'en-GB', 'en-AU', 'en'],
      'ja' => ['ja-JP', 'ja'],
      'fr' => ['fr-FR', 'fr'],
      'pt' => ['pt-BR', 'pt-PT', 'pt'],
      _ => [base, 'es-ES'],
    };

    try {
      final disponiblesRaw = await _tts.getLanguages;
      if (disponiblesRaw is List && disponiblesRaw.isNotEmpty) {
        final disponibles = disponiblesRaw.map((e) => e.toString()).toList();
        for (final cand in candidatos) {
          final exacto = disponibles.where(
            (l) => l.toLowerCase() == cand.toLowerCase(),
          );
          if (exacto.isNotEmpty) return exacto.first;
        }
        final porPrefijo = disponibles.where(
          (l) => l.toLowerCase().startsWith('$base-') || l.toLowerCase() == base,
        );
        if (porPrefijo.isNotEmpty) return porPrefijo.first;
      }
    } catch (e) {
      debugPrint('[TTS] No se pudo consultar lista de idiomas: $e');
    }
    return candidatos.first;
  }

  /// Pronuncia [texto] en el idioma [codigoIdioma] (`es`, `en`, `ja`, etc.).
  /// Si ya se estaba reproduciendo la misma [clave], la detiene (toggle).
  Future<void> hablar({
    required String texto,
    required String codigoIdioma,
    required String clave,
  }) async {
    final limpio = texto.trim();
    if (limpio.isEmpty) return;

    await _asegurarInicializado();

    if (_hablando && _claveActiva == clave) {
      await detener();
      return;
    }

    await detener();

    try {
      final locale = await _resolverLocale(codigoIdioma);
      await _tts.setLanguage(locale);
      await _tts.setSpeechRate(
        kIsWeb
            ? (codigoIdioma == 'ja' ? 0.9 : 0.96)
            : (codigoIdioma == 'ja' ? 0.45 : 0.48),
      );
      _hablando = true;
      _claveActiva = clave;
      claveHablandoNotifier.value = clave;
      await _tts.speak(limpio);
    } catch (e) {
      debugPrint('[TTS] Error al reproducir "$limpio" ($codigoIdioma): $e');
      _hablando = false;
      _claveActiva = null;
      claveHablandoNotifier.value = null;
    }
  }

  Future<void> detener() async {
    try {
      await _tts.stop();
    } catch (_) {}
    _hablando = false;
    _claveActiva = null;
    claveHablandoNotifier.value = null;
  }
}
