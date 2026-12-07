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

class _PantallaAdminDirceturState extends State<PantallaAdminDircetur>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _adminService = DirceturAdminService();

  bool _cargando = true;
  Map<String, dynamic>? _analitica;
  List<dynamic> _atractivos = [];
  List<dynamic> _agencias = [];
  List<dynamic> _reportes = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() => _cargando = true);
    try {
      final analitica = await _adminService.obtenerResumenAnalitica();
      final atr = await _adminService.listarAtractivos();
      final ags = await _adminService.listarAgencias();
      final reps = await _adminService.listarReportes();

      if (!mounted) return;
      setState(() {
        _analitica = analitica;
        _atractivos = atr;
        _agencias = ags;
        _reportes = reps;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Backend apagado o error de conexión. No se pueden cargar los datos.',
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
  // CRUD ATRACTIVOS
  // ==========================================
  Future<void> _guardarAtractivo({Map<String, dynamic>? item}) async {
    final nombreCtrl = TextEditingController(text: item?['name'] ?? '');
    final catCtrl = TextEditingController(text: item?['category'] ?? '');
    final distCtrl = TextEditingController(text: item?['district'] ?? '');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: TemaApp.tarjeta(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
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
              Text(
                item == null ? 'Nuevo Atractivo' : 'Editar Atractivo',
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
                  labelText: 'Nombre *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: catCtrl,
                decoration: const InputDecoration(
                  labelText: 'Categoría',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: distCtrl,
                decoration: const InputDecoration(
                  labelText: 'Distrito',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColores.naranjaBoton,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    if (nombreCtrl.text.isEmpty) return;

                    // Aquí enviamos los datos mínimos que espera el backend
                    final data = {
                      'name': nombreCtrl.text,
                      'category': catCtrl.text.isEmpty
                          ? 'General'
                          : catCtrl.text,
                      'district': distCtrl.text.isEmpty ? 'Ica' : distCtrl.text,
                      'description': 'Atractivo turístico en ${distCtrl.text}',
                      'latitude': -14.0685,
                      'longitude': -75.7288,
                    };

                    bool exito;
                    if (item == null) {
                      exito = await _adminService.crearAtractivo(data);
                    } else {
                      exito = await _adminService.actualizarAtractivo(
                        item['id'].toString(),
                        data,
                      );
                    }

                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                      if (exito) {
                        _cargarTodo();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Guardado correctamente en el servidor',
                            ),
                            backgroundColor: Colors.green,
                          ),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Error: El backend rechazó la petición',
                            ),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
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
    );
  }

  Future<void> _eliminarAtractivo(String id, String nombre) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar?'),
        content: Text('¿Eliminar "$nombre" del servidor?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      final exito = await _adminService.eliminarAtractivo(id);
      if (exito) _cargarTodo();
    }
  }

  // ==========================================
  // CRUD AGENCIAS
  // ==========================================
  Future<void> _guardarAgencia({Map<String, dynamic>? item}) async {
    final nameCtrl = TextEditingController(text: item?['name'] ?? '');
    final rucCtrl = TextEditingController(text: item?['ruc'] ?? '');
    final regCtrl = TextEditingController(
      text: item?['dircetur_registry_number'] ?? '',
    );
    final phoneCtrl = TextEditingController(
      text: item?['contact_phone'] ?? '',
    );
    final emailCtrl = TextEditingController(
      text: item?['contact_email'] ?? '',
    );
    final addressCtrl = TextEditingController(
      text: item?['address'] ?? '',
    );
    final hoursCtrl = TextEditingController(
      text: item?['business_hours'] ?? '',
    );
    String? errorLocal;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: TemaApp.tarjeta(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
                      hintText: 'Ej. 20600883446',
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
                      hintText: 'Ej. +51 956 000 000',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Correo electrónico',
                      hintText: 'Ej. contacto@agencia.pe',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: addressCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dirección física',
                      hintText: 'Ej. Av. Municipalidad 230, Ica',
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
                      ),
                      onPressed: () async {
                        final nombre = nameCtrl.text.trim();
                        final ruc = rucCtrl.text.trim();
                        if (nombre.length < 2) {
                          setModalState(() => errorLocal =
                              'Ingresa un nombre válido (mínimo 2 caracteres).');
                          return;
                        }
                        if (item == null &&
                            !RegExp(r'^\d{11}$').hasMatch(ruc)) {
                          setModalState(() => errorLocal =
                              'El RUC debe tener exactamente 11 dígitos numéricos.');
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
                        };

                        final regNum = regCtrl.text.trim();
                        final String? errorMsg;
                        if (item == null) {
                          errorMsg = await _adminService.crearAgencia(
                            data,
                            dirceturRegistryNumber:
                                regNum.isEmpty ? null : regNum,
                          );
                        } else {
                          errorMsg = await _adminService.actualizarAgencia(
                            item['id'].toString(),
                            data,
                            dirceturRegistryNumber:
                                regNum.isEmpty ? null : regNum,
                          );
                        }

                        if (ctx.mounted) {
                          if (errorMsg == null) {
                            Navigator.pop(ctx);
                            _cargarTodo();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content:
                                    Text('Agencia guardada correctamente'),
                                backgroundColor: Colors.green,
                              ),
                            );
                          } else {
                            setModalState(() => errorLocal = errorMsg);
                          }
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
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar?'),
        content: Text('¿Eliminar "$nombre" del servidor?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      final exito = await _adminService.eliminarAgencia(id);
      if (exito) _cargarTodo();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorTexto = TemaApp.texto(context);

    return Scaffold(
      backgroundColor: TemaApp.fondo(context),
      appBar: AppBar(
        automaticallyImplyLeading: !widget.esPantallaPrincipal,
        title: Text(
          'Panel DIRCETUR Ica',
          style: TextStyle(color: colorTexto, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Actualizar datos',
            icon: Icon(Icons.refresh, color: colorTexto),
            onPressed: _cargarTodo,
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout, color: Colors.redAccent),
            onPressed: _cerrarSesion,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColores.naranjaBoton,
          labelColor: AppColores.naranjaBoton,
          unselectedLabelColor: colorTexto,
          isScrollable: false,
          tabs: const [
            Tab(text: 'Métricas', icon: Icon(Icons.analytics)),
            Tab(text: 'Agencias', icon: Icon(Icons.business)),
            Tab(text: 'Atractivos', icon: Icon(Icons.place)),
            Tab(text: 'Reportes', icon: Icon(Icons.report_problem)),
          ],
        ),
      ),
      floatingActionButton: _tabController.index == 1
          ? FloatingActionButton.extended(
              backgroundColor: AppColores.naranjaBoton,
              onPressed: () => _guardarAgencia(),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'Nueva Agencia',
                style: TextStyle(color: Colors.white),
              ),
            )
          : _tabController.index == 2
          ? FloatingActionButton.extended(
              backgroundColor: AppColores.naranjaBoton,
              onPressed: () => _guardarAtractivo(),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text(
                'Nuevo Atractivo',
                style: TextStyle(color: Colors.white),
              ),
            )
          : null,
      body: SafeArea(
        top: false,
        child: _cargando
            ? const Center(
                child: CircularProgressIndicator(
                  color: AppColores.naranjaBoton,
                ),
              )
            : TabBarView(
                controller: _tabController,
                children: [
                  _buildTabMetricas(colorTexto),
                  _buildTabAgencias(colorTexto),
                  _buildTabAtractivos(colorTexto),
                  _buildTabReportes(colorTexto),
                ],
              ),
      ),
    );
  }

  // --- PESTAÑA 0: MÉTRICAS DIRCETUR ---
  Widget _buildTabMetricas(Color colorTexto) {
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
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Indicadores Generales (DIRCETUR)',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: colorTexto,
            ),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
            childAspectRatio: 1.5,
            children: [
              _kpiCard(
                'Usuarios activos',
                '${kpis?['active_users'] ?? 0}',
                Icons.people,
                Colors.blue,
                colorTexto,
              ),
              _kpiCard(
                'Agencias formales',
                '${_agencias.length}',
                Icons.verified,
                Colors.green,
                colorTexto,
              ),
              _kpiCard(
                'Reportes recibidos',
                '${kpis?['total_incidents'] ?? _reportes.length}',
                Icons.report_problem,
                Colors.orange,
                colorTexto,
              ),
              _kpiCard(
                'Resolución',
                '${(kpis?['resolution_rate'] ?? 0).toString()}%',
                Icons.check_circle,
                Colors.teal,
                colorTexto,
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (languages.isNotEmpty) ...[
            Text(
              'Idiomas de turistas',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colorTexto,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: TemaApp.tarjeta(context),
              child: Column(
                children: languages.map((item) {
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.language, color: Colors.indigo),
                    title: Text(
                      item['label']?.toString().toUpperCase() ?? '',
                      style: TextStyle(color: colorTexto),
                    ),
                    trailing: Text(
                      '${item['count']} (${item['percentage']}%)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: colorTexto,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (preferences.isNotEmpty) ...[
            Text(
              'Preferencias turísticas (PERTUR Ica)',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colorTexto,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: TemaApp.tarjeta(context),
              child: Column(
                children: preferences.map((item) {
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.explore,
                      color: AppColores.naranjaBoton,
                    ),
                    title: Text(
                      item['label']?.toString() ?? '',
                      style: TextStyle(color: colorTexto),
                    ),
                    trailing: Text(
                      '${item['count']} (${item['percentage']}%)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: colorTexto,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (topAttractions.isNotEmpty) ...[
            Text(
              'Atractivos más consultados',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colorTexto,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              color: TemaApp.tarjeta(context),
              child: Column(
                children: topAttractions.take(5).map((item) {
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.place, color: Colors.green),
                    title: Text(
                      item['name']?.toString() ?? '',
                      style: TextStyle(color: colorTexto),
                    ),
                    subtitle: Text(item['district']?.toString() ?? ''),
                    trailing: Text(
                      '${item['views'] ?? 0} vistas',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: colorTexto,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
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
    return Card(
      color: TemaApp.tarjeta(context),
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icono, color: color, size: 26),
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
                    color: colorTexto.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- PESTAÑA 1: ATRACTIVOS ---
  Widget _buildTabAtractivos(Color colorTexto) {
    if (_atractivos.isEmpty)
      return Center(
        child: Text(
          'No hay atractivos disponibles',
          style: TextStyle(color: colorTexto),
        ),
      );

    return ListView.builder(
      itemCount: _atractivos.length,
      itemBuilder: (context, index) {
        final at = _atractivos[index];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListTile(
            leading: const Icon(Icons.landscape, color: Colors.green),
            title: Text(
              at['name'] ?? 'Sin nombre',
              style: TextStyle(fontWeight: FontWeight.bold, color: colorTexto),
            ),
            subtitle: Text('${at['category'] ?? ''} • ${at['district'] ?? ''}'),
            trailing: PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'editar') _guardarAtractivo(item: at);
                if (value == 'eliminar')
                  _eliminarAtractivo(at['id'].toString(), at['name']);
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'editar',
                  child: Row(
                    children: [
                      Icon(Icons.edit, size: 18),
                      SizedBox(width: 8),
                      Text('Editar'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'eliminar',
                  child: Row(
                    children: [
                      Icon(Icons.delete, size: 18, color: Colors.red),
                      SizedBox(width: 8),
                      Text('Eliminar', style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- PESTAÑA 2: AGENCIAS ---
  Widget _buildTabAgencias(Color colorTexto) {
    if (_agencias.isEmpty)
      return Center(
        child: Text(
          'No hay agencias disponibles',
          style: TextStyle(color: colorTexto),
        ),
      );

    return ListView.builder(
      itemCount: _agencias.length,
      itemBuilder: (context, index) {
        final ag = _agencias[index];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListTile(
            leading: const Icon(Icons.business, color: Colors.blue),
            title: Text(
              ag['name'] ?? 'Sin nombre',
              style: TextStyle(fontWeight: FontWeight.bold, color: colorTexto),
            ),
            subtitle: Text(
              ag['dircetur_registry_number'] ?? 'Sin registro DIRCETUR',
            ),
            trailing: PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'editar') _guardarAgencia(item: ag);
                if (value == 'eliminar')
                  _eliminarAgencia(ag['id'].toString(), ag['name']);
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'editar',
                  child: Row(
                    children: [
                      Icon(Icons.edit, size: 18),
                      SizedBox(width: 8),
                      Text('Editar'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'eliminar',
                  child: Row(
                    children: [
                      Icon(Icons.delete, size: 18, color: Colors.red),
                      SizedBox(width: 8),
                      Text('Eliminar', style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- PESTAÑA 3: REPORTES ---
  Widget _buildTabReportes(Color colorTexto) {
    if (_reportes.isEmpty)
      return Center(
        child: Text(
          'No hay reportes pendientes',
          style: TextStyle(color: colorTexto),
        ),
      );

    return ListView.builder(
      itemCount: _reportes.length,
      itemBuilder: (context, index) {
        final rep = _reportes[index];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: ListTile(
            leading: const Icon(Icons.warning, color: Colors.red),
            title: Text(
              rep['description'] ?? 'Sin descripción',
              style: TextStyle(color: colorTexto, fontSize: 13),
            ),
            subtitle: Text(
              'Ubicación: ${rep['latitude']}, ${rep['longitude']}',
              style: const TextStyle(fontSize: 11),
            ),
          ),
        );
      },
    );
  }
}
