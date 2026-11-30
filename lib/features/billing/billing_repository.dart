import '../../core/formatters.dart';
import '../../core/functions.dart';
import '../../core/supabase.dart';

/// Situação da assinatura do app (mensalidade da clínica).
class SubscriptionInfo {
  SubscriptionInfo({
    required this.access,
    this.staff = false,
    this.status,
    this.accessUntil,
    this.trialEndsAt,
    this.paidUntil,
    this.cycle,
    this.value,
    this.cpfCnpj,
    this.hasSubscription = false,
    this.invoiceUrl,
    this.companies = 0,
  });

  /// Equipe pode usar o app agora.
  final bool access;

  /// Visto por funcionário: só sabe se está liberado.
  final bool staff;
  final String? status;
  final DateTime? accessUntil;
  final DateTime? trialEndsAt;
  final DateTime? paidUntil;
  final String? cycle;
  final double? value;
  final String? cpfCnpj;
  final bool hasSubscription;
  final String? invoiceUrl;
  final int companies;

  bool get isTrial => status == 'trial';
  bool get isFree => status == 'free';
  bool get isYearly => cycle == 'yearly';

  /// Dias de teste que faltam (0 se acabou).
  int get trialDaysLeft {
    final end = trialEndsAt;
    if (end == null) return 0;
    final left = end.difference(DateTime.now()).inHours;
    return left <= 0 ? 0 : (left / 24).ceil();
  }

  String get statusLabel => switch (status) {
        'trial' => access ? 'Teste grátis' : 'Teste grátis encerrado',
        'active' => 'Ativa',
        'overdue' => access ? 'Pagamento pendente' : 'Vencida',
        'canceled' => access ? 'Cancelada (vale até o fim do período pago)' : 'Cancelada',
        'free' => 'Acesso liberado pela Multi Enterprises',
        _ => access ? 'Ativa' : 'Vencida',
      };

  factory SubscriptionInfo.fromMap(Map<String, dynamic> m) => SubscriptionInfo(
        access: m['access'] == true,
        staff: m['staff'] == true,
        status: m['status'] as String?,
        accessUntil: m['access_until'] == null ? null : DateTime.parse(m['access_until'] as String).toLocal(),
        trialEndsAt: m['trial_ends_at'] == null ? null : DateTime.parse(m['trial_ends_at'] as String).toLocal(),
        paidUntil: parseDate(m['paid_until']),
        cycle: m['cycle'] as String?,
        value: (m['value'] as num?)?.toDouble(),
        cpfCnpj: m['cpf_cnpj'] as String?,
        hasSubscription: m['has_subscription'] == true,
        invoiceUrl: m['invoice_url'] as String?,
        companies: (m['companies'] as num?)?.toInt() ?? 0,
      );
}

/// Uma linha do painel da administração (todas as clínicas assinantes).
class SubscriberRow {
  SubscriberRow(this.m);
  final Map<String, dynamic> m;

  String get ownerId => m['owner_id'] as String;
  String get name => (m['full_name'] as String?) ?? '';
  String get email => (m['email'] as String?) ?? '';
  String? get phone => m['phone'] as String?;
  int get companies => (m['companies'] as num?)?.toInt() ?? 0;
  String get status => (m['status'] as String?) ?? '';
  bool get access => m['access'] == true;
  DateTime? get accessUntil =>
      m['access_until'] == null ? null : DateTime.parse(m['access_until'] as String).toLocal();
  DateTime? get paidUntil => parseDate(m['paid_until']);
  String? get cycle => m['cycle'] as String?;
  double? get value => (m['value'] as num?)?.toDouble();
  String? get note => m['note'] as String?;
  DateTime get createdAt => DateTime.parse(m['created_at'] as String).toLocal();
}

/// Preços mostrados na tela (os valores cobrados vêm do servidor).
class Prices {
  static const monthly = 60.0;
  static const monthlyExtra = 25.0;
  static const yearly = 600.0;
  static const yearlyExtra = 250.0;

  static double of(bool annual, int companies) {
    final extra = (companies < 1 ? 1 : companies) - 1;
    return annual ? yearly + yearlyExtra * extra : monthly + monthlyExtra * extra;
  }
}

class BillingRepository {
  Future<SubscriptionInfo?> mine() async {
    final res = await sb.rpc('my_subscription');
    if (res == null) return null;
    return SubscriptionInfo.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// Cria a assinatura (ou devolve a fatura em aberto) e retorna o link de pagamento.
  Future<String?> checkout({required bool yearly, required String cpfCnpj}) async {
    final res = await callFunction('billing', {
      'action': 'checkout',
      'cycle': yearly ? 'yearly' : 'monthly',
      'cpf_cnpj': onlyDigits(cpfCnpj),
    });
    return res['invoice_url'] as String?;
  }

  Future<void> cancel() => callFunction('billing', {'action': 'cancel'});

  /// Ajusta o valor da assinatura depois de criar ou excluir empresa.
  Future<void> syncValue() async {
    try {
      await callFunction('billing', {'action': 'sync_value'});
    } catch (_) {
      // Sem assinatura ou cobrança fora do ar: o valor é ajustado na próxima vez.
    }
  }

  Future<bool> isPlatformAdmin() async {
    final uid = currentUserId;
    if (uid == null) return false;
    final row = await sb.from('platform_admins').select('user_id').eq('user_id', uid).maybeSingle();
    return row != null;
  }

  Future<List<SubscriberRow>> listAll() async {
    final rows = await sb.rpc('admin_list_subscriptions') as List;
    return rows.map((r) => SubscriberRow(Map<String, dynamic>.from(r as Map))).toList();
  }

  Future<void> setAccess(String ownerId, {required bool free, DateTime? until, String? note}) =>
      sb.rpc('admin_set_access', params: {
        'p_owner': ownerId,
        'p_free': free,
        'p_until': until == null ? null : isoDate(until),
        'p_note': note,
      });
}
