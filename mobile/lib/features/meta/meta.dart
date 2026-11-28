import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/json.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/legal.dart';

class Option {
  const Option(this.key, this.label);

  final String key;
  final String label;
}

class AppMeta {
  const AppMeta({
    required this.districts,
    required this.categories,
    this.priceTry = 0,
    this.periodDays = 30,
    this.trialDays = 14,
    this.supportPhone,
    this.supportWhatsapp,
    this.supportEmail,
  });

  final List<Option> districts;
  final List<Option> categories;
  final double priceTry;
  final int periodDays;
  final int trialDays;
  final String? supportPhone;
  final String? supportWhatsapp;
  final String? supportEmail;

  String districtLabel(String? key) =>
      districts.firstWhere((d) => d.key == key, orElse: () => Option(key ?? '', key ?? '')).label;

  String categoryLabel(String? key) =>
      categories.firstWhere((c) => c.key == key, orElse: () => Option(key ?? '', key ?? '')).label;

  /// Sunucuya ulaşılamazsa kullanılan gömülü liste (supabase/migrations: districts / categories ile aynı)
  static const fallback = AppMeta(
    districts: [
      Option('antakya', 'Antakya'),
      Option('altinozu', 'Altınözü'),
      Option('arsuz', 'Arsuz'),
      Option('belen', 'Belen'),
      Option('defne', 'Defne'),
      Option('dortyol', 'Dörtyol'),
      Option('erzin', 'Erzin'),
      Option('hassa', 'Hassa'),
      Option('iskenderun', 'İskenderun'),
      Option('kirikhan', 'Kırıkhan'),
      Option('kumlu', 'Kumlu'),
      Option('payas', 'Payas'),
      Option('reyhanli', 'Reyhanlı'),
      Option('samandag', 'Samandağ'),
      Option('yayladagi', 'Yayladağı'),
    ],
    categories: [
      Option('gida-market', 'Gıda / Market'),
      Option('kasap-manav', 'Kasap / Manav'),
      Option('firin-tatli', 'Fırın / Tatlıcı'),
      Option('kafe-restoran', 'Kafe / Restoran'),
      Option('giyim', 'Giyim / Ayakkabı'),
      Option('elektronik', 'Elektronik / Telefon'),
      Option('kozmetik', 'Kozmetik / Kişisel Bakım'),
      Option('ev-yasam', 'Ev / Yaşam'),
      Option('hizmet', 'Hizmet'),
      Option('diger', 'Diğer'),
    ],
  );

  factory AppMeta.fromJson(Object? json) {
    final m = asMap(json);
    final sub = asMap(m['subscription']);
    final support = asMap(m['support']);
    List<Option> opts(Object? v) => asList(v).map((e) => Option('${e['key']}', '${e['label']}')).toList();
    final districts = opts(m['districts']);
    final categories = opts(m['categories']);
    return AppMeta(
      districts: districts.isEmpty ? fallback.districts : districts,
      categories: categories.isEmpty ? fallback.categories : categories,
      priceTry: parseDouble(sub['priceTry']) ?? 0,
      periodDays: parseInt(sub['periodDays'], 30),
      trialDays: parseInt(sub['trialDays'], 14),
      supportPhone: str(support['phone']),
      supportWhatsapp: str(support['whatsapp']),
      supportEmail: str(support['email']),
    );
  }
}

/// Uygulama gömülü listeyle hemen açılır, arka planda /meta ile güncellenir.
class MetaController extends Notifier<AppMeta> {
  @override
  AppMeta build() {
    Future.microtask(load);
    return AppMeta.fallback;
  }

  Future<void> load() async {
    try {
      final data = await ref.read(apiProvider).rpc('get_meta');
      LegalLinks.baseUrl = str(asMap(asMap(data)['legal'])['baseUrl']);
      if (ref.mounted) state = AppMeta.fromJson(data);
    } catch (_) {
      // Çevrimdışı: gömülü liste kullanılmaya devam eder
    }
  }
}

final metaProvider = NotifierProvider<MetaController, AppMeta>(MetaController.new);

IconData categoryIcon(String? key) => switch (key) {
      'gida-market' => Icons.shopping_cart_outlined,
      'kasap-manav' => Icons.set_meal_outlined,
      'firin-tatli' => Icons.bakery_dining_outlined,
      'kafe-restoran' => Icons.restaurant_outlined,
      'giyim' => Icons.checkroom_outlined,
      'elektronik' => Icons.devices_outlined,
      'kozmetik' => Icons.spa_outlined,
      'ev-yasam' => Icons.chair_outlined,
      'hizmet' => Icons.handyman_outlined,
      _ => Icons.storefront_outlined,
    };
