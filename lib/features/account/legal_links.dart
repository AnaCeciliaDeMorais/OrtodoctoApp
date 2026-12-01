import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../../core/widgets/common.dart';

/// Abre a Política de Privacidade no navegador.
Future<void> openPrivacyPolicy(BuildContext context) async {
  final ok = await launchUrl(AppConfig.privacyUrl, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    showSnack(context, 'Não foi possível abrir: ${AppConfig.privacyUrl}', error: true);
  }
}

/// Linha "Política de privacidade" para as telas de perfil e "Mais".
class PrivacyPolicyTile extends StatelessWidget {
  const PrivacyPolicyTile({super.key, this.dense = false});
  final bool dense;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: dense ? EdgeInsets.zero : null,
        leading: const Icon(Icons.privacy_tip_outlined),
        title: const Text('Política de privacidade'),
        trailing: const Icon(Icons.open_in_new, size: 18),
        onTap: () => openPrivacyPolicy(context),
      );
}
