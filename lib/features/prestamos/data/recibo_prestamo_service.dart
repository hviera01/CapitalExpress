import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/models/cliente_model.dart';
import '../../../core/models/prestamo_model.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/firestore_parse.dart';
import '../../../core/utils/recibo_fecha_utils.dart';
import '../../../core/widgets/pdf_preview_screen.dart';

/// Recibo de desembolso del préstamo -- mismo contenido, orden y tamaño
/// EXACTOS que ReciboHelper.generarReciboPrestamoPDF en el sistema viejo:
/// ticket termico de 189x756pt (no 80mm genéricos), con los mismos
/// campos (numero de cobrador, lugar, cliente, monto grande, desglose
/// compacto, total, proximo pago, telefono/dirección del cliente,
/// firma).
class ReciboPrestamoService {
  /// En Android abre directo el panel de compartir (ahi es donde
  /// aparece RawBT para imprimir por Bluetooth); en Web/Windows abre la
  /// vista previa normal. Ver mostrarOCompartirRecibo.
  static Future<void> mostrarVistaPrevia(BuildContext context, PrestamoModel p) {
    return mostrarOCompartirRecibo(
      context,
      titulo: 'Recibo de Préstamo',
      nombreArchivo: 'recibo_prestamo_${p.numeroPrestamo}.pdf',
      generar: () => generar(p),
    );
  }

  @visibleForTesting
  static Future<Uint8List> generar(PrestamoModel p) async {
    ClienteModel? cliente;
    if (p.clienteId.isNotEmpty) {
      final doc = await FirebaseFirestore.instance.collection('clientes').doc(p.clienteId).get();
      if (doc.exists) cliente = ClienteModel.fromDoc(doc);
    }

    final fecha = p.fecha?.toDate() ?? DateTime.now();
    final proximo = asProximoPagoFecha(p.proximoPago);
    final total = p.totalPagar > 0 ? p.totalPagar : (p.monto + p.interes);
    final ahora = DateTime.now();

    // PdfVersion.pdf_1_4 fuerza la tabla xref clasica (texto plano) en
    // vez de la xref COMPRIMIDA que usa por defecto la libreria desde
    // PDF 1.5 -- ver el mismo comentario en recibo_pago_service.dart
    // (misma causa probable de que RawBT "cargue" y nunca imprima).
    final pdf = pw.Document(version: PdfVersion.pdf_1_4);
    pdf.addPage(
      // Mismo formato que el recibo de abono (ver recibo_pago_service.dart):
      // ancho imprimible real de la termica de 80mm y alto segun el
      // contenido, para que llene el papel aunque RawBT no escale.
      pw.Page(
        pageFormat: const PdfPageFormat(204, double.infinity,
            marginTop: 32, marginBottom: 20, marginLeft: 6, marginRight: 6),
        theme: pw.ThemeData(textAlign: pw.TextAlign.center),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Center(
              child: pw.Text('SIEG',
                  style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold)),
            ),
            pw.Center(child: pw.Text('S. DE R.L. DE C.V.', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.SizedBox(height: 4),
            if (p.numeroCobrador.isNotEmpty)
              pw.Center(child: pw.Text(p.numeroCobrador, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 1.5),
            if (p.lugar.isNotEmpty)
              pw.Center(child: pw.Text(p.lugar, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.Center(
                child: pw.Text('Prestamo N° ${p.numeroPrestamo}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.Center(
                child: pw.Text('Doc ${fechaCorta(fecha).replaceAll('/', '')}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text('Sr(a) ${p.cliente}', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.SizedBox(height: 6),
            pw.Center(child: pw.Text('Prestamo', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.SizedBox(height: 2),
            pw.Center(
                child: pw.Text(formatearLempiras(total),
                    style: pw.TextStyle(fontSize: 21, fontWeight: pw.FontWeight.bold))),
            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text('${p.cuotas} cuotas', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
            pw.SizedBox(height: 6),
            pw.Divider(thickness: 1.5),
            _fila('Cuotas', '${p.cuotas}'),
            _fila('Fecha', fechaCorta(fecha)),
            _fila('Monto', formatearLempiras(p.monto)),
            _fila('Capital', formatearLempiras(p.monto)),
            _fila('Interes', formatearLempiras(p.interes)),
            if (p.mora > 0) _fila('Mora', formatearLempiras(p.mora)),
            pw.SizedBox(height: 4),
            pw.Divider(thickness: 1.5),
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Total:', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
                pw.Text(formatearLempiras(total),
                    style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold)),
              ],
            ),
            pw.SizedBox(height: 8),
            if (proximo != null) ...[
              pw.Center(child: pw.Text('Proximo:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
              pw.Center(child: pw.Text(fechaCorta(proximo), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
              pw.SizedBox(height: 4),
            ],
            if (cliente != null && cliente.telefono.isNotEmpty) ...[
              pw.Center(child: pw.Text('Tel:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
              pw.Center(child: pw.Text(cliente.telefono, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5))),
              pw.SizedBox(height: 4),
            ],
            if (cliente != null && cliente.direccionCasa.isNotEmpty) ...[
              pw.Center(
                  child: pw.Text(cliente.direccionCasa,
                      textAlign: pw.TextAlign.center, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
              pw.SizedBox(height: 6),
            ],
            pw.Center(child: pw.Text('Consultas llamar:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
            if (p.numeroCobrador.isNotEmpty)
              pw.Center(child: pw.Text('(${p.numeroCobrador})', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9))),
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
          pw.Text(label, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
          pw.Text(valor, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );
  }
}
