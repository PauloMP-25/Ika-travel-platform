import 'package:flutter/material.dart';

import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../config/colores_tema.dart';
import '../config/tema.dart';
import '../config/traducciones_scope.dart';
import '../models/translation_model.dart';
import '../services/translation_service.dart';
import '../services/diccionario_usuario_service.dart';
import '../services/tts_service.dart';

class PantallaTraduccion extends StatefulWidget {
  final TranslationService? translationService;

  /// Cuando es true se muestra como pestaña de la barra inferior (sin botón atrás).
  final bool comoPestana;

  const PantallaTraduccion({
    super.key,
    this.translationService,
    this.comoPestana = false,
  });

  @override
  State<PantallaTraduccion> createState() => _PantallaTraduccionState();
}

class _PantallaTraduccionState extends State<PantallaTraduccion> {
  int _tabIndex = 0;
  late final TranslationService _translationService;

  PhrasebookResponseModel? _phrasebook;
  bool _cargandoFrases = true;
  String _filtroCategoria = '';

  final TextEditingController _textoController = TextEditingController();
  String _sourceLang = 'es';
  String _targetLang = 'en';
  String _traduccionResultado = '';
  OrigenTraduccion _origenTraduccion = OrigenTraduccion.servidor;
  bool _traduccionAproximada = false;
  bool _traduciendo = false;
  String? _errorTraduccion;

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechDisponible = false;
  bool _escuchando = false;

  final List<Map<String, String>> _categorias = [
    {'id': '', 'nombre': 'Todas'},
    {'id': 'saludos', 'nombre': 'Saludos'},
    {'id': 'emergencia', 'nombre': 'Emergencia'},
    {'id': 'transporte', 'nombre': 'Transporte'},
    {'id': 'alimentacion', 'nombre': 'Alimentación'},
    {'id': 'actividades', 'nombre': 'Actividades'},
    {'id': 'orientacion', 'nombre': 'Orientación'},
    {'id': 'salud', 'nombre': 'Salud'},
    {'id': 'servicios_formales', 'nombre': 'Servicios formales'},
  ];

  @override
  void initState() {
    super.initState();
    _translationService = widget.translationService ?? TranslationService();
    _cargarFrases();
    _initSpeech();
  }

