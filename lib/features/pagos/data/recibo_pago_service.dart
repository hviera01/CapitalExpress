import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/models/pago_model.dart';
import '../../../core/models/prestamo_model.dart';
import '../../../core/utils/cuotas_calculos.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/recibo_fecha_utils.dart';
import '../../../core/widgets/pdf_preview_screen.dart';

/// Recibo de abono (reimprimir), mismo contenido y orden que
/// ReciboHelper.generarReciboPDF en el sistema viejo (ticket termico
/// 80mm): lugar, prestamo, fechas de inicio/cancelacion proyectada,
/// cliente, abono, desglose cuota/mora, saldo anterior/nuevo, proxima
/// fecha, cobrador -- para que el recibo reimpreso sea igual al que
/// salio impreso quando se registro el pago originalmente.
const _formatoTermica80 = PdfPageFormat(204, double.infinity,
    marginTop: 32, marginBottom: 20, marginLeft: 6, marginRight: 6);

final _temaRecibo = pw.ThemeData(textAlign: pw.TextAlign.center);

class ReciboPagoService {
  /// En Android abre directo el panel de compartir (ahi es donde
  /// aparece RawBT para imprimir por Bluetooth); en Web/Windows abre la
  /// vista previa normal con imprimir/compartir/descargar. Ver
  /// mostrarOCompartirRecibo.
  static Future<void> mostrarVistaPrevia(BuildContext context, PagoModel p) {
    return mostrarOCompartirRecibo(
      context,
      titulo: 'Recibo de Abono',
      nombreArchivo: 'recibo_abono_${p.numeroPrestamo}.pdf',
      generar: () => generar(p),
    );
  }

