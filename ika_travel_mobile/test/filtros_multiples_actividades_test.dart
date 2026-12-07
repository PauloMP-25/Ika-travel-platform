import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ika_travel_mobile/models/filtros_actividades.dart';
import 'package:ika_travel_mobile/models/lugar_modelo.dart';
import 'package:ika_travel_mobile/screens/pantalla_actividades.dart';

LugarIca _lugar(
  String id,
  String nombre, {
  required String distrito,
  required List<String> categorias,
  String descripcion = '',
}) {
  return LugarIca(
    id: id,
    nombre: nombre,
    distrito: distrito,
    categorias: categorias,
    descripcion: descripcion,
  );
}

void main() {
  final lugares = [
    _lugar(
      '1',
      'Oasis de Huacachina',
      distrito: 'Ica',
      categorias: ['Aventura', 'Naturaleza', 'Desierto'],
    ),
    _lugar(
      '2',
      'Islas Ballestas',
      distrito: 'Paracas',
      categorias: ['Naturaleza', 'Fauna'],
    ),
    _lugar(
      '3',
      'Bodega Tacama',
      distrito: 'Ica',
      categorias: ['Gastronomía y vino', 'Tradición'],
      descripcion: 'Viñedos y gastronomía de Ica.',
    ),
    _lugar(
      '4',
      'Pueblo de Cachiche',
      distrito: 'Ica',
      categorias: ['Cultural', 'Historia'],
    ),
  ];

  List<String> nombresFiltrados(FiltrosActividades<LugarIca> filtros) =>
      lugares.where(filtros.coincide).map((lugar) => lugar.nombre).toList();

  group('Filtros múltiples de Actividades', () {
    test('una sola categoría devuelve solo sus lugares', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura');

      expect(nombresFiltrados(filtros), ['Oasis de Huacachina']);
    });

    test('dos categorías se combinan con lógica OR', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural');

      expect(nombresFiltrados(filtros), [
        'Oasis de Huacachina',
        'Pueblo de Cachiche',
      ]);
    });

    test('tres o más categorías se combinan con lógica OR', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural')
        ..alternar(FiltrosActividades.categoria, 'Naturaleza');

      expect(nombresFiltrados(filtros), [
        'Oasis de Huacachina',
        'Islas Ballestas',
        'Pueblo de Cachiche',
      ]);
    });

    test('categorías y zona se combinan con lógica AND', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural')
        ..alternar(FiltrosActividades.zona, 'Ica');

      expect(nombresFiltrados(filtros), [
        'Oasis de Huacachina',
        'Pueblo de Cachiche',
      ]);
    });

    test('categorías, zona, tipo y búsqueda se combinan entre sí', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural')
        ..alternar(FiltrosActividades.zona, 'Ica')
        ..alternar(FiltrosActividades.tipo, 'Historia');

      expect(nombresFiltrados(filtros), ['Pueblo de Cachiche']);

      filtros.definirTextoBusqueda('Cachiche');
      expect(nombresFiltrados(filtros), ['Pueblo de Cachiche']);

      filtros.definirTextoBusqueda('Ballestas');
      expect(nombresFiltrados(filtros), isEmpty);
    });

    test('desmarcar una opción conserva las demás selecciones', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural')
        ..alternar(FiltrosActividades.zona, 'Ica');

      filtros.alternar(FiltrosActividades.categoria, 'Aventura');

      expect(
        filtros.seleccionados(FiltrosActividades.categoria),
        {'Cultural'},
      );
      expect(filtros.seleccionados(FiltrosActividades.zona), {'Ica'});
      expect(nombresFiltrados(filtros), ['Pueblo de Cachiche']);
    });

    test('limpiar un grupo equivale a seleccionar Todas', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural');

      filtros.limpiarGrupo(FiltrosActividades.categoria);
      expect(filtros.seleccionados(FiltrosActividades.categoria), isEmpty);
      expect(nombresFiltrados(filtros), hasLength(4));

      filtros.alternar(FiltrosActividades.zona, 'Paracas');
      expect(nombresFiltrados(filtros), ['Islas Ballestas']);
    });

    test('limpiar todos los filtros restaura el listado completo', () {
      final filtros = FiltrosActividades.paraLugares()
        ..alternar(FiltrosActividades.categoria, 'Aventura')
        ..alternar(FiltrosActividades.categoria, 'Cultural')
        ..alternar(FiltrosActividades.zona, 'Ica')
        ..alternar(FiltrosActividades.tipo, 'Desierto')
        ..definirTextoBusqueda('Ica');

      expect(filtros.hayFiltros, isTrue);

      filtros.limpiarTodo();

      expect(filtros.hayFiltros, isFalse);
      expect(filtros.textoBusqueda, isEmpty);
      expect(nombresFiltrados(filtros), hasLength(4));
    });

    test('la búsqueda sigue funcionando y es insensible a acentos', () {
      final filtros = FiltrosActividades.paraLugares()
        ..definirTextoBusqueda('gastronomia');

      expect(nombresFiltrados(filtros), ['Bodega Tacama']);
    });

    test('los tipos se derivan de las categorías secundarias', () {
      final filtros = FiltrosActividades.paraLugares();

      expect(
        filtros.valoresDe(lugares.first, FiltrosActividades.tipo),
        ['Desierto'],
      );
      expect(
        filtros.opciones(FiltrosActividades.zona, lugares),
        ['Ica', 'Paracas'],
      );
    });

    test('se pueden agregar nuevos grupos sin cambiar la lógica', () {
      final filtros = FiltrosActividades<String>(
        extractores: {
          'duracion': (valor) => [valor],
          FiltrosActividades.texto: (valor) => [valor],
        },
      )..alternar('duracion', 'Corta');

      expect(filtros.coincide('Corta'), isTrue);
      expect(filtros.coincide('Larga'), isFalse);
    });
  });

  testWidgets(
    'la vista permite selección múltiple, desmarcar y limpiar filtros',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: PantallaActividades()),
      );
      await tester.pumpAndSettle();

      // Sin backend se usa el catálogo local de Ica (12 lugares).
      expect(find.text('12 lugares en Ica'), findsOneWidget);
      expect(find.text('Oasis de Huacachina'), findsOneWidget);

      Future<void> tocar(Key clave) async {
        final finder = find.byKey(clave);
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      // Los filtros empiezan plegados: ocupaban casi una cuarta parte de la
      // pantalla antes de que se viera la primera actividad. Hay que abrirlos.
      expect(find.byKey(const ValueKey('filtro_categoria_Aventura')),
          findsNothing,
          reason: 'los filtros deben empezar plegados');
      await tocar(const Key('alternar_filtros'));

      await tocar(const ValueKey('filtro_categoria_Aventura'));
      expect(find.text('3 lugares en Ica'), findsOneWidget);
      expect(find.text('Oasis de Huacachina'), findsOneWidget);
      expect(find.text('Plaza de Armas de Ica'), findsNothing);

      await tocar(const ValueKey('filtro_categoria_Cultural'));
      expect(find.text('8 lugares en Ica'), findsOneWidget);
      expect(find.text('Playa Roja'), findsNothing);

      await tocar(const ValueKey('filtro_categoria_Aventura'));
      expect(find.text('5 lugares en Ica'), findsOneWidget);
      expect(find.text('Oasis de Huacachina'), findsNothing);
      expect(find.text('Plaza de Armas de Ica'), findsOneWidget);

      await tocar(const Key('limpiar_filtros'));
      expect(find.text('12 lugares en Ica'), findsOneWidget);
      expect(find.text('Oasis de Huacachina'), findsOneWidget);
    },
  );
}
