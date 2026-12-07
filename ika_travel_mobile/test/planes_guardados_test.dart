import 'package:flutter_test/flutter_test.dart';
import 'package:ika_travel_mobile/models/itinerario_modelo.dart';
import 'package:ika_travel_mobile/services/itinerario_service.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('ItinerarioViaje serializa y deserializa horarioSugerido, objetos y resumenIA', () {
    final punto = PuntoItinerario(
      id: 'huacachina',
      nombre: 'Oasis de Huacachina',
      descripcion: 'Dunas y tubulares',
      coordenadas: const LatLng(-14.08759, -75.76306),
      horarioSugerido: 'Tarde • 14:00 - 17:30',
      objetosRecomendados: const ['Lentes de sol', 'Zapatillas cerradas'],
    );
    final original = ItinerarioViaje(
      id: 'plan_1',
      titulo: 'Mi Sábado en Ica',
      puntos: [DestinosPredefinidos.origenPredeterminado, punto],
      fechaCreacion: DateTime(2026, 12, 7, 10, 0),
      resumenIA: 'Clima ideal para visitar Huacachina por la tarde.',
    );

    final reconstruido = ItinerarioViaje.fromJson(original.toJson());
    expect(reconstruido.titulo, 'Mi Sábado en Ica');
    expect(reconstruido.resumenIA, contains('Huacachina'));
    expect(reconstruido.destinos.first.horarioSugerido, 'Tarde • 14:00 - 17:30');
    expect(reconstruido.destinos.first.objetosRecomendados, hasLength(2));
  });

  test('ItinerarioService crea, guarda, reabre y elimina un plan desde IA', () async {
    final service = ItinerarioService();
    final destinos = [
      const PuntoItinerario(
        id: 'ballestas',
        nombre: 'Islas Ballestas',
        descripcion: 'Mañana',
        coordenadas: LatLng(-13.8341, -76.2488),
      ),
      const PuntoItinerario(
        id: 'huacachina',
        nombre: 'Huacachina',
        descripcion: 'Tarde',
        coordenadas: LatLng(-14.08759, -75.76306),
      ),
      const PuntoItinerario(
        id: 'tacama',
        nombre: 'Bodega Tacama',
        descripcion: 'Noche',
        coordenadas: LatLng(-14.00175, -75.71683),
      ),
    ];

    final creado = await service.crearYGuardarPlanDesdeIA(
      nombrePlan: 'Ruta 3 Paradas Test',
      destinos: destinos,
      resumenIA: 'Narrativa IA guardada',
    );

    expect(creado.titulo, 'Ruta 3 Paradas Test');
    expect(creado.destinos.length, 3);
    expect(service.planesGuardados.any((p) => p.id == creado.id), isTrue);

    await service.abrirPlanGuardado(creado);
    expect(service.itinerario?.id, creado.id);

    final actualizado = await service.actualizarPlanGuardado(
      planId: creado.id,
      indiceDestino: 0,
      nuevaParada: const PuntoItinerario(
        id: 'museo',
        nombre: 'Museo Regional de Ica',
        descripcion: 'Alternativa segura',
        coordenadas: LatLng(-14.0869, -75.7297),
      ),
      nuevoResumenIA: 'Re-evaluación IA actualizada',
      nuevoClimaBase: const {'temperatura': 30, 'viento': 38},
    );
    expect(actualizado, isNotNull);
    expect(actualizado!.destinos.first.nombre, 'Museo Regional de Ica');
    expect(actualizado.resumenIA, 'Re-evaluación IA actualizada');
    expect(actualizado.climaAlCrear?['viento'], 38);

    await service.eliminarPlanGuardado(creado.id);
    expect(service.planesGuardados.any((p) => p.id == creado.id), isFalse);
  });
}
