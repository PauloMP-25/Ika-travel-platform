import 'package:flutter/material.dart';

import '../config/colores_tema.dart';
import '../config/tema.dart';
import '../services/auth_service.dart';
import '../services/dircetur_admin_service.dart';
import 'pantalla_login.dart';

class PantallaAdminDircetur extends StatefulWidget {
  final bool esPantallaPrincipal;
  const PantallaAdminDircetur({super.key, this.esPantallaPrincipal = false});

  @override
  State<PantallaAdminDircetur> createState() => _PantallaAdminDirceturState();
}

class _PantallaAdminDirceturState extends State<PantallaAdminDircetur> {
  final _adminService = DirceturAdminService();
  final _busquedaAgenciasCtrl = TextEditingController();

  int _indiceActual = 0;
  bool _cargando = true;
  String _filtroAgencia = 'todas'; // todas | validadas | pendientes
  String _busquedaAgencia = '';

  Map<String, dynamic>? _analitica;
  List<dynamic> _atractivos = [];
  List<dynamic> _agencias = [];
  List<dynamic> _reportes = [];

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  @override
  void dispose() {
    _busquedaAgenciasCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    try {
      final analitica = await _adminService.obtenerResumenAnalitica();
      final atr = await _adminService.listarAtractivos();
      final ags = await _adminService.listarAgenciasAdmin();
      final reps = await _adminService.listarReportes();

      if (!mounted) return;
      setState(() {
        _analitica = analitica;
        _atractivos = atr;
        _agencias = ags;
        _reportes = reps;
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo conectar con el servidor. Verifica que el backend esté activo.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
    if (mounted) setState(() => _cargando = false);
  }

  Future<void> _cerrarSesion() async {
    await AuthService().cerrarSesion();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const PantallaLogin()),
      (_) => false,
    );
  }

  // ==========================================
  // CRUD ATRACTIVOS (con campos obligatorios completos)
  // ==========================================
  Future<void> _guardarAtractivo({Map<String, dynamic>? item}) async {
    final nombreCtrl = TextEditingController(text: item?['name'] ?? '');
    final descCtrl = TextEditingController(text: item?['description'] ?? '');
    final distCtrl = TextEditingController(text: item?['district'] ?? 'Ica');
    final latCtrl = TextEditingController(
      text: (item?['latitude'] ?? -14.0678).toString(),
    );
    final lonCtrl = TextEditingController(
      text: (item?['longitude'] ?? -75.7286).toString(),
    );
    final durCtrl = TextEditingController(
      text: (item?['visit_duration_minutes'] ?? 90).toString(),
    );
    String? errorLocal;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: TemaApp.tarjeta(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
              left: 20,
              right: 20,
              top: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _handleModal(),
                  const SizedBox(height: 12),
                  Text(
                    item == null ? 'Nuevo Atractivo Turístico' : 'Editar Atractivo',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: TemaApp.texto(ctx),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nombreCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nombre del atractivo *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Descripción oficial *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: distCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Distrito *',
                      hintText: 'Ej. Paracas, Ica, Ocucaje',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: latCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Latitud *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: lonCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Longitud *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: durCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Duración estimada (minutos)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (errorLocal != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorLocal!,
                      style: const TextStyle(color: Colors.red, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColores.naranjaBoton,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        final nombre = nombreCtrl.text.trim();
                        final desc = descCtrl.text.trim();
                        final dist = distCtrl.text.trim();
                        final lat = double.tryParse(latCtrl.text.trim());
                        final lon = double.tryParse(lonCtrl.text.trim());
                        final dur = int.tryParse(durCtrl.text.trim());

                        if (nombre.length < 2 || desc.isEmpty || dist.length < 2) {
                          setModalState(
                            () => errorLocal =
                                'Completa nombre, descripción y distrito.',
                          );
                          return;
                        }
                        if (lat == null || lon == null) {
                          setModalState(
                            () => errorLocal =
                                'Latitud y longitud deben ser números válidos.',
                          );
                          return;
                        }

                        final data = <String, dynamic>{
                          'name': nombre,
                          'description': desc,
                          'district': dist,
                          'latitude': lat,
                          'longitude': lon,
                          if (dur != null && dur > 0)
                            'visit_duration_minutes': dur,
                        };

                        final bool exito;
                        if (item == null) {
                          exito = await _adminService.crearAtractivo(data);
                        } else {
                          exito = await _adminService.actualizarAtractivo(
                            item['id'].toString(),
                            data,
                          );
                        }

                        if (!ctx.mounted) return;
                        if (exito) {
                          Navigator.pop(ctx);
                          _cargarTodo();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Atractivo guardado en la BD'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        } else {
                          setModalState(
                            () => errorLocal =
                                'El servidor rechazó los datos. Verifica los campos.',
                          );
                        }
                      },
                      child: Text(
                        item == null ? 'Guardar Atractivo' : 'Guardar Cambios',
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _eliminarAtractivo(String id, String nombre) async {
    final confirm = await _confirmarEliminacion(nombre);
    if (confirm == true) {
      final exito = await _adminService.eliminarAtractivo(id);
      if (exito) _cargarTodo();
    }
  }

  // ==========================================
  // CRUD AGENCIAS DIRCETUR
  // ==========================================
  Future<void> _guardarAgencia({Map<String, dynamic>? item}) async {
    final nameCtrl = TextEditingController(text: item?['name'] ?? '');
    final rucCtrl = TextEditingController(text: item?['ruc'] ?? '');
    final regCtrl = TextEditingController(
      text: item?['dircetur_registry_number'] ?? '',
    );
    final phoneCtrl = TextEditingController(text: item?['contact_phone'] ?? '');
    final emailCtrl = TextEditingController(text: item?['contact_email'] ?? '');
    final addressCtrl = TextEditingController(text: item?['address'] ?? '');
    final hoursCtrl = TextEditingController(
      text: item?['business_hours'] ?? '',
    );
    final facebookCtrl = TextEditingController(
      text: item?['facebook_url'] ?? '',
    );
    final tiktokCtrl = TextEditingController(
      text: item?['tiktok_url'] ?? '',
    );
    String? errorLocal;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: TemaApp.tarjeta(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
              left: 20,
              right: 20,
              top: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _handleModal(),
                  const SizedBox(height: 12),
                  Text(
                    item == null ? 'Nueva Agencia DIRCETUR' : 'Editar Agencia',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: TemaApp.texto(ctx),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Razón Social / Nombre *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: rucCtrl,
                    enabled: item == null,
                    keyboardType: TextInputType.number,
                    maxLength: 11,
                    decoration: const InputDecoration(
                      labelText: 'RUC (11 dígitos) *',
                      hintText: 'Ej. 20279428570',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: regCtrl,
                    decoration: const InputDecoration(
                      labelText: 'N° Registro DIRCETUR (valida automáticamente)',
                      hintText: 'Ej. DIR-ICA-0350',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Teléfono / WhatsApp',
                      hintText: 'Ej. +51 942 401 695',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      hintText: 'Ej. reservas@agencia.pe',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dirección física',
                      hintText: 'Ej. Av. La Angostura 355, Ica',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: hoursCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Horario de atención',
                      hintText: 'Ej. Lunes a Domingo: 08:00 - 18:00',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: facebookCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Enlace de Facebook (opcional)',
                      hintText: 'https://www.facebook.com/...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tiktokCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Enlace de TikTok (opcional)',
                      hintText: 'https://www.tiktok.com/@...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (errorLocal != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      errorLocal!,
                      style: const TextStyle(color: Colors.red, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF27C06B),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        final nombre = nameCtrl.text.trim();
                        final ruc = rucCtrl.text.trim();
                        if (nombre.length < 2) {
                          setModalState(
                            () => errorLocal =
                                'Ingresa un nombre válido (mínimo 2 caracteres).',
                          );
                          return;
                        }
                        if (item == null && !RegExp(r'^\d{11}$').hasMatch(ruc)) {
                          setModalState(
                            () => errorLocal =
                                'El RUC debe tener exactamente 11 dígitos.',
                          );
                          return;
                        }
                        setModalState(() => errorLocal = null);

                        final data = <String, dynamic>{
                          'name': nombre,
                          if (item == null) 'ruc': ruc,
                          if (phoneCtrl.text.trim().isNotEmpty)
                            'contact_phone': phoneCtrl.text.trim(),
                          if (emailCtrl.text.trim().isNotEmpty)
                            'contact_email': emailCtrl.text.trim(),
                          if (addressCtrl.text.trim().isNotEmpty)
                            'address': addressCtrl.text.trim(),
                          if (hoursCtrl.text.trim().isNotEmpty)
                            'business_hours': hoursCtrl.text.trim(),
                          if (facebookCtrl.text.trim().isNotEmpty)
                            'facebook_url': facebookCtrl.text.trim(),
                          if (tiktokCtrl.text.trim().isNotEmpty)
                            'tiktok_url': tiktokCtrl.text.trim(),
                        };

                        final regNum = regCtrl.text.trim();
                        final String? errorMsg;
                        if (item == null) {
                          errorMsg = await _adminService.crearAgencia(
                            data,
                            dirceturRegistryNumber: regNum.isEmpty ? null : regNum,
                          );
                        } else {
                          errorMsg = await _adminService.actualizarAgencia(
                            item['id'].toString(),
                            data,
                            dirceturRegistryNumber: regNum.isEmpty ? null : regNum,
                          );
                        }

                        if (!ctx.mounted) return;
                        if (errorMsg == null) {
                          Navigator.pop(ctx);
                          _cargarTodo();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Agencia guardada en la BD'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          }
                        } else {
                          setModalState(() => errorLocal = errorMsg);
                        }
                      },
                      child: Text(
                        item == null ? 'Guardar Agencia' : 'Guardar Cambios',
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _eliminarAgencia(String id, String nombre) async {
    final confirm = await _confirmarEliminacion(nombre);
    if (confirm == true) {
      final exito = await _adminService.eliminarAgencia(id);
      if (exito) _cargarTodo();
    }
  }

  Future<bool?> _confirmarEliminacion(String nombre) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar eliminación'),
        content: Text('¿Deseas eliminar "$nombre" de la base de datos?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _handleModal() {
    return Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: Colors.grey.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  // ==========================================
  // BUILD PRINCIPAL (estilo visual idéntico a MainScaffold del turista)
  // ==========================================
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorFondo = TemaApp.fondo(context);
    final colorTexto = TemaApp.texto(context);

    final pestanas = <_PestanaAdmin>[
      const _PestanaAdmin(
        icono: Icons.dashboard_outlined,
        iconoActivo: Icons.dashboard_rounded,
        etiqueta: 'Resumen',
        color: AppColores.naranjaBoton,
      ),
      const _PestanaAdmin(
        icono: Icons.verified_user_outlined,
        iconoActivo: Icons.verified_user_rounded,
        etiqueta: 'Agencias',
        color: Color(0xFF27C06B),
      ),
      const _PestanaAdmin(
        icono: Icons.landscape_outlined,
        iconoActivo: Icons.landscape_rounded,
        etiqueta: 'Atractivos',
        color: Color(0xFFFFB300),
      ),
      const _PestanaAdmin(
        icono: Icons.shield_outlined,
        iconoActivo: Icons.shield_rounded,
        etiqueta: 'Reportes',
        color: Color(0xFF2BB7E3),
      ),
    ];

    final vistas = [
      _buildVistaResumen(colorTexto),
      _buildVistaAgencias(colorTexto),
      _buildVistaAtractivos(colorTexto),
      _buildVistaReportes(colorTexto),
    ];

    return Scaffold(
      backgroundColor: colorFondo,
      floatingActionButton: _indiceActual == 1
          ? FloatingActionButton.extended(
              backgroundColor: const Color(0xFF27C06B),
              onPressed: () => _guardarAgencia(),
              icon: const Icon(Icons.add_business_rounded, color: Colors.white),
              label: const Text(
                'Nueva Agencia',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            )
          : _indiceActual == 2
          ? FloatingActionButton.extended(
              backgroundColor: AppColores.naranjaBoton,
              onPressed: () => _guardarAtractivo(),
              icon: const Icon(Icons.add_location_alt_rounded, color: Colors.white),
              label: const Text(
                'Nuevo Atractivo',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
            )
          : null,
      body: _cargando
          ? const Center(
              child: CircularProgressIndicator(color: AppColores.naranjaBoton),
            )
          : IndexedStack(index: _indiceActual, children: vistas),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2C2C2C) : Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.4 : 0.09),
              blurRadius: 14,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                for (var i = 0; i < pestanas.length; i++)
                  Expanded(
                    child: _BotonPestanaAdmin(
                      pestana: pestanas[i],
                      activo: _indiceActual == i,
                      esOscuro: isDark,
                      onTap: () => setState(() => _indiceActual = i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // HEADER INSTITUCIONAL (estilo Hero del Turista)
  // ==========================================
  Widget _buildHeaderInstitucional(String titulo, String subtitulo) {
    final usuario = AuthService().usuarioActual;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 16,
        left: 20,
        right: 16,
        bottom: 22,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFD96B27), Color(0xFFF39C38)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(26)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_rounded, color: Colors.white, size: 14),
                      SizedBox(width: 5),
                      Text(
                        'DIRCETUR ICA • FISCALIZACIÓN',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  titulo,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitulo.isNotEmpty
                      ? subtitulo
                      : (usuario?.fullName ?? 'Administrador DIRCETUR'),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _cargarTodo,
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout_rounded, color: Colors.white),
            onPressed: _cerrarSesion,
          ),
        ],
      ),
    );
  }

  // ==========================================
  // VISTA 0: RESUMEN Y MÉTRICAS (RF-06)
  // ==========================================
  Widget _buildVistaResumen(Color colorTexto) {
    final kpis = _analitica?['kpis'] as Map<String, dynamic>?;
    final languages =
        (_analitica?['languages']?['preferred_language_users'] as List?) ?? [];
    final preferences =
        (_analitica?['preferences']?['registered_preferences'] as List?) ?? [];
    final topAttractions =
        (_analitica?['top_attractions']?['items'] as List?) ?? [];

    return RefreshIndicator(
      onRefresh: _cargarTodo,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _buildHeaderInstitucional(
            'Panel de Control',
            'Monitoreo turístico y formalización en tiempo real',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: 1.4,
                  children: [
                    _kpiCard(
                      'Usuarios activos',
                      '${kpis?['active_users'] ?? 0}',
                      Icons.people_alt_rounded,
                      const Color(0xFF2BB7E3),
                      colorTexto,
                    ),
                    _kpiCard(
                      'Agencias formales',
                      '${_agencias.length}',
                      Icons.verified_user_rounded,
                      const Color(0xFF27C06B),
                      colorTexto,
                    ),
                    _kpiCard(
                      'Reportes recibidos',
                      '${kpis?['total_incidents'] ?? _reportes.length}',
                      Icons.report_problem_rounded,
                      AppColores.naranjaBoton,
                      colorTexto,
                    ),
                    _kpiCard(
                      'Tasa resolución',
                      '${kpis?['resolution_rate'] ?? 0}%',
                      Icons.check_circle_rounded,
                      const Color(0xFF8E44AD),
                      colorTexto,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                if (languages.isNotEmpty) ...[
                  _seccionTitulo('Idiomas de turistas', colorTexto),
                  _cardBarrasProgreso(
                    languages,
                    colorBarra: const Color(0xFF2BB7E3),
                    colorTexto: colorTexto,
                    mayusculas: true,
                  ),
                  const SizedBox(height: 18),
                ],
                if (preferences.isNotEmpty) ...[
                  _seccionTitulo('Preferencias turísticas (PERTUR Ica)', colorTexto),
                  _cardBarrasProgreso(
                    preferences,
                    colorBarra: AppColores.naranjaBoton,
                    colorTexto: colorTexto,
                  ),
                  const SizedBox(height: 18),
                ],
                if (topAttractions.isNotEmpty) ...[
                  _seccionTitulo('Atractivos más consultados', colorTexto),
                  Container(
                    decoration: _decoracionTarjeta(context),
                    child: Column(
                      children: topAttractions.take(5).map((item) {
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                const Color(0xFF27C06B).withValues(alpha: 0.14),
                            child: const Icon(
                              Icons.place_rounded,
                              color: Color(0xFF27C06B),
                              size: 20,
                            ),
                          ),
                          title: Text(
                            item['name']?.toString() ?? '',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colorTexto,
                            ),
                          ),
                          subtitle: Text(item['district']?.toString() ?? ''),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColores.naranjaBoton.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${item['views'] ?? 0} vistas',
                              style: const TextStyle(
                                color: AppColores.naranjaBoton,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _seccionTitulo(String texto, Color colorTexto) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colorTexto,
        ),
      ),
    );
  }

  Widget _cardBarrasProgreso(
    List<dynamic> items, {
    required Color colorBarra,
    required Color colorTexto,
    bool mayusculas = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _decoracionTarjeta(context),
      child: Column(
        children: items.map((item) {
          final label = mayusculas
              ? (item['label']?.toString().toUpperCase() ?? '')
              : (item['label']?.toString() ?? '');
          final pct = ((item['percentage'] ?? 0) as num).toDouble();
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: colorTexto,
                      ),
                    ),
                    Text(
                      '${item['count']} (${pct.toStringAsFixed(0)}%)',
                      style: TextStyle(
                        fontSize: 12,
                        color: TemaApp.textoSecundario(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (pct / 100).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: colorBarra.withValues(alpha: 0.14),
                    valueColor: AlwaysStoppedAnimation<Color>(colorBarra),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _kpiCard(
    String titulo,
    String valor,
    IconData icono,
    Color color,
    Color colorTexto,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _decoracionTarjeta(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icono, color: color, size: 22),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                valor,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: colorTexto,
                ),
              ),
              Text(
                titulo,
                style: TextStyle(
                  fontSize: 12,
                  color: TemaApp.textoSecundario(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // VISTA 1: AGENCIAS DIRCETUR (buscador + filtros + tarjetas ricas)
  // ==========================================
  Widget _buildVistaAgencias(Color colorTexto) {
    final filtradas = _agencias.where((ag) {
      final nombre = (ag['name'] ?? '').toString().toLowerCase();
      final ruc = (ag['ruc'] ?? '').toString().toLowerCase();
      final q = _busquedaAgencia.toLowerCase();
      final coincideTexto = q.isEmpty || nombre.contains(q) || ruc.contains(q);
      final validada = ag['is_validated'] == true;
      if (_filtroAgencia == 'validadas' && !validada) return false;
      if (_filtroAgencia == 'pendientes' && validada) return false;
      return coincideTexto;
    }).toList();

    return Column(
      children: [
        _buildHeaderInstitucional(
          'Padrón de Agencias',
          '${_agencias.length} agencias registradas en DIRCETUR Ica',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            children: [
              TextField(
                controller: _busquedaAgenciasCtrl,
                onChanged: (v) => setState(() => _busquedaAgencia = v.trim()),
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre o RUC...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: TemaApp.tarjeta(context),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _chipFiltro('Todas', 'todas'),
                  const SizedBox(width: 8),
                  _chipFiltro('Validadas', 'validadas'),
                  const SizedBox(width: 8),
                  _chipFiltro('Pendientes', 'pendientes'),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: filtradas.isEmpty
              ? Center(
                  child: Text(
                    'No hay agencias que coincidan con el filtro.',
                    style: TextStyle(color: TemaApp.textoSecundario(context)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                  itemCount: filtradas.length,
                  itemBuilder: (context, index) {
                    final ag = filtradas[index];
                    final validada = ag['is_validated'] == true;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: _decoracionTarjeta(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor: (validada
                                        ? const Color(0xFF27C06B)
                                        : Colors.orange)
                                    .withValues(alpha: 0.14),
                                child: Icon(
                                  validada
                                      ? Icons.verified_rounded
                                      : Icons.pending_actions_rounded,
                                  color: validada
                                      ? const Color(0xFF27C06B)
                                      : Colors.orange,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ag['name'] ?? 'Sin nombre',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: colorTexto,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'RUC: ${ag['ruc'] ?? '-'} • ${ag['dircetur_registry_number'] ?? 'Sin padrón'}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: TemaApp.textoSecundario(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (value) {
                                  if (value == 'editar') {
                                    _guardarAgencia(item: ag);
                                  } else if (value == 'eliminar') {
                                    _eliminarAgencia(
                                      ag['id'].toString(),
                                      ag['name'] ?? '',
                                    );
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'editar',
                                    child: Text('Editar'),
                                  ),
                                  PopupMenuItem(
                                    value: 'eliminar',
                                    child: Text(
                                      'Eliminar',
                                      style: TextStyle(color: Colors.red),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if ((ag['address'] ?? '').toString().isNotEmpty ||
                              (ag['contact_phone'] ?? '').toString().isNotEmpty) ...[
                            const Divider(height: 18),
                            if ((ag['address'] ?? '').toString().isNotEmpty)
                              Row(
                                children: [
                                  const Icon(Icons.location_on_outlined, size: 15),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      ag['address'].toString(),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: TemaApp.textoSecundario(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            if ((ag['contact_phone'] ?? '').toString().isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(Icons.phone_outlined, size: 15),
                                  const SizedBox(width: 6),
                                  Text(
                                    ag['contact_phone'].toString(),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: TemaApp.textoSecundario(context),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _chipFiltro(String label, String valor) {
    final activo = _filtroAgencia == valor;
    return ChoiceChip(
      label: Text(label),
      selected: activo,
      selectedColor: const Color(0xFF27C06B).withValues(alpha: 0.2),
      onSelected: (_) => setState(() => _filtroAgencia = valor),
    );
  }

  // ==========================================
  // VISTA 2: ATRACTIVOS TURÍSTICOS
  // ==========================================
  Widget _buildVistaAtractivos(Color colorTexto) {
    return Column(
      children: [
        _buildHeaderInstitucional(
          'Atractivos de Ica',
          '${_atractivos.length} destinos activos en el catálogo oficial',
        ),
        Expanded(
          child: _atractivos.isEmpty
              ? Center(
                  child: Text(
                    'No hay atractivos registrados.',
                    style: TextStyle(color: TemaApp.textoSecundario(context)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
                  itemCount: _atractivos.length,
                  itemBuilder: (context, index) {
                    final at = _atractivos[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: _decoracionTarjeta(context),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        leading: CircleAvatar(
                          backgroundColor:
                              const Color(0xFFFFB300).withValues(alpha: 0.16),
                          child: const Icon(
                            Icons.landscape_rounded,
                            color: Color(0xFFE69A00),
                          ),
                        ),
                        title: Text(
                          at['name'] ?? 'Sin nombre',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: colorTexto,
                          ),
                        ),
                        subtitle: Text(
                          '${at['district'] ?? 'Ica'} • ${at['visit_duration_minutes'] ?? 90} min',
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'editar') {
                              _guardarAtractivo(item: at);
                            } else if (value == 'eliminar') {
                              _eliminarAtractivo(
                                at['id'].toString(),
                                at['name'] ?? '',
                              );
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'editar', child: Text('Editar')),
                            PopupMenuItem(
                              value: 'eliminar',
                              child: Text(
                                'Eliminar',
                                style: TextStyle(color: Colors.red),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ==========================================
  // VISTA 3: REPORTES DE FISCALIZACIÓN (RF-05)
  // ==========================================
  Widget _buildVistaReportes(Color colorTexto) {
    return Column(
      children: [
        _buildHeaderInstitucional(
          'Reportes de Fiscalización',
          '${_reportes.length} incidencias reportadas por turistas',
        ),
        Expanded(
          child: _reportes.isEmpty
              ? Center(
                  child: Text(
                    'No hay reportes de incidencia pendientes.',
                    style: TextStyle(color: TemaApp.textoSecundario(context)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  itemCount: _reportes.length,
                  itemBuilder: (context, index) {
                    final rep = _reportes[index];
                    final status = (rep['status'] ?? 'pending').toString();
                    final colorEstado = status == 'resolved'
                        ? const Color(0xFF27C06B)
                        : status == 'in_review'
                        ? const Color(0xFF2BB7E3)
                        : Colors.redAccent;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: _decoracionTarjeta(context),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  rep['agency_name'] ??
                                      rep['incident_type'] ??
                                      'Incidencia turística',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: colorTexto,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: colorEstado.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  status.toUpperCase(),
                                  style: TextStyle(
                                    color: colorEstado,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            rep['description'] ?? 'Sin descripción',
                            style: TextStyle(
                              fontSize: 13,
                              color: TemaApp.textoSecundario(context),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  BoxDecoration _decoracionTarjeta(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return BoxDecoration(
      color: TemaApp.tarjeta(context),
      borderRadius: BorderRadius.circular(18),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    );
  }
}

class _PestanaAdmin {
  final IconData icono;
  final IconData iconoActivo;
  final String etiqueta;
  final Color color;

  const _PestanaAdmin({
    required this.icono,
    required this.iconoActivo,
    required this.etiqueta,
    required this.color,
  });
}

class _BotonPestanaAdmin extends StatelessWidget {
  final _PestanaAdmin pestana;
  final bool activo;
  final bool esOscuro;
  final VoidCallback onTap;

  const _BotonPestanaAdmin({
    required this.pestana,
    required this.activo,
    required this.esOscuro,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorInactivo = esOscuro ? Colors.grey[400]! : Colors.grey[600]!;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: activo
              ? pestana.color.withValues(alpha: esOscuro ? 0.2 : 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              activo ? pestana.iconoActivo : pestana.icono,
              color: activo ? pestana.color : colorInactivo,
              size: 24,
            ),
            const SizedBox(height: 3),
            Text(
              pestana.etiqueta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: activo ? FontWeight.w700 : FontWeight.w500,
                color: activo ? pestana.color : colorInactivo,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
