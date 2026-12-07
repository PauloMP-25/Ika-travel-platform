import 'package:flutter/material.dart';

import 'tema_admin.dart';

/// Piezas que se repiten en las pantallas del panel: tarjetas, indicadores,
/// distintivos de estado y barras comparativas.
///
/// En el diseño de Figma los indicadores van en una fila de seis. En un
/// teléfono no caben: aquí se muestran en una fila con desplazamiento
/// horizontal, que conserva el orden y la comparación de un vistazo.

/// Cabecera de una pantalla del panel: título, bajada y acciones.
class CabeceraAdmin extends StatelessWidget {
  final String titulo;
  final String? bajada;
  final List<Widget> acciones;

  const CabeceraAdmin({
    super.key,
    required this.titulo,
    this.bajada,
    this.acciones = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: TemaAdmin.tituloPantalla),
        if (bajada != null) ...[
          const SizedBox(height: 4),
          Text(bajada!, style: TemaAdmin.subtituloPantalla),
        ],
        if (acciones.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: acciones),
        ],
      ],
    );
  }
}

/// Tarjeta blanca con borde, el contenedor base de todo el panel.
class TarjetaAdmin extends StatelessWidget {
  final String? titulo;
  final String? bajada;
  final Widget? accion;
  final Widget hijo;
  final EdgeInsets relleno;

  const TarjetaAdmin({
    super.key,
    this.titulo,
    this.bajada,
    this.accion,
    required this.hijo,
    this.relleno = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: TemaAdmin.decoracionTarjeta,
      padding: relleno,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titulo != null) ...[
            Row(
              children: [
                Expanded(child: Text(titulo!, style: TemaAdmin.tituloSeccion)),
                if (accion != null) accion!,
              ],
            ),
            if (bajada != null) ...[
              const SizedBox(height: 3),
              Text(bajada!, style: TemaAdmin.etiqueta),
            ],
            const SizedBox(height: 12),
          ],
          hijo,
        ],
      ),
    );
  }
}

/// Indicador clave: código, variación, cifra, nombre y meta.
class IndicadorAdmin extends StatelessWidget {
  final String codigo;
  final String? variacion;
  final bool variacionBuena;
  final String cifra;
  final String nombre;
  final String? meta;

  const IndicadorAdmin({
    super.key,
    required this.codigo,
    this.variacion,
    this.variacionBuena = true,
    required this.cifra,
    required this.nombre,
    this.meta,
  });

