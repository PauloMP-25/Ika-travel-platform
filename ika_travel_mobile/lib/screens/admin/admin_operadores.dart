import 'package:flutter/material.dart';

import '../../services/dircetur_admin_service.dart';
import '../../utils/debouncer.dart';
import '../../utils/validadores_form.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// Operadores y prestadores formalizados.
///
/// Es la función propia del rol DIRCETUR: la app del turista solo muestra
/// como formales a los prestadores con `is_validated`, así que validar o
/// revocar aquí decide qué servicios se consideran legales de cara al
/// visitante (RN-01).
class AdminOperadores extends StatefulWidget {
  const AdminOperadores({super.key});

  @override
  State<AdminOperadores> createState() => _AdminOperadoresState();
}

class _AdminOperadoresState extends State<AdminOperadores> {
  final _admin = DirceturAdminService();

  bool _cargando = true;
  List<dynamic> _agencias = const [];
  String _filtro = '';

  /// Texto del buscador. La búsqueda la hace el servidor, no la app: filtrar
  /// en memoria obligaría a traerse el padrón entero en cada tecla.
  final _buscador = TextEditingController();
  final _retardo = Debouncer(milisegundos: 350);
  String _busqueda = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    // Sin esto, el temporizador dispara sobre una pantalla ya cerrada.
    _retardo.cancelar();
    _buscador.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final agencias = await _admin.listarAgenciasAdmin(busqueda: _busqueda);
    if (!mounted) return;
    setState(() {
      _agencias = agencias;
      _cargando = false;
    });
  }

  void _alEscribir(String texto) {
    _retardo.ejecutar(() {
      if (!mounted) return;
      setState(() => _busqueda = texto);
      _cargar();
    });
  }

  List<dynamic> get _filtradas {
    if (_filtro.isEmpty) return _agencias;
    final validadas = _filtro == 'validadas';
    return _agencias.where((a) {
      if (a is! Map) return false;
      return (a['is_validated'] == true) == validadas;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: TemaAdmin.naranja),
      );
    }

    final validadas =
        _agencias.where((a) => a is Map && a['is_validated'] == true).length;
    final lista = _filtradas;

    return RefreshIndicator(
      color: TemaAdmin.naranja,
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Prestadores formalizados',
                  style: TemaAdmin.tituloSeccion,
                ),
                const SizedBox(height: 4),
                Text(
                  '$validadas de ${_agencias.length} validados en el padrón. '
                  'Solo los validados aparecen como formales en la app.',
                  style: TemaAdmin.subtituloPantalla,
                ),
                const SizedBox(height: 12),
                // Buscador contra el servidor, con un respiro de 350 ms
                // para no lanzar una petición por tecla.
                TextField(
                  key: const Key('buscar_prestador'),
                  controller: _buscador,
                  onChanged: _alEscribir,
                  style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Buscar por nombre, RUC o N° de registro',
                    hintStyle: const TextStyle(
                        fontSize: 13, color: TemaAdmin.textoTenue),
                    prefixIcon: const Icon(Icons.search_rounded,
                        size: 19, color: TemaAdmin.textoTenue),
                    suffixIcon: _buscador.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close_rounded, size: 17),
                            color: TemaAdmin.textoTenue,
                            onPressed: () {
                              _buscador.clear();
                              _alEscribir('');
                            },
                          ),
                    filled: true,
                    fillColor: TemaAdmin.fondo,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
                      borderSide: const BorderSide(color: TemaAdmin.borde),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
                      borderSide: const BorderSide(color: TemaAdmin.borde),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: BotonAdmin(
                    texto: 'Registrar prestador',
                    icono: Icons.add_business_outlined,
                    onTap: () => _formularioAgencia(),
                  ),
                ),
              ],
            ),
          ),
          _filtros(),
          const SizedBox(height: 12),
          if (lista.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'No hay prestadores que mostrar. Si esperabas verlos, '
                  'revisa que tu sesión tenga rol de administrador.',
                  textAlign: TextAlign.center,
                  style: TemaAdmin.etiqueta,
                ),
              ),
            )
          else
            ...lista.map(_tarjeta),
        ],
      ),
    );
  }

  Widget _filtros() {
    const opciones = {
      '': 'Todos',
      'validadas': 'Validados',
      'pendientes': 'Sin validar',
    };
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: opciones.entries.map((e) {
          final activo = _filtro == e.key;
          return Padding(
            padding: const EdgeInsets.only(right: 7),
            child: GestureDetector(
              onTap: () => setState(() => _filtro = e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(
                  color: activo ? TemaAdmin.naranja : TemaAdmin.tarjeta,
                  borderRadius: BorderRadius.circular(TemaAdmin.radioChip),
                  border: Border.all(
                    color: activo ? TemaAdmin.naranja : TemaAdmin.borde,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  e.value,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: activo ? FontWeight.w700 : FontWeight.w500,
                    color: activo ? Colors.white : TemaAdmin.texto,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _tarjeta(dynamic bruto) {
    if (bruto is! Map) return const SizedBox.shrink();
    final id = bruto['id']?.toString() ?? '';
    final nombre = bruto['name']?.toString() ?? 'Sin nombre';
    final ruc = bruto['ruc']?.toString() ?? '';
    final validada = bruto['is_validated'] == true;
    final telefono = bruto['contact_phone']?.toString() ?? '';
    final distrito = bruto['address']?.toString() ?? '';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      decoration: TemaAdmin.decoracionTarjeta,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  nombre,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: TemaAdmin.texto,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              validada
                  ? DistintivoAdmin.exito('Validado')
                  : DistintivoAdmin.aviso('Sin validar'),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (ruc.isNotEmpty)
                DistintivoAdmin.neutro('RUC $ruc',
                    icono: Icons.badge_outlined),
              if (distrito.isNotEmpty)
                DistintivoAdmin.neutro(distrito,
                    icono: Icons.place_outlined),
              if (telefono.isNotEmpty)
                DistintivoAdmin.neutro(telefono,
                    icono: Icons.phone_outlined),
            ],
          ),
          const SizedBox(height: 11),
          SizedBox(
            width: double.infinity,
            child: validada
                ? BotonAdminSecundario(
                    texto: 'Revocar validación',
                    icono: Icons.block_rounded,
                    onTap: () => _cambiar(id, nombre, validar: false),
                  )
                : BotonAdmin(
                    texto: 'Validar en el padrón',
                    icono: Icons.verified_outlined,
                    color: TemaAdmin.verde,
                    onTap: () => _cambiar(id, nombre, validar: true),
                  ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: BotonAdminSecundario(
                  texto: 'Editar datos',
                  icono: Icons.edit_outlined,
                  onTap: () => _formularioAgencia(agencia: bruto),
                ),
              ),
              const SizedBox(width: 8),
              // Eliminar no lleva el ancho completo: la acción habitual es
              // revocar, que no pierde el historial del prestador.
              InkWell(
                onTap: () => _eliminar(id, nombre),
                borderRadius: BorderRadius.circular(TemaAdmin.radio - 3),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 13, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: TemaAdmin.rojo),
                    borderRadius:
                        BorderRadius.circular(TemaAdmin.radio - 3),
                  ),
                  child: const Icon(Icons.delete_outline_rounded,
                      size: 17, color: TemaAdmin.rojo),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _cambiar(String id, String nombre,
      {required bool validar}) async {
    if (id.isEmpty) return;

    // Revocar deja de mostrar al prestador como formal en la app del
    // turista, así que se confirma antes.
    if (!validar) {
      final seguro = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Revocar validación'),
          content: Text(
            '«$nombre» dejará de aparecer como prestador formal en la app '
            'del turista. ¿Continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(foregroundColor: TemaAdmin.rojo),
              child: const Text('Revocar'),
            ),
          ],
        ),
      );
      if (seguro != true) return;
    }

    // Validar exige el número con el que el prestador figura en el padrón
    // oficial: es el dato que respalda la decisión, y el backend lo rechaza
    // si falta. Revocar no lo necesita.
    String? registro;
    if (validar) {
      registro = await _pedirNumeroDeRegistro();
      if (registro == null) return;
    }

    final ok = validar
        ? await _admin.validarAgencia(id, registro!)
        : await _admin.revocarAgencia(id);
    if (!mounted) return;
    _avisar(
      ok
          ? (validar ? 'Prestador validado.' : 'Validación revocada.')
          : 'El servidor rechazó el cambio. Revisa que tu sesión siga activa.',
      error: !ok,
    );
    if (ok) _cargar();
  }

  /// Alta o edición de un prestador.
  ///
  /// `agencia` nula es un alta. El RUC solo se pide al crear: el backend no
  /// lo deja cambiar después, y mostrar un campo que no se puede guardar
  /// engaña a quien lo rellena.
  Future<void> _formularioAgencia({Map? agencia}) async {
    final esAlta = agencia == null;
    final nombre = TextEditingController(
        text: agencia?['name']?.toString() ?? '');
    final ruc = TextEditingController(text: agencia?['ruc']?.toString() ?? '');
    final telefono = TextEditingController(
        text: agencia?['contact_phone']?.toString() ?? '');
    final correo = TextEditingController(
        text: agencia?['contact_email']?.toString() ?? '');
    final direccion = TextEditingController(
        text: agencia?['address']?.toString() ?? '');
    final horario = TextEditingController(
        text: agencia?['business_hours']?.toString() ?? '');
    final facebook = TextEditingController(
        text: agencia?['facebook_url']?.toString() ?? '');
    final tiktok = TextEditingController(
        text: agencia?['tiktok_url']?.toString() ?? '');
    final registro = TextEditingController(
        text: agencia?['dircetur_registry_number']?.toString() ?? '');
    // Sin coordenadas la agencia no sale en el mapa del turista, que es
    // justo donde la va a buscar quien esté de pie en la calle.
    final latitud = TextEditingController(
        text: agencia?['latitude']?.toString() ?? '');
    final longitud = TextEditingController(
        text: agencia?['longitude']?.toString() ?? '');

    void soltar() {
      for (final c in [
        nombre, ruc, telefono, correo, direccion,
        horario, facebook, tiktok, registro, latitud, longitud,
      ]) {
        c.dispose();
      }
    }

    final guardar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaAdmin.tarjeta,
        title: Text(
          esAlta ? 'Registrar prestador' : 'Editar prestador',
          style: const TextStyle(fontSize: 15, color: TemaAdmin.texto),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _campoDialogo('Nombre comercial', nombre),
                if (esAlta)
                  _campoDialogo('RUC (11 dígitos)', ruc,
                      teclado: TextInputType.number),
                _campoDialogo('Teléfono de contacto', telefono,
                    teclado: TextInputType.phone),
                _campoDialogo('Correo de contacto', correo,
                    teclado: TextInputType.emailAddress),
                _campoDialogo('Dirección', direccion),
                _campoDialogo('Horario de atención', horario,
                    ayuda: 'Ej. Lun a Sáb, 9:00 a 18:00'),
                _campoDialogo('Facebook', facebook,
                    teclado: TextInputType.url),
                _campoDialogo('TikTok', tiktok, teclado: TextInputType.url),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _campoDialogo('Latitud', latitud,
                          teclado: const TextInputType.numberWithOptions(
                              decimal: true, signed: true)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _campoDialogo('Longitud', longitud,
                          teclado: const TextInputType.numberWithOptions(
                              decimal: true, signed: true)),
                    ),
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 11),
                  child: Text(
                    'Sin coordenadas el prestador no aparece en el mapa.',
                    style: TextStyle(
                        fontSize: 10.5, color: TemaAdmin.textoTenue),
                  ),
                ),
                _campoDialogo(
                  'N° de registro DIRCETUR',
                  registro,
                  ayuda: 'Si lo escribes, el prestador queda validado al '
                      'guardar.',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(esAlta ? 'Registrar' : 'Guardar'),
          ),
        ],
      ),
    );

    if (guardar != true) {
      soltar();
      return;
    }

    // Las mismas reglas que aplica el servidor. Si la app validara distinto,
    // la persona rellenaría el formulario y lo perdería al guardar.
    final fallo = ValidadoresForm.nombreComercial(nombre.text) ??
        (esAlta ? ValidadoresForm.ruc(ruc.text) : null) ??
        ValidadoresForm.correo(correo.text) ??
        ValidadoresForm.telefono(telefono.text) ??
        ValidadoresForm.latitud(latitud.text) ??
        ValidadoresForm.longitud(longitud.text);
    if (fallo != null) {
      _avisar(fallo, error: true);
      soltar();
      return;
    }

    // Solo se mandan los campos con contenido: una cadena vacía borraría el
    // dato que ya hubiera guardado, y el correo vacío además no pasa la
    // validación de formato del servidor.
    String? oNulo(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();

    final datos = <String, dynamic>{
      'name': nombre.text.trim(),
      if (esAlta) 'ruc': ruc.text.trim(),
      if (oNulo(telefono) != null) 'contact_phone': oNulo(telefono),
      if (oNulo(correo) != null) 'contact_email': oNulo(correo),
      if (oNulo(direccion) != null) 'address': oNulo(direccion),
      if (oNulo(horario) != null) 'business_hours': oNulo(horario),
      if (oNulo(facebook) != null) 'facebook_url': oNulo(facebook),
      if (oNulo(tiktok) != null) 'tiktok_url': oNulo(tiktok),
      if (oNulo(latitud) != null)
        'latitude': double.tryParse(latitud.text.trim().replaceAll(',', '.')),
      if (oNulo(longitud) != null)
        'longitude': double.tryParse(longitud.text.trim().replaceAll(',', '.')),
    };
    final numeroRegistro = oNulo(registro);
    final id = agencia?['id']?.toString() ?? '';
    soltar();

    final error = esAlta
        ? await _admin.crearAgencia(datos,
            dirceturRegistryNumber: numeroRegistro)
        : await _admin.actualizarAgencia(id, datos,
            dirceturRegistryNumber: numeroRegistro);

    if (!mounted) return;
    _avisar(
      error ?? (esAlta ? 'Prestador registrado.' : 'Datos actualizados.'),
      error: error != null,
    );
    if (error == null) _cargar();
  }

  Widget _campoDialogo(
    String etiqueta,
    TextEditingController controlador, {
    TextInputType? teclado,
    String? ayuda,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: TemaAdmin.etiqueta),
          const SizedBox(height: 4),
          TextField(
            controller: controlador,
            keyboardType: teclado,
            style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
            decoration: const InputDecoration(isDense: true),
          ),
          if (ayuda != null) ...[
            const SizedBox(height: 3),
            Text(ayuda,
                style: const TextStyle(
                    fontSize: 10.5, color: TemaAdmin.textoTenue)),
          ],
        ],
      ),
    );
  }

  /// Baja definitiva de un prestador. Lo habitual es revocar, que conserva el
  /// historial; eliminar se deja para registros creados por error.
  Future<void> _eliminar(String id, String nombre) async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaAdmin.tarjeta,
        title: const Text('Eliminar prestador',
            style: TextStyle(fontSize: 15, color: TemaAdmin.texto)),
        content: Text(
          '"$nombre" se borrará del padrón con todos sus datos. Si solo '
          'quieres que deje de figurar como formal, usa "Revocar validación".',
          style: const TextStyle(fontSize: 12.5, color: TemaAdmin.textoTenue),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: TemaAdmin.rojo),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (seguro != true) return;

    final ok = await _admin.eliminarAgencia(id);
    if (!mounted) return;
    _avisar(
      ok ? 'Prestador eliminado.' : 'El servidor rechazó la eliminación.',
      error: !ok,
    );
    if (ok) _cargar();
  }

  /// Pide el número de registro DIRCETUR. Devuelve null si se cancela.
  Future<String?> _pedirNumeroDeRegistro() async {
    final control = TextEditingController();
    final valor = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TemaAdmin.tarjeta,
        title: const Text(
          'Validar prestador',
          style: TextStyle(fontSize: 15, color: TemaAdmin.texto),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Número con el que figura en el padrón oficial de DIRCETUR.',
              style: TextStyle(fontSize: 12, color: TemaAdmin.textoTenue),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: control,
              autofocus: true,
              style: const TextStyle(fontSize: 13.5, color: TemaAdmin.texto),
              decoration: const InputDecoration(
                hintText: 'Ej. RNT-ICA-0123',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, control.text.trim()),
            child: const Text('Validar'),
          ),
        ],
      ),
    );
    control.dispose();
    if (valor == null) return null;
    if (valor.isEmpty) {
      if (mounted) {
        _avisar('Hace falta el número de registro para validar.', error: true);
      }
      return null;
    }
    return valor;
  }

  void _avisar(String texto, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: error ? TemaAdmin.rojo : TemaAdmin.verde,
        content: Text(texto),
      ),
    );
  }
}
