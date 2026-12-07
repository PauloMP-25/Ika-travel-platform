import 'package:flutter/foundation.dart';
import '../models/itinerario_modelo.dart';
import 'osrm_service.dart';
import 'persistencia_service.dart';

/// Clave de almacenamiento para el itinerario activo
const _claveItinerario = 'itinerario_activo';

/// Clave de almacenamiento para la biblioteca de planes guardados con nombre
const _clavePlanesGuardados = 'planes_guardados_v1';

/// Estado de cálculo de rutas
enum EstadoCalculo { inactivo, calculando, completado, errorParcial }

/// Servicio global del planificador de viajes.
///
/// Gestiona el itinerario activo, la reordenación de destinos,
/// el cálculo de rutas por tramos y la persistencia entre sesiones.
///
/// Arquitectura: singleton reactivo con [ValueNotifier].
class ItinerarioService {
  static final ItinerarioService _instancia = ItinerarioService._();
  factory ItinerarioService() => _instancia;
  ItinerarioService._();

  final _osrm = OsrmService();
  final _persistencia = PersistenciaService();

  /// Itinerario activo (puede ser null si aún no se creó ninguno)
  final ValueNotifier<ItinerarioViaje?> itinerarioNotifier =
      ValueNotifier(null);

  /// Lista de planes guardados con nombre por el usuario
  final ValueNotifier<List<ItinerarioViaje>> planesGuardadosNotifier =
      ValueNotifier(const []);

  /// Estado actual del cálculo de rutas
  final ValueNotifier<EstadoCalculo> estadoCalculoNotifier =
      ValueNotifier(EstadoCalculo.inactivo);

  /// Mensaje de progreso durante el cálculo
  final ValueNotifier<String> mensajeCalculoNotifier =
      ValueNotifier('');

  ItinerarioViaje? get itinerario => itinerarioNotifier.value;
  List<ItinerarioViaje> get planesGuardados => planesGuardadosNotifier.value;

  // ─────────────────────────────────────────────────
  // Ciclo de vida del itinerario
  // ─────────────────────────────────────────────────

  /// Crea un nuevo itinerario vacío con el origen predeterminado
  void crearNuevoItinerario() {
    itinerarioNotifier.value = ItinerarioViaje.nuevo();
    estadoCalculoNotifier.value = EstadoCalculo.inactivo;
  }

  /// Carga el itinerario guardado y la lista de planes guardados.
  Future<void> cargarItinerario() async {
    await cargarPlanesGuardados();
    try {
      final json = await _persistencia.leerJson(_claveItinerario);
      if (json != null) {
        itinerarioNotifier.value = ItinerarioViaje.fromJson(json);
      } else {
        crearNuevoItinerario();
      }
    } catch (e) {
      debugPrint('[ItinerarioService] Error al cargar: $e');
      crearNuevoItinerario();
    }
  }

  Future<void> cargarPlanesGuardados() async {
    try {
      final json = await _persistencia.leerJson(_clavePlanesGuardados);
      if (json != null && json['planes'] is List) {
        final lista = (json['planes'] as List)
            .map((e) => ItinerarioViaje.fromJson(e as Map<String, dynamic>))
            .toList();
        planesGuardadosNotifier.value = lista;
      }
    } catch (e) {
      debugPrint('[ItinerarioService] Error al cargar planes guardados: $e');
    }
  }

  Future<void> _persistirPlanesGuardados(List<ItinerarioViaje> lista) async {
    planesGuardadosNotifier.value = List.unmodifiable(lista);
    try {
      await _persistencia.guardarJson(_clavePlanesGuardados, {
        'planes': lista.map((p) => p.toJson()).toList(),
      });
    } catch (e) {
      debugPrint('[ItinerarioService] Error al persistir planes guardados: $e');
    }
  }

