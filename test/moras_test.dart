import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:capital_express/core/models/prestamo_model.dart';
import 'package:capital_express/core/utils/moras_calculos.dart';

void main() {
  final ahora = Timestamp.fromDate(DateTime(2026, 12, 26));
  const cuotas = 5675.0;
  const pagada = 200.0;
  const gigante = 4005001105.0;

  MoraIndividual m(String id, double monto, {bool cancelada = false}) =>
      MoraIndividual(id: id, monto: monto, cancelada: cancelada);

  PrestamoModel prestamo(double mora, double saldo, String estado, List<MoraIndividual> moras) =>
      PrestamoModel(
        prestamoId: 'x',
        monto: 10000,
        interes: 3000,
        totalPagar: 13000,
        montoPagado: 5875,
        mora: mora,
        saldo: saldo,
        estado: estado,
        morasIndividuales: moras,
      );

  PrestamoModel tras(ResultadoMora r) => prestamo(r.mora, r.saldo, r.estado, r.moras);

  ResultadoMora aplicar(PrestamoModel p, String id, double monto) =>
      calcularAplicarMora(p, nueva: m(id, monto), cuotasPagadas: cuotas, moraPagada: pagada);
  ResultadoMora cancelarTodo(PrestamoModel p) => calcularCancelarMoraPendiente(p,
      cuotasPagadas: cuotas, moraPagada: pagada, ahora: ahora, canceladaPor: 'ADMIN');
  ResultadoMora cancelarUna(PrestamoModel p, String id) => calcularCancelarMoraIndividual(p, id,
      cuotasPagadas: cuotas, moraPagada: pagada, ahora: ahora, canceladaPor: 'ADMIN');

  test('cancelar toda la mora la marca cancelada y no se puede restar dos veces', () {
    var p = prestamo(200 + gigante, 7325 + gigante, 'mora', [m('a', 200), m('b', gigante)]);
    p = tras(cancelarTodo(p));
    expect((p.mora, p.saldo, p.estado), (200.0, 7325.0, 'activo'));
    expect(p.morasIndividuales.map((x) => x.cancelada), [false, true]);
    expect(() => cancelarUna(p, 'b'), throwsException);
    expect(() => cancelarTodo(p), throwsException);
    p = tras(aplicar(p, 'c', 400));
    expect((p.mora, p.saldo, p.estado), (600.0, 7725.0, 'mora'));
  });

  test('una mora vieja que quedo activa por el error ya no se resta otra vez', () {
    final r = cancelarUna(
        prestamo(600, 7725, 'mora', [m('a', 200), m('b', gigante), m('c', 400)]), 'b');
    expect((r.mora, r.saldo, r.estado), (600.0, 7725.0, 'mora'));
  });

  test('un prestamo dejado en cero por el error se repara cancelando y aplicando', () {
    var p = prestamo(
        0, 0, 'saldado', [m('a', 200), m('b', gigante, cancelada: true), m('c', 400)]);
    p = tras(cancelarUna(p, 'c'));
    expect((p.mora, p.saldo, p.estado), (200.0, 7325.0, 'activo'));
    p = tras(aplicar(p, 'd', 400));
    expect((p.mora, p.saldo, p.estado), (600.0, 7725.0, 'mora'));
  });

  test('cancelar una mora valida solo quita esa y nunca la ya pagada', () {
    var p = prestamo(1100, 8225, 'mora', [m('a', 200), m('b', 500), m('c', 400)]);
    p = tras(cancelarUna(p, 'b'));
    expect((p.mora, p.saldo, p.estado), (600.0, 7725.0, 'mora'));
    p = tras(cancelarUna(p, 'c'));
    expect((p.mora, p.saldo, p.estado), (200.0, 7325.0, 'activo'));
    p = tras(cancelarUna(p, 'a'));
    expect((p.mora, p.saldo, p.estado), (200.0, 7325.0, 'activo'));
  });

  test('conserva la mora vieja que no esta en la lista', () {
    final r = cancelarUna(prestamo(800, 7925, 'mora', [m('c', 100)]), 'c');
    expect((r.mora, r.saldo), (700.0, 7825.0));
  });

  test('rechaza montos de mora imposibles', () {
    final p = prestamo(200, 7325, 'activo', [m('a', 200)]);
    expect(() => aplicar(p, 'x', gigante), throwsException);
    expect(() => aplicar(p, 'x', 0), throwsException);
    expect(() => aplicar(p, 'x', -5), throwsException);
    expect(validarMontoMora(null, 13000), isNotNull);
    expect(validarMontoMora(400, 13000), isNull);
  });
}
