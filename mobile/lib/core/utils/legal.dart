import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../widgets/common.dart';

/// Backend'in sunduğu yasal metin sayfaları (/legal/...)
enum LegalDoc {
  kvkk('/legal/kvkk', 'KVKK Aydınlatma Metni', Icons.shield_outlined),
  privacy('/legal/gizlilik', 'Gizlilik Politikası', Icons.privacy_tip_outlined),
  terms('/legal/kosullar', 'Kullanım Koşulları', Icons.gavel_outlined),
  deletion('/legal/hesap-silme', 'Hesap ve Veri Silme', Icons.person_remove_outlined);

  const LegalDoc(this.path, this.title, this.icon);

  final String path;
  final String title;
  final IconData icon;

  Uri get uri => Uri.parse('${Env.serverOrigin}$path');
}

/// Metni uygulama içi tarayıcıda açar; olmazsa harici tarayıcıyı dener.
Future<void> openLegalDoc(BuildContext context, LegalDoc doc) async {
  var ok = false;
  try {
    ok = await launchUrl(doc.uri, mode: LaunchMode.inAppBrowserView);
  } catch (_) {}
  if (!ok) {
    try {
      ok = await launchUrl(doc.uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (!ok && context.mounted) showSnack(context, '${doc.title} açılamadı', error: true);
}
