import 'package:flutter/material.dart';

import '../../services/admin_analytics_service.dart';
import '../../services/dircetur_admin_service.dart';
import 'tema_admin.dart';
import 'widgets_admin.dart';

/// A6 · Alertas SOS.
///
/// Lista los reportes que llegan de la app por `GET /emergency/admin/reports`
/// y permite cambiar su estado. El mapa del diseño se sustituye por la lista
/// con coordenadas: en el teléfono un mapa diminuto con tres marcas dice
/// menos que la lista, y las coordenadas son lo que la agencia copia para
/// pasárselas a la policía.
class AdminAlertas extends StatefulWidget {
  const AdminAlertas({super.key});

  @override
  State<AdminAlertas> createState() => _AdminAlertasState();
}

class _AdminAlertasState extends State<AdminAlertas> {
  final _admin = DirceturAdminService();
  final _analitica = AdminAnalyticsService();

  bool _cargando = true;
  List<dynamic> _reportes = const [];
  IncidenciasAdmin? _resumen;
  String _filtro = '';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final reportes = await _admin.listarReportes();
    final resumen = await _analitica.incidencias();
    if (!mounted) return;
    setState(() {
      _reportes = reportes;
      _resumen = resumen;
      _cargando = false;
    });
  }

  List<dynamic> get _filtrados {
    if (_filtro.isEmpty) return _reportes;
    return _reportes
        .where((r) => r is Map && r['status']?.toString() == _filtro)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Center(
        child: CircularProgressIndicator(color: TemaAdmin.naranja),
      );
    }

    final r = _resumen;
    final lista = _filtrados;

    return RefreshIndicator(
      color: TemaAdmin.naranja,
      onRefresh: _cargar,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Padding(
            padding: TemaAdmin.margenPantalla,
            child: CabeceraAdmin(
              titulo: 'Alertas SOS',
              bajada: 'Registro de alertas e incidencias enviadas desde la '
                  'app. La app comparte la ubicación del turista; la atención '
                  'depende de los canales de auxilio.',
              acciones: [
                BotonAdminSecundario(
                  texto: 'Actualizar',
                  icono: Icons.refresh_rounded,
                  onTap: _cargar,
                ),
              ],
            ),
          ),
          FilaIndicadores(
            indicadores: [
              IndicadorAdmin(
                codigo: 'ACTIVAS',
                cifra: '${_contarPorEstado('received')}',
                nombre: 'Sin revisar',
              ),
              IndicadorAdmin(
                codigo: 'EN CURSO',
                cifra: '${_contarPorEstado('in_review')}',
                nombre: 'En revisión',
              ),
              IndicadorAdmin(
                codigo: 'K-09',
                cifra: '${r?.total ?? _reportes.length}',
                nombre: 'Total del periodo',
              ),
              IndicadorAdmin(
                codigo: 'K-12',
                cifra: '${((r?.tasaResolucion ?? 0) * 100).round()} %',
                nombre: 'Tasa de resolución',
                meta: 'Meta ≥ 70 %',
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _protocolo(),
          ),
          const SizedBox(height: TemaAdmin.espacioSeccion),
          _filtros(),
          const SizedBox(height: 12),
          if (lista.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'No hay alertas con ese estado.',
                  style: TemaAdmin.etiqueta,
                ),
              ),
            )
          else
            ...lista.map(_tarjetaAlerta),
        ],
      ),
    );
  }

  int _contarPorEstado(String estado) => _reportes
      .where((r) => r is Map && r['status']?.toString() == estado)
      .length;

  Widget _protocolo() {
    return TarjetaAdmin(
      titulo: 'Protocolo ante una alerta',
      hijo: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          _PasoProtocolo(1, 'Llamar al turista y a su contacto de emergencia'),
          _PasoProtocolo(2, 'Avisar a la Policía de Turismo o al serenazgo '
              'con las coordenadas'),
          _PasoProtocolo(3, 'Enviar al guía o conductor más cercano'),
          _PasoProtocolo(4, 'Registrar el cierre de la alerta'),
        ],
      ),
    );
  }

  Widget _filtros() {
    const opciones = {
      '': 'Todas',
      'received': 'Sin revisar',
      'in_review': 'En revisión',
      'resolved': 'Resueltas',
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

  Widget _tarjetaAlerta(dynamic bruto) {
    if (bruto is! Map) return const SizedBox.shrink();
    final id = bruto['id']?.toString() ?? '';
    final titulo = bruto['title']?.toString() ?? 'Sin título';
    final descripcion = bruto['description']?.toString() ?? '';
    final estado = bruto['status']?.toString() ?? 'received';
    final tipo = bruto['incident_type']?.toString() ?? '';
    final lat = (bruto['latitude'] as num?)?.toDouble();
    final lon = (bruto['longitude'] as num?)?.toDouble();
    final creado = bruto['created_at']?.toString() ?? '';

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
                  titulo,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: TemaAdmin.texto,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _distintivoEstado(estado),
            ],
          ),
          if (descripcion.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              descripcion,
              style: const TextStyle(
                fontSize: 12,
                height: 1.35,
                color: TemaAdmin.textoSuave,
              ),
            ),
          ],
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (tipo.isNotEmpty) DistintivoAdmin.neutro(_nombreTipo(tipo)),
              if (creado.isNotEmpty)
                DistintivoAdmin.neutro(
                  _fechaCorta(creado),
                  icono: Icons.schedule_rounded,
                ),
              if (lat != null && lon != null)
                DistintivoAdmin.neutro(
                  '${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}',
                  icono: Icons.place_outlined,
                ),
            ],
          ),
          if (estado != 'resolved') ...[
            const SizedBox(height: 11),
            Row(
              children: [
                if (estado == 'received')
                  Expanded(
                    child: BotonAdminSecundario(
                      texto: 'Marcar en revisión',
                      icono: Icons.visibility_outlined,
                      onTap: () => _cambiarEstado(id, 'in_review'),
                    ),
                  ),
                if (estado == 'received') const SizedBox(width: 9),
                Expanded(
                  child: BotonAdmin(
                    texto: 'Resolver',
                    icono: Icons.check_rounded,
                    color: TemaAdmin.verde,
                    onTap: () => _cambiarEstado(id, 'resolved'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _distintivoEstado(String estado) => switch (estado) {
        'resolved' => DistintivoAdmin.exito('Resuelta'),
        'in_review' => DistintivoAdmin.aviso('En revisión'),
        'dismissed' => DistintivoAdmin.neutro('Descartada'),
        _ => DistintivoAdmin.peligro('Sin revisar'),
      };

  String _nombreTipo(String clave) => switch (clave) {
        'informal_service' => 'Servicio informal',
        'information_error' => 'Información incorrecta',
        'route_obstruction' => 'Vía bloqueada',
        'safety_hazard' => 'Riesgo de seguridad',
        'other' => 'Otros',
        _ => clave,
      };

  String _fechaCorta(String iso) {
    final f = DateTime.tryParse(iso);
    if (f == null) return iso;
    const meses = [
      'ene', 'feb', 'mar', 'abr', 'may', 'jun',
      'jul', 'ago', 'set', 'oct', 'nov', 'dic',
    ];
    final hh = f.hour.toString().padLeft(2, '0');
    final mm = f.minute.toString().padLeft(2, '0');
    return '${f.day} ${meses[(f.month - 1).clamp(0, 11)]} · $hh:$mm';
  }

  Future<void> _cambiarEstado(String id, String nuevo) async {
    if (id.isEmpty) return;
    final ok = await _admin.actualizarEstadoReporte(id, nuevo);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ok ? TemaAdmin.verde : TemaAdmin.rojo,
        content: Text(
          ok
              ? 'Alerta actualizada.'
              : 'El servidor no aceptó el cambio de estado.',
        ),
      ),
    );
    if (ok) _cargar();
  }
}

class _PasoProtocolo extends StatelessWidget {
  final int numero;
  final String texto;

  const _PasoProtocolo(this.numero, this.texto);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            decoration: const BoxDecoration(
              color: TemaAdmin.naranjaSuave,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              '$numero',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: TemaAdmin.naranja,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: TemaAdmin.texto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