  @override
  Widget build(BuildContext context) {
    final colorVar = variacionBuena ? TemaAdmin.verde : TemaAdmin.rojo;
    final fondoVar = variacionBuena ? TemaAdmin.verdeSuave : TemaAdmin.rojoSuave;

    return Container(
      width: 166,
      decoration: TemaAdmin.decoracionTarjeta,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  codigo,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: TemaAdmin.textoTenue,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              if (variacion != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: fondoVar,
                    borderRadius: BorderRadius.circular(TemaAdmin.radioChip),
                  ),
                  child: Text(
                    variacion!,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: colorVar,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(cifra, style: TemaAdmin.cifra),
          ),
          const SizedBox(height: 4),
          Flexible(
            child: Text(
              nombre,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: TemaAdmin.textoSuave),
            ),
          ),
          if (meta != null) ...[
            const SizedBox(height: 6),
            Text(
              meta!,
              style: const TextStyle(
                fontSize: 10.5,
                color: TemaAdmin.verde,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Fila de indicadores con desplazamiento lateral.
class FilaIndicadores extends StatelessWidget {
  final List<Widget> indicadores;

  const FilaIndicadores({super.key, required this.indicadores});

  @override
  Widget build(BuildContext context) {
    // Alto holgado: con la letra del sistema al 145 % la tarjeta crece, y un
    // alto fijo justo la recortaba por abajo.
    return SizedBox(
      height: 158,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: indicadores.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) => indicadores[i],
      ),
    );
  }
}

/// Distintivo de estado: verificado, por verificar, enviada, programada...
class DistintivoAdmin extends StatelessWidget {
  final String texto;
  final Color color;
  final Color fondo;
  final IconData? icono;

  const DistintivoAdmin({
    super.key,
    required this.texto,
    required this.color,
    required this.fondo,
    this.icono,
  });

  factory DistintivoAdmin.exito(String texto, {IconData? icono}) =>
      DistintivoAdmin(
        texto: texto,
        color: TemaAdmin.verde,
        fondo: TemaAdmin.verdeSuave,
        icono: icono ?? Icons.check_circle_outline_rounded,
      );

  factory DistintivoAdmin.aviso(String texto, {IconData? icono}) =>
      DistintivoAdmin(
        texto: texto,
        color: TemaAdmin.ambar,
        fondo: TemaAdmin.ambarSuave,
        icono: icono ?? Icons.warning_amber_rounded,
      );

  factory DistintivoAdmin.peligro(String texto, {IconData? icono}) =>
      DistintivoAdmin(
        texto: texto,
        color: TemaAdmin.rojo,
        fondo: TemaAdmin.rojoSuave,
        icono: icono,
      );

  factory DistintivoAdmin.neutro(String texto, {IconData? icono}) =>
      DistintivoAdmin(
        texto: texto,
        color: TemaAdmin.textoSuave,
        fondo: TemaAdmin.separador,
        icono: icono,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(TemaAdmin.radioChip),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[
            Icon(icono, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            texto,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Barra comparativa horizontal: nombre, barra y valor a la derecha.
class BarraComparativa extends StatelessWidget {
  final String nombre;
  final int valor;
  final int maximo;
  final int? valorSecundario;
  final Color color;
  final Color colorSecundario;

  const BarraComparativa({
    super.key,
    required this.nombre,
    required this.valor,
    required this.maximo,
    this.valorSecundario,
    this.color = TemaAdmin.naranja,
    this.colorSecundario = TemaAdmin.turquesa,
  });

  @override
  Widget build(BuildContext context) {
    final fraccion = maximo <= 0 ? 0.0 : (valor / maximo).clamp(0.0, 1.0);
    final fraccion2 = (maximo <= 0 || valorSecundario == null)
        ? 0.0
        : (valorSecundario! / maximo).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: TemaAdmin.texto),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$valor',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: TemaAdmin.texto,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          LayoutBuilder(
            builder: (context, c) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _barra(c.maxWidth * fraccion, color),
                if (valorSecundario != null) ...[
                  const SizedBox(height: 3),
                  _barra(c.maxWidth * fraccion2, colorSecundario),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _barra(double ancho, Color c) => Container(
        height: 7,
        width: ancho < 3 ? 3 : ancho,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(4),
        ),
      );
}

/// Aviso en franja, como el de "3 fichas llevan más de 30 días sin revisión".
class AvisoAdmin extends StatelessWidget {
  final String titulo;
  final String? detalle;
  final Color color;
  final Color fondo;
  final IconData icono;
  final Widget? accion;

  const AvisoAdmin({
    super.key,
    required this.titulo,
    this.detalle,
    this.color = TemaAdmin.ambar,
    this.fondo = TemaAdmin.ambarSuave,
    this.icono = Icons.warning_amber_rounded,
    this.accion,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(TemaAdmin.radio),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icono, size: 17, color: color),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                    if (detalle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        detalle!,
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: TemaAdmin.textoSuave,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (accion != null) ...[
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: accion!),
          ],
        ],
      ),
    );
  }
}

/// Fila de dato: etiqueta a la izquierda, valor a la derecha.
class FilaDato extends StatelessWidget {
  final String etiqueta;
  final String valor;
  final Color? colorValor;

  const FilaDato({
    super.key,
    required this.etiqueta,
    required this.valor,
    this.colorValor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(etiqueta, style: TemaAdmin.etiqueta)),
          const SizedBox(width: 10),
          // Flexible + alineado a la derecha: un valor largo, como la URL del
          // servidor, parte en varias líneas en vez de salirse de la tarjeta.
          Flexible(
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: TemaAdmin.dato.copyWith(color: colorValor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón principal naranja del panel.
class BotonAdmin extends StatelessWidget {
  final String texto;
  final IconData? icono;
  final VoidCallback? onTap;
  final Color color;

  const BotonAdmin({
    super.key,
    required this.texto,
    this.icono,
    this.onTap,
    this.color = TemaAdmin.naranja,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[
            Icon(icono, size: 16),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              texto,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón secundario de contorno.
class BotonAdminSecundario extends StatelessWidget {
  final String texto;
  final IconData? icono;
  final VoidCallback? onTap;

  const BotonAdminSecundario({
    super.key,
    required this.texto,
    this.icono,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: TemaAdmin.texto,
        side: const BorderSide(color: TemaAdmin.borde),
        backgroundColor: TemaAdmin.tarjeta,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TemaAdmin.radio - 2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[
            Icon(icono, size: 15, color: TemaAdmin.textoSuave),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              texto,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Aviso de que una sección aún no tiene datos reales detrás.
///
/// El panel muestra el diseño completo para poder evaluarlo, pero marcar lo
/// que es demostración evita que nadie lea esas cifras como reales.
class AvisoDemostracion extends StatelessWidget {
  final String queFalta;

  const AvisoDemostracion({super.key, required this.queFalta});

  @override
  Widget build(BuildContext context) {
    return AvisoAdmin(
      icono: Icons.science_outlined,
      color: TemaAdmin.azul,
      fondo: TemaAdmin.azulSuave,
      titulo: 'Datos de demostración',
      detalle: 'Esta sección muestra el diseño con datos de ejemplo. '
          '$queFalta',
    );
  }
}
