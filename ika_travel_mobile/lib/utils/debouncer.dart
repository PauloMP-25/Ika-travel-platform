import 'dart:async';

import 'package:flutter/foundation.dart';

/// Retrasa una acción hasta que la persona deja de escribir.
///
/// Sin esto, un buscador lanza una petición por cada tecla: escribir "Paracas"
/// son siete viajes al servidor de los que solo importa el último. Con 350 ms
/// se manda uno solo y la lista no parpadea mientras se teclea.
class Debouncer {
  final int milisegundos;
  Timer? _temporizador;

  Debouncer({this.milisegundos = 350});

  /// Programa [accion]. Si se vuelve a llamar antes de que pase el tiempo,
  /// la anterior se descarta.
  void ejecutar(VoidCallback accion) {
    _temporizador?.cancel();
    _temporizador = Timer(Duration(milliseconds: milisegundos), accion);
  }

  /// Cancela lo pendiente. Hay que llamarlo desde el `dispose` de la pantalla:
  /// si no, el temporizador dispara sobre un widget ya desmontado y la app
  /// revienta con "setState() called after dispose()".
  void cancelar() {
    _temporizador?.cancel();
    _temporizador = null;
  }
}
