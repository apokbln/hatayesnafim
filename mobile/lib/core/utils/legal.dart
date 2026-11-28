import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../widgets/common.dart';

/// Yasal metinlerin yayınlandığı adres. Önce veritabanındaki app_config.legal_base_url (get_meta ile gelir),
/// yoksa derleme sırasında verilen LEGAL_BASE_URL kullanılır. Sayfalar supabase/scripts/render-legal.mjs ile üretilir.
class LegalLinks {
  LegalLinks._();

  static String? baseUrl;

  static String? get effectiveBase {
    final b = (baseUrl?.isNotEmpty ?? false) ? baseUrl! : Env.legalBaseUrl;
    if (b.isEmpty) return null;
    return b.endsWith('/') ? b.substring(0, b.length - 1) : b;
  }
}

/// Yasal metin sayfaları (statik HTML)
enum LegalDoc {
  kvkk('/legal/kvkk.html', 'KVKK Aydınlatma Metni', Icons.shield_outlined),
  privacy('/legal/gizlilik.html', 'Gizlilik Politikası', Icons.privacy_tip_outlined),
  terms('/legal/kosullar.html', 'Kullanım Koşulları', Icons.gavel_outlined),
  deletion('/legal/hesap-silme.html', 'Hesap ve Veri Silme', Icons.person_remove_outlined);

  const LegalDoc(this.path, this.title, this.icon);

  final String path;
  final String title;
  final IconData icon;

  Uri? get uri {
    final base = LegalLinks.effectiveBase;
    return base == null ? null : Uri.parse('$base$path');
  }
}

/// Metni uygulama içi tarayıcıda açar; olmazsa harici tarayıcıyı dener.
Future<void> openLegalDoc(BuildContext context, LegalDoc doc) async {
  final uri = doc.uri;
  var ok = false;
  if (uri != null) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    } catch (_) {}
    if (!ok) {
      try {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
  }
  if (!ok && context.mounted) showSnack(context, '${doc.title} açılamadı', error: true);
}