  /// Crea un plan con los destinos propuestos por la IA, lo guarda con nombre
  /// y lo deja activo para visualizar y navegar por GPS en PantallaPlaner.
  Future<ItinerarioViaje> crearYGuardarPlanDesdeIA({
    required String nombrePlan,
    required List<PuntoItinerario> destinos,
    String? resumenIA,
    Map<String, dynamic>? climaAlCrear,
  }) async {
    await cargarPlanesGuardados();
    final origenActual =
        itinerarioNotifier.value?.origen ?? DestinosPredefinidos.origenPredeterminado;
    final limpios = <PuntoItinerario>[];
    for (final d in destinos) {
      if (d.id != origenActual.id && !limpios.any((e) => e.id == d.id)) {
        limpios.add(d);
      }
    }
    final nuevo = ItinerarioViaje(
      id: 'plan_ia_${DateTime.now().millisecondsSinceEpoch}',
      titulo: nombrePlan.trim().isEmpty ? 'Plan IA Ica' : nombrePlan.trim(),
      puntos: [origenActual, ...limpios],
      tramos: const [],
      fechaCreacion: DateTime.now(),
      resumenIA: resumenIA,
      climaAlCrear: climaAlCrear,
    );
    itinerarioNotifier.value = nuevo;
    estadoCalculoNotifier.value = EstadoCalculo.inactivo;
    await guardarItinerario();

    final actualizados = [nuevo, ...planesGuardadosNotifier.value];
    await _persistirPlanesGuardados(actualizados);
    return nuevo;
  }

  /// Actualiza la narrativa IA y/o reemplaza una parada dentro de un plan guardado.
  Future<ItinerarioViaje?> actualizarPlanGuardado({
    required String planId,
    int? indiceDestino,
    PuntoItinerario? nuevaParada,
    String? nuevoResumenIA,
    Map<String, dynamic>? nuevoClimaBase,
  }) async {
    await cargarPlanesGuardados();
    final idxPlan = planesGuardadosNotifier.value.indexWhere((p) => p.id == planId);
    if (idxPlan < 0) return null;

    final planOriginal = planesGuardadosNotifier.value[idxPlan];
    var nuevosPuntos = List<PuntoItinerario>.from(planOriginal.puntos);
    var nuevosTramos = planOriginal.tramos;

    if (indiceDestino != null &&
        nuevaParada != null &&
        indiceDestino >= 0 &&
        (indiceDestino + 1) < nuevosPuntos.length) {
      nuevosPuntos[indiceDestino + 1] = nuevaParada;
      nuevosTramos = const [];
    }

    final actualizado = planOriginal.copyWith(
      puntos: nuevosPuntos,
      tramos: nuevosTramos,
      resumenIA: nuevoResumenIA ?? planOriginal.resumenIA,
      climaAlCrear: nuevoClimaBase ?? planOriginal.climaAlCrear,
    );

    final listaNueva = List<ItinerarioViaje>.from(planesGuardadosNotifier.value);
    listaNueva[idxPlan] = actualizado;
    await _persistirPlanesGuardados(listaNueva);

    if (itinerarioNotifier.value?.id == planId) {
      itinerarioNotifier.value = actualizado;
      await guardarItinerario();
    }
    return actualizado;
  }

  /// Guarda el itinerario activo en la biblioteca con un nombre personalizado.
  Future<void> guardarPlanActualConNombre(String nombrePlan) async {
    await cargarPlanesGuardados();
    final actual = itinerarioNotifier.value;
    if (actual == null) return;
    final titulo = nombrePlan.trim().isEmpty ? actual.titulo : nombrePlan.trim();
    final planGuardado = actual.copyWith(titulo: titulo);
    itinerarioNotifier.value = planGuardado;
    await guardarItinerario();

    final existentes = planesGuardadosNotifier.value
        .where((p) => p.id != planGuardado.id)
        .toList();
    await _persistirPlanesGuardados([planGuardado, ...existentes]);
  }

  /// Carga un plan guardado previamente como itinerario activo.
  Future<void> abrirPlanGuardado(ItinerarioViaje plan) async {
    itinerarioNotifier.value = plan;
    estadoCalculoNotifier.value =
        plan.tieneRutas ? EstadoCalculo.completado : EstadoCalculo.inactivo;
    await guardarItinerario();
  }

  /// Elimina un plan de la biblioteca de planes guardados.
  Future<void> eliminarPlanGuardado(String id) async {
    final filtrados =
        planesGuardadosNotifier.value.where((p) => p.id != id).toList();
    await _persistirPlanesGuardados(filtrados);
  }

  /// Guarda el itinerario activo en la capa de persistencia
  Future<void> guardarItinerario() async {
    final it = itinerarioNotifier.value;
    if (it == null) return;
    try {
      await _persistencia.guardarJson(_claveItinerario, it.toJson());
    } catch (e) {
      debugPrint('[ItinerarioService] Error al guardar: $e');
    }
  }

  /// Cambia el título del itinerario
  void cambiarTitulo(String nuevoTitulo) {
    final it = itinerarioNotifier.value;
    if (it == null) return;
    itinerarioNotifier.value = it.copyWith(titulo: nuevoTitulo);
  }

