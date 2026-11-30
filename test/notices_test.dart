import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ortodoctor/features/patients/notice_widgets.dart';
import 'package:ortodoctor/shared/models/models.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final patient = Patient(id: 'p1', companyId: 'e1', fullName: 'Bia Souza');

  testWidgets('aba Avisos e formulário cabem no celular', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 740 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final today = DateTime.now();
    final notices = [
      ClientNotice(
        id: 'n1',
        companyId: 'e1',
        patientId: 'p1',
        title: 'Hora do retorno periódico',
        noticeDate: DateTime(today.year, today.month, today.day + 5),
        note: 'Fale com a empresa para agendar seu atendimento.',
      ),
      ClientNotice(id: 'n2', companyId: 'e1', patientId: 'p1', title: 'Trazer exames', noticeDate: today),
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: NoticesTab(patient: patient, notices: notices, onChanged: () {})),
    ));
    expect(find.text('Hora do retorno periódico'), findsOneWidget);
    expect(find.textContaining('Agendado para'), findsOneWidget);
    expect(find.textContaining('Visível desde'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: NoticeSheet(patient: patient)))));
    expect(find.text('Nome do aviso'), findsOneWidget);
    expect(find.textContaining('Data do aviso'), findsOneWidget);
    expect(find.text('Observação (opcional)'), findsOneWidget);
  });

  test('toMap limpa observação vazia', () {
    final n = ClientNotice(
        id: '', companyId: 'e1', patientId: 'p1', title: '  Retorno ', noticeDate: DateTime(2026, 12, 5), note: '  ');
    expect(n.toMap(), {
      'company_id': 'e1',
      'patient_id': 'p1',
      'title': 'Retorno',
      'notice_date': '2026-12-05',
      'note': null,
    });
  });
}
