import 'package:flutter_test/flutter_test.dart';
import 'package:ortodoctor/features/client/client_reminders.dart';
import 'package:ortodoctor/shared/models/models.dart';

Appointment ap(String id, DateTime at, AppointmentStatus s) =>
    Appointment(id: id, companyId: 'c', patientId: 'p', startsAt: at, status: s);

void main() {
  test('aviso da equipe aparece a partir da data, por 30 dias', () {
    final today = DateTime.now();
    final d = DateTime(today.year, today.month, today.day);
    ClientNotice n(DateTime at) =>
        ClientNotice(id: '1', companyId: 'c', patientId: 'p', title: 'Retorno', noticeDate: at);
    expect(n(d).isVisibleNow, isTrue);
    expect(n(d.add(const Duration(days: 1))).isVisibleNow, isFalse);
    expect(n(d.add(const Duration(days: 1))).isScheduled, isTrue);
    expect(n(d.subtract(const Duration(days: 30))).isVisibleNow, isTrue);
    expect(n(d.subtract(const Duration(days: 31))).isVisibleNow, isFalse);
  });

  test('consulta dentro de 1 hora', () {
    final now = DateTime(2026, 11, 18, 14, 0);
    final items = [
      ap('x', DateTime(2026, 11, 18, 14, 45), AppointmentStatus.confirmed),
      ap('y', DateTime(2026, 11, 18, 15, 30), AppointmentStatus.scheduled),
      ap('z', DateTime(2026, 11, 18, 14, 30), AppointmentStatus.canceled),
    ];
    expect(startingWithinAnHour(items, now).map((a) => a.id), ['x']);
  });

  test('aniversário', () {
    final p = Patient(id: '1', companyId: 'c', fullName: 'Ana', birthDate: DateTime(1990, 11, 18));
    final q = Patient(id: '2', companyId: 'c', fullName: 'Bia', birthDate: DateTime(2000, 2, 29));
    expect(birthdayToday([p, q], DateTime(2026, 11, 18)).map((e) => e.fullName), ['Ana']);
    expect(birthdayToday([p, q], DateTime(2027, 2, 28)).map((e) => e.fullName), ['Bia']);
    expect(birthdayToday([p, q], DateTime(2028, 2, 28)), isEmpty);
  });
}