  Future<void> _initSpeech() async {
    debugPrint('🎙️ [VOZ] Inicializando SpeechToText...');
    try {
      _speechDisponible = await _speech.initialize(
        onStatus: (status) {
          debugPrint('🎙️ [VOZ] Cambio de estado: $status');
          if (status == 'done' || status == 'notListening') {
            if (mounted) {
              setState(() => _escuchando = false);
              debugPrint('🎙️ [VOZ] Escucha detenida (status: $status)');
            }
          }
        },
        onError: (error) {
          debugPrint('🎙️ [VOZ] ERROR: ${error.errorMsg}');
          if (mounted) {
            setState(() => _escuchando = false);
            // Ignoramos el error de timeout para que no muestre alertas rojas molestas
            if (error.errorMsg != 'error_speech_timeout') {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Error de voz: ${error.errorMsg}'),
                  backgroundColor: Colors.red,
                ),
              );
            }
          }
        },
      );
      debugPrint(
        '🎙️ [VOZ] Inicialización terminada. Disponible: $_speechDisponible',
      );
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('🎙️ [VOZ] Excepción al inicializar: $e');
      _speechDisponible = false;
    }
  }

  Future<void> _toggleEscucha() async {
    debugPrint('🎙️ [VOZ] Botón de micrófono presionado.');

    if (!_speechDisponible) {
      debugPrint('🎙️ [VOZ] No se puede escuchar: _speechDisponible es false.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'El reconocimiento de voz no está disponible en este dispositivo.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_escuchando) {
      debugPrint('🎙️ [VOZ] Deteniendo escucha...');
      await _speech.stop();
      if (mounted) setState(() => _escuchando = false);
      return;
    }

    debugPrint('🎙️ [VOZ] Iniciando escucha...');
    _textoController.clear();
    setState(() {
      _traduccionResultado = ''; // Limpiamos resultado anterior
      _errorTraduccion = null;
    });

    try {
      await _iniciarListen();
      debugPrint('🎙️ [VOZ] Comando listen() enviado.');
      if (mounted) setState(() => _escuchando = true);
    } catch (e) {
      debugPrint('🎙️ [VOZ] Error al intentar escuchar: $e');
      if (mounted) setState(() => _escuchando = false);
    }
  }

  /// Inicia el reconocimiento de voz con el idioma de origen actual.
  /// Separado para poder reiniciarlo en vivo al cambiar de idioma (Corrección N°16).
  Future<void> _iniciarListen() async {
    // es_ES (España) siempre está disponible en Android; en_US para inglés.
    final localeId = _sourceLang == 'es' ? 'es_ES' : 'en_US';
    debugPrint('🎙️ [VOZ] Idioma de dictado configurado: $localeId');
    await _speech.listen(
      onResult: _onSpeechResult,
      localeId: localeId,
      listenFor: const Duration(minutes: 5), // Escucha hasta 5 minutos máximo
      pauseFor: const Duration(seconds: 15), // Silencio antes de cortarse
      partialResults: true,
      cancelOnError: false, // NO cancelar al primer error
      listenMode: stt.ListenMode.dictation, // Modo dictado (más flexible)
    );
  }

  void _onSpeechResult(SpeechRecognitionResult result) {
    final texto = result.recognizedWords;
    debugPrint(
      '🎙️ [VOZ] Resultado recibido: "$texto" | Final: ${result.finalResult}',
    );

    if (texto.isEmpty) return;

    setState(() {
      _textoController.text = texto;
      _textoController.selection = TextSelection.fromPosition(
        TextPosition(offset: texto.length),
      );
    });

    if (result.finalResult) {
      debugPrint('🎙️ [VOZ] Frase finalizada. Deteniendo icono de escucha.');
      setState(() => _escuchando = false);
    }
  }

  Future<void> _cargarFrases() async {
    setState(() => _cargandoFrases = true);
    final data = await _translationService.getPhrases(
      category: _filtroCategoria.isNotEmpty ? _filtroCategoria : null,
    );
    if (mounted) {
      setState(() {
        _phrasebook = data;
        _cargandoFrases = false;
      });
    }
  }

  Future<void> _intercambiarIdiomas() async {
    setState(() {
      final tmp = _sourceLang;
      _sourceLang = _targetLang;
      _targetLang = tmp;
      _errorTraduccion = null;
    });

    // Corrección N°16: si se está dictando, reinicia el reconocimiento de voz
    // en el nuevo idioma de origen al instante (sin tener que soltar el micro).
    if (_escuchando) {
      debugPrint('🎙️ [VOZ] Cambio de idioma en vivo durante el dictado.');
      await _speech.stop();
      await Future.delayed(const Duration(milliseconds: 250));
      if (!mounted) return;
      try {
        await _iniciarListen();
        if (mounted) {
          setState(() => _escuchando = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Dictado cambiado a ${_sourceLang == 'es' ? 'Español' : 'Inglés'}',
              ),
              backgroundColor: AppColores.turquesaOasis,
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        debugPrint('🎙️ [VOZ] Error al reiniciar escucha: $e');
        if (mounted) setState(() => _escuchando = false);
      }
    }

    // Si hay texto escrito, lo traducimos automáticamente al nuevo idioma.
    if (_textoController.text.trim().isNotEmpty) {
      debugPrint('🔄 [IA] Idioma intercambiado. Traduciendo texto existente...');
      _realizarTraduccion();
    }
  }

  Future<void> _realizarTraduccion() async {
    final texto = _textoController.text.trim();
    debugPrint('🤖 [IA] Botón Traducir presionado. Texto a traducir: "$texto"');

    if (texto.isEmpty) {
      debugPrint('🤖 [IA] Abortado: El texto está vacío.');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Por favor, habla o escribe un texto para traducir.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() {
      _traduciendo = true;
      _errorTraduccion = null;
      _traduccionResultado = '';
    });

    debugPrint(
      '🤖 [IA] Llamando a _translationService.translate (Origen: $_sourceLang, Destino: $_targetLang)...',
    );

    try {
      final res = await _translationService.translate(
        text: texto,
        sourceLang: _sourceLang,
        targetLang: _targetLang,
      );

      debugPrint(
        '🤖 [IA] Respuesta exitosa: "${res.translatedText}" | Origen: ${res.origin}',
      );

      if (mounted) {
        setState(() {
          _traduccionResultado = res.translatedText;
          _origenTraduccion = res.origin;
          _traduccionAproximada = res.aproximada;
          _traduciendo = false;
        });
      }
    } catch (e, stacktrace) {
      debugPrint('🤖 [IA] ERROR EN TRADUCCIÓN: $e');
      debugPrint('🤖 [IA] Stacktrace: $stacktrace');

      if (mounted) {
        setState(() {
          _errorTraduccion = context.tr('error_traduccion');
          _traduciendo = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _speech.stop();
    _speech.cancel();
    TtsService().detener();
    _textoController.dispose();
    super.dispose();
  }

  /// Guarda la traducción en "Mis frases".
  ///
  /// Las frases quedan en el servidor y también en el teléfono: el momento en
  /// que más falta hacen es sin cobertura, así que una lista que solo
  /// funcionara con internet no serviría de nada.
  Widget _botonGuardarFrase() {
    return IconButton(
      tooltip: context.tr('guardar_en_mis_frases'),
      visualDensity: VisualDensity.compact,
      onPressed: _traduccionResultado.trim().isEmpty ? null : _guardarFrase,
      icon: const Icon(Icons.bookmark_add_outlined,
          color: AppColores.naranjaBoton, size: 24),
    );
  }

  Future<void> _guardarFrase() async {
    final error = await DiccionarioUsuarioService().guardar(
      original: _textoController.text,
      traducida: _traduccionResultado,
      idiomaOrigen: _sourceLang,
      idiomaDestino: _targetLang,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error == null ? Colors.green.shade700 : Colors.redAccent,
        content: Text(error ?? context.tr('frase_guardada')),
      ),
    );
  }

  Widget _botonVoz({
    required String texto,
    required String idioma,
    required String clave,
    String? tooltip,
    double size = 24,
  }) {
    return ValueListenableBuilder<String?>(
      valueListenable: TtsService().claveHablandoNotifier,
      builder: (_, claveActiva, _) {
        final activo = claveActiva == clave;
        return IconButton(
          tooltip: tooltip ?? (activo ? 'Detener voz' : 'Escuchar pronunciación'),
          visualDensity: VisualDensity.compact,
          onPressed: texto.trim().isEmpty
              ? null
              : () => TtsService().hablar(
                    texto: texto,
                    codigoIdioma: idioma,
                    clave: clave,
                  ),
          icon: Icon(
            activo ? Icons.stop_circle_rounded : Icons.volume_up_rounded,
            color: activo ? Colors.redAccent : AppColores.turquesaOasis,
            size: size,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorFondo = TemaApp.fondo(context);
    final colorTarjeta = TemaApp.tarjeta(context);
    final colorTexto = TemaApp.texto(context);
    final colorTextoSecundario = TemaApp.textoSecundario(context);

    return Scaffold(
      backgroundColor: colorFondo,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  if (!widget.comoPestana)
                    IconButton(
                      icon: Icon(Icons.arrow_back, color: colorTexto, size: 28),
                      onPressed: () => Navigator.pop(context),
                    )
                  else
                    const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.tr('traductor_guia'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colorTexto,
                      ),
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: Container(
                height: 45,
                decoration: BoxDecoration(
                  color: colorTarjeta,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    _buildTabButton(
                      context.tr('frases_oficiales'),
                      0,
                      colorTexto,
                      colorTextoSecundario,
                    ),
                    _buildTabButton(
                      context.tr('traductor_libre'),
                      1,
                      colorTexto,
                      colorTextoSecundario,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _tabIndex == 0
                  ? _buildVistaFrasebook(
                      colorTarjeta,
                      colorTexto,
                      colorTextoSecundario,
                    )
                  : _buildVistaTraductorLibre(
                      colorTarjeta,
                      colorTexto,
                      colorTextoSecundario,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabButton(
    String texto,
    int index,
    Color colorTexto,
    Color colorTextoSecundario,
  ) {
    final bool activo = _tabIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tabIndex = index),
        child: Container(
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: activo ? AppColores.marronOscuro : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text(
              texto,
              style: TextStyle(
                color: activo ? Colors.white : colorTextoSecundario,
                fontWeight: activo ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVistaFrasebook(
    Color colorTarjeta,
    Color colorTexto,
    Color colorTextoSecundario,
  ) {
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _categorias.length,
            itemBuilder: (context, index) {
              final cat = _categorias[index];
              final bool seleccionada = _filtroCategoria == cat['id'];

              String nombreCat = cat['nombre']!;
              if (cat['id'] == '') nombreCat = context.tr('categoria_todas');
              if (cat['id'] == 'saludos') nombreCat = context.tr('cat_saludos');
              if (cat['id'] == 'emergencia')
                nombreCat = context.tr('cat_emergencia');
              if (cat['id'] == 'transporte')
                nombreCat = context.tr('cat_transporte');
              if (cat['id'] == 'alimentacion')
                nombreCat = context.tr('cat_alimentacion');
              if (cat['id'] == 'actividades')
                nombreCat = context.tr('cat_actividades');
              if (cat['id'] == 'orientacion')
                nombreCat = context.tr('cat_orientacion');
              if (cat['id'] == 'salud') nombreCat = context.tr('cat_salud');
              if (cat['id'] == 'servicios_formales')
                nombreCat = context.tr('cat_servicios_formales');

              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(
                  child: ChoiceChip(
                    label: Text(nombreCat),
                    selected: seleccionada,
                    selectedColor: AppColores.naranjaBoton,
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    pressElevation: 0,
                    showCheckmark: false,
                    side: BorderSide(
                      color: seleccionada
                          ? Colors.transparent
                          : colorTextoSecundario.withValues(alpha: 0.3),
                      width: 1,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    labelStyle: TextStyle(
                      color: seleccionada ? Colors.white : colorTexto,
                      fontWeight: seleccionada
                          ? FontWeight.bold
                          : FontWeight.normal,
                      fontSize: 13,
                    ),
                    onSelected: (val) {
                      setState(() {
                        _filtroCategoria = val ? cat['id']! : '';
                      });
                      _cargarFrases();
                    },
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _cargandoFrases
              ? const Center(
                  child: CircularProgressIndicator(
                    color: AppColores.naranjaBoton,
                  ),
                )
              : RefreshIndicator(
                  color: AppColores.naranjaBoton,
                  onRefresh: _cargarFrases,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: _phrasebook?.phrases.length ?? 0,
                    itemBuilder: (context, index) {
                      final item = _phrasebook!.phrases[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colorTarjeta,
                          borderRadius: BorderRadius.circular(15),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 6,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    item.spanish,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                      color: colorTexto,
                                    ),
                                  ),
                                ),
                                _botonVoz(
                                  texto: item.spanish,
                                  idioma: 'es',
                                  clave: 'fb_es_${item.id}',
                                  tooltip: 'Escuchar en español',
                                  size: 20,
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.orange.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    item.category.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: AppColores.naranjaBoton,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.english,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: colorTextoSecundario,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ),
                                _botonVoz(
                                  texto: item.english,
                                  idioma: 'en',
                                  clave: 'fb_en_${item.id}',
                                  tooltip: 'Escuchar en inglés',
                                  size: 20,
                                ),
                              ],
                            ),
                            if (item.phonetic != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '[ ${item.phonetic} ]',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorTextoSecundario,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  /// Insignia que dice de dónde salió la traducción, en palabras que el
  /// usuario entienda (nunca el código interno del servicio).
  Widget _insigniaOrigen() {
    late final String etiqueta;
    late final IconData icono;
    late final Color color;

    switch (_origenTraduccion) {
      case OrigenTraduccion.servidor:
        etiqueta = context.tr('origen_en_linea');
        icono = Icons.cloud_done_rounded;
        color = const Color(0xFF27C06B);
      case OrigenTraduccion.asistenteIA:
        etiqueta = context.tr('origen_asistente');
        icono = Icons.auto_awesome_rounded;
        color = AppColores.turquesaOasis;
      case OrigenTraduccion.sinConexion:
        etiqueta = context.tr('origen_sin_conexion');
        icono = Icons.offline_bolt_rounded;
        color = AppColores.naranjaBoton;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            etiqueta,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  /// Advierte cuando el diccionario local no pudo traducir todas las palabras.
  /// Es importante decirlo: una traducción a medias puede confundir a quien
  /// la enseñe en pantalla a un local.
  Widget _avisoAproximada(Color colorTextoSecundario) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColores.naranjaBoton.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 15,
            color: AppColores.naranjaBoton,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.tr('traduccion_aproximada'),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: colorTextoSecundario,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVistaTraductorLibre(
    Color colorTarjeta,
    Color colorTexto,
    Color colorTextoSecundario,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: colorTarjeta,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Text(
                  _sourceLang == 'es' ? 'Español' : 'Inglés',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: colorTexto,
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.swap_horiz,
                    color: AppColores.naranjaBoton,
                    size: 28,
                  ),
                  onPressed: _intercambiarIdiomas,
                ),
                Text(
                  _targetLang == 'en' ? 'Inglés' : 'Español',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: colorTexto,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          Container(
            decoration: BoxDecoration(
              color: colorTarjeta,
              borderRadius: BorderRadius.circular(16),
              border: _escuchando
                  ? Border.all(color: AppColores.naranjaBoton, width: 2)
                  : null,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              children: [
                TextField(
                  controller: _textoController,
                  maxLines: 4,
                  maxLength: 500,
                  style: TextStyle(color: colorTexto),
                  decoration: InputDecoration(
                    hintText: context.tr('escribe_frase'),
                    hintStyle: TextStyle(color: colorTextoSecundario),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.all(16),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (_escuchando)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            'Escuchando...',
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: AppColores.naranjaBoton,
                            ),
                          ),
                        ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _textoController,
                        builder: (_, val, _) => _botonVoz(
                          texto: val.text,
                          idioma: _sourceLang,
                          clave: 'src_$_sourceLang',
                          tooltip: 'Escuchar texto original',
                          size: 26,
                        ),
                      ),
                      IconButton(
                        tooltip: _escuchando
                            ? 'Detener dictado'
                            : 'Dictar por voz',
                        onPressed: _toggleEscucha,
                        icon: Icon(
                          _escuchando ? Icons.stop_circle : Icons.mic,
                          color: _escuchando
                              ? Colors.red
                              : AppColores.naranjaBoton,
                          size: 28,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColores.naranjaBoton,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _traduciendo ? null : _realizarTraduccion,
            child: _traduciendo
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    context.tr('traducir_ia'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.white,
                    ),
                  ),
          ),
          if (_errorTraduccion != null) ...[
            const SizedBox(height: 12),
            Text(
              _errorTraduccion!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red, fontSize: 13),
            ),
          ],
          if (_traduccionResultado.isNotEmpty) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colorTarjeta,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColores.naranjaBoton.withValues(alpha: 0.4),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('traduccion'),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: colorTextoSecundario,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _insigniaOrigen(),
                      const SizedBox(width: 4),
                      _botonVoz(
                        texto: _traduccionResultado,
                        idioma: _targetLang,
                        clave: 'dst_$_targetLang',
                        tooltip: 'Escuchar traducción',
                        size: 26,
                      ),
                      _botonGuardarFrase(),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _traduccionResultado,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colorTexto,
                    ),
                  ),
                  if (_traduccionAproximada) ...[
                    const SizedBox(height: 12),
                    _avisoAproximada(colorTextoSecundario),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
