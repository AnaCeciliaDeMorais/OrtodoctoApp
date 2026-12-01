import 'package:flutter/foundation.dart';

/// Endereço e chave pública do projeto Supabase.
///
/// Os valores padrão abaixo já apontam para o projeto Supabase do Ortodoctor,
/// então basta rodar `flutter run` (ou `flutter build ...`).
/// Para usar outro projeto (ex.: um de testes), informe na hora de rodar:
///   flutter run --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///               --dart-define=SUPABASE_KEY=sb_publishable_xxxx
///
/// NUNCA coloque aqui a chave secreta (sb_secret_...).
///
/// A chave pública (publishable/anon) pode ficar no app: quem protege os dados
/// são as regras de acesso (RLS) do banco.
class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://fyzfzaaydxdcshxduopp.supabase.co',
  );
  static const supabaseKey = String.fromEnvironment(
    'SUPABASE_KEY',
    defaultValue: 'sb_publishable_SPk3UulW9DU208LxoQBH0w_YIM2Zp0p',
  );

  /// Endereço do site (onde ficam a política de privacidade e a página de
  /// exclusão de conta). Troque aqui quando o site tiver o domínio próprio,
  /// ou informe na hora de gerar: --dart-define=SITE_URL=https://seu-site.com.br
  static const siteUrl = String.fromEnvironment(
    'SITE_URL',
    defaultValue: 'https://anaceciliademorais.github.io/OrtodoctoApp',
  );

  static Uri get privacyUrl => Uri.parse('$siteUrl/privacidade.html');
  static Uri get deleteAccountUrl => Uri.parse('$siteUrl/excluir-conta.html');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;

  /// Para onde o link de "esqueci minha senha" leva.
  /// No celular abre o app (esquema registrado no Android e no iOS);
  /// no site volta para o próprio endereço do site.
  static String get passwordResetRedirect =>
      kIsWeb ? Uri.base.origin : 'br.com.ortodoctor.app://reset-password';
}