  // ─────────────────────────────────────────────────
  // Gestión del origen
  // ─────────────────────────────────────────────────

  /// Establece el punto de origen del itinerario
  void establecerOrigen(PuntoItinerario origen) {
    final it = itinerarioNotifier.value;
    if (it == null) return;
    final nuevosPuntos = [origen, ...it.destinos];
    itinerarioNotifier.value = it.copyWith(
      puntos: nuevosPuntos,
      tramos: [], // rutas invalidadas
    );
    estadoCalculoNotifier.value = EstadoCalculo.inactivo;
  }

  // ─────────────────────────────────────────────────
  // Gestión de destinos
  // ─────────────────────────────────────────────────

  /// Agrega un destino al final del itinerario
  void agregarDestino(PuntoItinerario destino) {
    final it = itinerarioNotifier.value;
    if (it == null) return;
    // No permitir duplicados
    if (it.puntos.any((p) => p.id == destino.id)) return;
    itinerarioNotifier.value = it.copyWith(
      puntos: [...it.puntos, destino],
      tramos: [],
    );
    estadoCalculoNotifier.value = EstadoCalculo.inactivo;
  }

  /// Elimina un destino por ID (el origen no puede eliminarse desde aquí)
  void eliminarDestino(String id) {
    final it = itinerarioNotifier.value;
    if (it == null) return;
    // puntos[0] es el origen; solo eliminamos si index > 0
    final nuevosPuntos = it.puntos.where((p) => p.id != id).toList();
    if (nuevosPuntos.length == it.puntos.length) return; // no encontrado
    itinerarioNotifier.value = it.copyWith(
      puntos: nuevosPuntos,
      tramos: [],
    );
    estadoCalculoNotifier.value = EstadoCalculo.inactivo;
  }

  /// Reordena destinos (no afecta al origen en posición 0).
  ///
  /// [indiceAntiguo] y [indiceNuevo] son índices dentro de [destinos]
  /// (no incluyen el origen).
  void reordenarDestinos(int indiceAntiguo, int indiceNuevo) {
    final it = itinerarioNotifier.value;
    if (it == null) return;
    final destinos = [...it.destinos];
    if (indiceAntiguo < 0 ||
        indiceNuevo < 0 ||
        indiceAntiguo >= destinos.length ||
        indiceNuevo >= destinos.length) {
      return;
    }

    final item = destinos.removeAt(indiceAntiguo);
    destinos.insert(indiceNuevo, item);
    itinerarioNotifier.value = it.copyWith(
      puntos: [it.origen!, ...destinos],
      tramos: [],
    );
    estadoCalculoNotifier.value = EstadoCalculo.inactivo;
  }

  // ─────────────────────────────────────────────────
  // Cálculo de rutas
  // ─────────────────────────────────────────────────

  /// Calcula todos los tramos del itinerario consultando OSRM.
  /// Los tramos con error usarán ruta simulada (línea recta).
  Future<void> calcularRutas() async {
    final it = itinerarioNotifier.value;
    if (it == null || it.puntos.length < 2) return;

    estadoCalculoNotifier.value = EstadoCalculo.calculando;
    mensajeCalculoNotifier.value = 'Conectando con OSRM…';

    final tramos = <TramoRuta>[];
    bool haySimulados = false;

    for (int i = 0; i < it.puntos.length - 1; i++) {
      final origen = it.puntos[i];
      final destino = it.puntos[i + 1];
      mensajeCalculoNotifier.value =
          'Calculando tramo ${i + 1} de ${it.puntos.length - 1}…';

      final tramo = await _osrm.calcularTramo(
        origen: origen,
        destino: destino,
        color: colorParaTramo(i),
      );
      tramos.add(tramo);
      if (tramo.esSimulado) haySimulados = true;
    }

    itinerarioNotifier.value = it.copyWith(tramos: tramos);
    estadoCalculoNotifier.value = haySimulados
        ? EstadoCalculo.errorParcial
        : EstadoCalculo.completado;
    mensajeCalculoNotifier.value = '';

    // Persistir automáticamente al calcular y sincronizar si está en planes guardados
    await guardarItinerario();
    final actual = itinerarioNotifier.value;
    if (actual != null &&
        planesGuardadosNotifier.value.any((p) => p.id == actual.id)) {
      final actualizados = planesGuardadosNotifier.value
          .map((p) => p.id == actual.id ? actual : p)
          .toList();
      await _persistirPlanesGuardados(actualizados);
    }
  }
}