  @visibleForTesting
  static Future<Uint8List> generar(PagoModel p) async {
    PrestamoModel? prestamo;
    if (p.prestamoId.isNotEmpty) {
      final doc =
          await FirebaseFirestore.instance.collection('prestamos').doc(p.prestamoId).get();
      if (doc.exists) prestamo = PrestamoModel.fromDoc(doc);
    }

    final fecha = p.fechaPago?.toDate() ?? DateTime.now();
    // Si la "proxima cuota pendiente" es la misma que quedo parcial con
    // este abono y su vencimiento ya paso (ej. cuota del dia 4, se paga
    // parcial el dia 8), no tiene sentido imprimir esa fecha vencida --
    // se muestra la proxima fecha real DESPUES de hoy, la proxima vez
    // que el cobrador pasaria.
    final proximo = p.proximaFechaProgramada != null
        ? proximaFechaVisitaDespuesDe(p.proximaFechaProgramada!.toDate(), p.plazo, fecha)
        : null;
    final montoPagado = p.total;
    // Igual formula que obtenerDatosReciboPago en el sistema viejo: el
    // saldo de ANTES de este pago se reconstruye sumando lo que ya se
    // resto (saldoRestante + lo que se pago ahora).
    final saldoAnterior = (p.saldoRestante ?? 0) + montoPagado;
    final saldoAntesDeMora = (saldoAnterior - p.mora).clamp(0.0, double.infinity);
    final nuevoSaldo = p.saldoRestante ?? (saldoAnterior - montoPagado).clamp(0.0, double.infinity);

    String? fechaInicioTexto;
    String? fechaCancelacionTexto;
    int? cuotasTotales;
    if (prestamo != null) {
      cuotasTotales = prestamo.cuotas;
      final inicio = prestamo.fecha?.toDate();
      if (inicio != null) {
        fechaInicioTexto = fechaCorta(inicio);
        if (prestamo.cuotas > 0) {
          fechaCancelacionTexto =
              fechaCorta(calcularFechaCuota(inicio, prestamo.plazo, prestamo.cuotas));
        }
      }
    }

    // La impresora termica no tiene el glifo de "✓" (sale como un
    // cuadro/caracter incompatible) -- se saca solo para el recibo
    // impreso, el check normal en pantalla no se toca.
    final descripcionCuotasPdf = p.descripcionCuotas.replaceAll(' ✓', '');
    final cuotaMostrar =
        (descripcionCuotasPdf.isNotEmpty && cuotasTotales != null && cuotasTotales > 0)
            ? '$descripcionCuotasPdf de $cuotasTotales'
            : descripcionCuotasPdf;

    final ahora = DateTime.now();

    // PdfVersion.pdf_1_4 fuerza la tabla xref clasica (texto plano) en
    // vez de la xref COMPRIMIDA que usa por defecto la libreria desde
    // PDF 1.5 -- el parser de PDF de RawBT (y el de varias apps chicas
    // de impresion termica por Bluetooth) no la soporta: el recibo
    // "carga" en RawBT pero nunca llega a imprimir nada, sin ningun
    // error visible. Confirmado generando el PDF real: sin esto el
    // archivo trae un objeto `/Type/XRef` con `/Filter/FlateDecode`.
    final pdf = pw.Document(version: PdfVersion.pdf_1_4);
    pdf.addPage(
      // Ancho = area imprimible real de la termica de 80mm (72mm = 204pt)
      // con margenes laterales minimos: RawBT puede imprimir el PDF a
      // tamaño real (sin escalar), y con el ancho viejo de 189pt + 15 de
      // margen el recibo salia chico y pegado a la izquierda. Asi llena
      // el papel en cualquiera de los dos modos de RawBT. Alto infinito:
      // la pagina mide lo que mide el contenido. El margen superior de
      // 32 es porque la termica recorta lo primero que imprime.
      pw.Page(
        pageFormat: _formatoTermica80,
        theme: _temaRecibo,
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // Nombre grande + sufijo legal chico, igual que ya funciona
            // bien en el recibo de prestamo (ver recibo_prestamo_service.dart).
            pw.Center(
              child: pw.Text('SIEG',
                  style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold)),
            ),
            pw.Center(child: pw.Text('S. DE R.L. DE C.V.', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text('[ COPIA ]', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1.5),
            if (p.lugar.isNotEmpty)
              pw.Center(child: pw.Text(p.lugar, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.Center(
                child: pw.Text('Prestamo N° ${p.numeroPrestamo}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            if (fechaInicioTexto != null)
              pw.Center(child: pw.Text('Inicio: $fechaInicioTexto', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            if (fechaCancelacionTexto != null)
              pw.Center(
                  child: pw.Text('Cancelación prog.: $fechaCancelacionTexto',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.Center(
                child: pw.Text('Doc ${fechaHoraCorta(fecha).replaceAll('/', '')}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.SizedBox(height: 6),
            pw.Center(
                child: pw.Text('Sr(a) ${p.clienteNombre.toUpperCase()}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.SizedBox(height: 8),
            pw.Center(child: pw.Text('Abono', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.SizedBox(height: 2),
            pw.Center(
                child: pw.Text(formatearLempiras(montoPagado),
                    style: pw.TextStyle(fontSize: 19, fontWeight: pw.FontWeight.bold))),
            pw.SizedBox(height: 6),
            if (cuotaMostrar.isNotEmpty)
              pw.Center(child: pw.Text(cuotaMostrar, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1.5),
            if (cuotaMostrar.isNotEmpty) ...[
              pw.Text('Cuotas:',
                  textAlign: pw.TextAlign.left,
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
              pw.Text(cuotaMostrar,
                  textAlign: pw.TextAlign.left,
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
            ],
            _fila('Fecha', fechaHoraCorta(fecha)),
            _fila('Saldo anterior', formatearLempiras(saldoAntesDeMora)),
            if (p.mora > 0) ...[
              _fila('Mora aplicada', formatearLempiras(p.mora)),
              _fila('Saldo con mora', formatearLempiras(saldoAnterior)),
            ],
            _fila('Abono', formatearLempiras(montoPagado)),
            // El desglose "aplicado a cuota/mora" solo tiene sentido
            // mencionarlo cuando de verdad hubo mora de por medio -- si
            // no hay mora, "Aplicado a cuota" es lo mismo que "Abono" y
            // "Aplicado a mora: L.0.00" solo genera confusion.
            if (p.mora > 0) ...[
              _fila('Aplicado a cuota', formatearLempiras(p.monto)),
              _fila('Aplicado a mora', formatearLempiras(p.mora)),
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 3),
                child: pw.Text(
                  'Se tomaron ${formatearLempiras(p.monto)} para la cuota y ${formatearLempiras(p.mora)} de mora.',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
                ),
              ),
            ],
            pw.SizedBox(height: 5),
            pw.Divider(thickness: 1.5),
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Saldo pendiente:',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                pw.Text(formatearLempiras(nuevoSaldo),
                    style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.SizedBox(height: 8),
            if (proximo != null) ...[
              pw.Center(child: pw.Text('Próxima fecha de pago:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
              pw.Center(child: pw.Text(fechaCorta(proximo), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10))),
              pw.SizedBox(height: 6),
            ],
            pw.Center(child: pw.Text('Cobrado por:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
            pw.Center(
                child: pw.Text(p.nombreCobrador.isEmpty ? 'Sin asignar' : p.nombreCobrador,
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1.5),
            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text(fechaHoraConSegundos(ahora), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
            pw.SizedBox(height: 6),
            pw.Center(
                child: pw.Text('CONSERVE ESTE RECIBO',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold))),
            // Espacio en blanco para que el cliente pueda firmar arriba
            // de la linea -- antes quedaba pegada, sin lugar para
            // firmar.
            pw.SizedBox(height: 28),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 20),
              child: pw.Divider(thickness: 1.5),
            ),
            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text('Firma Cliente', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  static pw.Widget _fila(String label, String valor) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9)),
          pw.Text(valor, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }
}
