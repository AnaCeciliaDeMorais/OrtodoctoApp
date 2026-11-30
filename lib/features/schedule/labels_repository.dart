import '../../core/supabase.dart';
import '../../shared/models/models.dart';

/// Etiquetas de agendamento de cada empresa (tabela appointment_labels).
class LabelsRepository {
  Future<List<AppointmentLabel>> list(String companyId) async {
    final rows = await sb
        .from('appointment_labels')
        .select()
        .eq('company_id', companyId)
        .order('position', ascending: true)
        .order('name', ascending: true);
    return rows.map(AppointmentLabel.fromMap).toList();
  }

  /// Nomes para escolher no agendamento. Se a lista ainda não existir no
  /// banco (script não rodado) ou der erro, usa as etiquetas padrão.
  Future<List<String>> names(String companyId) async {
    try {
      final labels = await list(companyId);
      return labels.map((l) => l.name).toList();
    } catch (_) {
      return appointmentLabels;
    }
  }

  Future<void> add(String companyId, String name, int position) =>
      sb.from('appointment_labels').insert({'company_id': companyId, 'name': name.trim(), 'position': position});

  /// Renomear também atualiza os agendamentos que usavam o nome antigo
  /// (feito no banco).
  Future<void> rename(String id, String name) =>
      sb.from('appointment_labels').update({'name': name.trim()}).eq('id', id);

  /// Os agendamentos que já usavam a etiqueta mantêm o nome gravado.
  Future<void> delete(String id) => sb.from('appointment_labels').delete().eq('id', id);

  Future<void> reorder(List<AppointmentLabel> ordered) async {
    for (var i = 0; i < ordered.length; i++) {
      if (ordered[i].position != i) {
        await sb.from('appointment_labels').update({'position': i}).eq('id', ordered[i].id);
      }
    }
  }
}
