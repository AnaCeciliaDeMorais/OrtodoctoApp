import '../../core/supabase.dart';
import '../../shared/models/models.dart';

/// Avisos que a equipe cria para os clientes.
class NoticesRepository {
  /// Equipe: avisos de um cliente, do mais novo para o mais antigo.
  Future<List<ClientNotice>> forPatient(String patientId) async {
    final rows = await sb
        .from('client_notices')
        .select()
        .eq('patient_id', patientId)
        .order('notice_date', ascending: false);
    return rows.map(ClientNotice.fromMap).toList();
  }

  /// Cliente logado: avisos que já chegaram na data (o RLS filtra os dele).
  Future<List<ClientNotice>> mine() async {
    final rows = await sb
        .from('client_notices')
        .select('*, companies(name)')
        .order('notice_date', ascending: false)
        .limit(100);
    return rows.map(ClientNotice.fromMap).where((n) => n.isVisibleNow).toList();
  }

  Future<void> save(String? id, ClientNotice n) async {
    if (id == null) {
      await sb.from('client_notices').insert(n.toMap());
    } else {
      await sb.from('client_notices').update(n.toMap()..remove('company_id')..remove('patient_id')).eq('id', id);
    }
  }

  Future<void> delete(String id) => sb.from('client_notices').delete().eq('id', id);
}
