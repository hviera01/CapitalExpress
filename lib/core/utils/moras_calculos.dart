import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/prestamo_model.dart';

const _tolerancia = 0.01;

double _redondear(double v) => (v * 100).roundToDouble() / 100;

class ResultadoMora {
  final double mora;
  final double saldo;
  final String estado;
  final List<MoraIndividual> moras;

  const ResultadoMora({
    required this.mora,
    required this.saldo,
    required this.estado,
    required this.moras,
  });
}

double calcularSaldoConMora({
  required double totalPagar,
  required double cuotasPagadas,
  required double mora,
  required double moraPagada,
}) {
  final pendiente = math.max(0.0, mora - moraPagada);
  return _redondear(math.max(0.0, totalPagar - cuotasPagadas + pendiente));
}

double cuotasPagadasDe(PrestamoModel p, {required double cuotasPagadas, required double moraPagada}) =>
    math.max(cuotasPagadas, p.montoPagado - moraPagada);

double _totalPagarDe(PrestamoModel p) => p.totalPagar > 0 ? p.totalPagar : p.monto + p.interes;

ResultadoMora _resultado(
  PrestamoModel p,
  List<MoraIndividual> moras, {
  required double mora,
  required double cuotasPagadas,
  required double moraPagada,
}) {
  final saldo = calcularSaldoConMora(
    totalPagar: _totalPagarDe(p),
    cuotasPagadas: cuotasPagadasDe(p, cuotasPagadas: cuotasPagadas, moraPagada: moraPagada),
    mora: mora,
    moraPagada: moraPagada,
  );
  final estado = saldo <= _tolerancia
      ? 'saldado'
      : (mora - moraPagada > _tolerancia ? 'mora' : 'activo');
  return ResultadoMora(mora: _redondear(mora), saldo: saldo, estado: estado, moras: moras);
}

void _validarEditable(PrestamoModel p) {
  if (p.fueReestructurado) throw Exception('El préstamo fue readecuado, no se puede cambiar su mora');
}

String? validarMontoMora(double? monto, double totalPagar) {
  if (monto == null || !monto.isFinite || monto <= 0) return 'Ingresá un monto de mora válido';
  if (totalPagar > 0 && monto > totalPagar) {
    return 'La mora no puede ser mayor al total a pagar del préstamo';
  }
  return null;
}

ResultadoMora calcularAplicarMora(
  PrestamoModel p, {
  required MoraIndividual nueva,
  required double cuotasPagadas,
  required double moraPagada,
}) {
  _validarEditable(p);
  if (p.estado == 'saldado') throw Exception('El préstamo ya está saldado');
  final error = validarMontoMora(nueva.monto, _totalPagarDe(p));
  if (error != null) throw Exception(error);
  return _resultado(
    p,
    [...p.morasIndividuales, nueva],
    mora: math.max(p.mora, moraPagada) + nueva.monto,
    cuotasPagadas: cuotasPagadas,
    moraPagada: moraPagada,
  );
}

ResultadoMora calcularCancelarMoraPendiente(
  PrestamoModel p, {
  required double cuotasPagadas,
  required double moraPagada,
  required Timestamp ahora,
  required String canceladaPor,
}) {
  _validarEditable(p);
  if (p.mora - moraPagada <= _tolerancia) throw Exception('No hay mora pendiente');
  var cubierto = moraPagada;
  final moras = <MoraIndividual>[];
  for (final m in p.morasIndividuales) {
    if (m.cancelada) {
      moras.add(m);
    } else if (cubierto >= m.monto - _tolerancia) {
      cubierto -= m.monto;
      moras.add(m);
    } else {
      cubierto = 0;
      moras.add(m.copyWith(cancelada: true, fechaCancelada: ahora, canceladaPor: canceladaPor));
    }
  }
  return _resultado(p, moras,
      mora: moraPagada, cuotasPagadas: cuotasPagadas, moraPagada: moraPagada);
}

ResultadoMora calcularCancelarMoraIndividual(
  PrestamoModel p,
  String moraId, {
  required double cuotasPagadas,
  required double moraPagada,
  required Timestamp ahora,
  required String canceladaPor,
}) {
  _validarEditable(p);
  final indice = p.morasIndividuales.indexWhere((m) => m.id == moraId);
  if (indice == -1) throw Exception('Esa mora ya no existe');
  final cancelada = p.morasIndividuales[indice];
  if (cancelada.cancelada) throw Exception('Esa mora ya estaba cancelada');

  final moras = [...p.morasIndividuales];
  moras[indice] =
      cancelada.copyWith(cancelada: true, fechaCancelada: ahora, canceladaPor: canceladaPor);

  double sumaActivas(List<MoraIndividual> lista) =>
      lista.where((m) => !m.cancelada).fold(0.0, (a, m) => a + m.monto);

  final activasAntes = sumaActivas(p.morasIndividuales);
  final nuevaMora = p.mora >= activasAntes - _tolerancia
      ? p.mora - cancelada.monto
      : math.min(p.mora, sumaActivas(moras));

  return _resultado(p, moras,
      mora: math.max(moraPagada, nuevaMora),
      cuotasPagadas: cuotasPagadas,
      moraPagada: moraPagada);
}
