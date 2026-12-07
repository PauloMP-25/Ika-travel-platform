import 'dart:io';
import 'interfaz.dart';

/// Implementación de almacenamiento para Android/iOS/Desktop usando dart:io.
/// Guarda JSON en el directorio temporal del sistema.
///
/// LIMITACIÓN CONOCIDA: En producción mobile se recomienda usar path_provider
/// para obtener el directorio de documentos del usuario. El directorio temporal
/// puede ser purgado por el SO en condiciones de memoria baja.
/// Para habilitar path_provider en Windows se necesita Developer Mode activo.
class AlmacenamientoIo implements GestorAlmacenamiento {
  Future<Directory> _directorioPersistente() async {
    final temp = Directory.systemTemp;
    if (Platform.isAndroid) {
      try {
        final filesDir = Directory(
          '${temp.parent.path}${Platform.pathSeparator}files',
        );
        if (!await filesDir.exists()) {
          await filesDir.create(recursive: true);
        }
        return filesDir;
      } catch (_) {
        // Fallback al directorio temporal si no hay permiso en el directorio padre
      }
    }
    return temp;
  }

  Future<File> _archivo(String clave) async {
    final dir = await _directorioPersistente();
    return File('${dir.path}${Platform.pathSeparator}ika_travel_$clave.json');
  }

  File _archivoTempLegacy(String clave) {
    final dir = Directory.systemTemp;
    return File('${dir.path}${Platform.pathSeparator}ika_travel_$clave.json');
  }

  @override
  Future<String?> leer(String clave) async {
    try {
      final f = await _archivo(clave);
      if (await f.exists()) return await f.readAsString();
      if (Platform.isAndroid) {
        final legacy = _archivoTempLegacy(clave);
        if (await legacy.exists()) return await legacy.readAsString();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> escribir(String clave, String valor) async {
    try {
      final f = await _archivo(clave);
      await f.writeAsString(valor);
    } catch (_) {}
  }

  @override
  Future<void> eliminar(String clave) async {
    try {
      final f = await _archivo(clave);
      if (await f.exists()) await f.delete();
      if (Platform.isAndroid) {
        final legacy = _archivoTempLegacy(clave);
        if (await legacy.exists()) await legacy.delete();
      }
    } catch (_) {}
  }
}

/// Factor de creación para importación condicional
GestorAlmacenamiento crearAlmacenamiento() => AlmacenamientoIo();
