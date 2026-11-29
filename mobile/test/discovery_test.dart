import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hatay_esnafim/app/theme/app_theme.dart';
import 'package:hatay_esnafim/core/config/env.dart';
import 'package:hatay_esnafim/core/models/models.dart';
import 'package:hatay_esnafim/core/navigation/navigation.dart';
import 'package:hatay_esnafim/core/storage/prefs.dart';
import 'package:hatay_esnafim/core/widgets/common.dart';
import 'package:hatay_esnafim/features/campaigns/campaign_widgets.dart';
import 'package:hatay_esnafim/features/discovery/discovery_providers.dart';
import 'package:hatay_esnafim/features/merchant/merchant_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Campaign _campaign({bool flash = false, int? total, int? left}) => Campaign.fromJson({
      'id': 'c1',
      'title': 'Künefe + çay',
      'oldPrice': 150,
      'newPrice': 120,
      'discountPercent': 20,
      'startsAt': DateTime.now().toUtc().toIso8601String(),
      'endsAt': DateTime.now().add(const Duration(hours: 2)).toUtc().toIso8601String(),
      'status': 'active',
      'isFlash': flash,
      'stockTotal': total,
      'stockLeft': left,
      'shop': {'id': 's1', 'name': 'Usta Ali', 'district': 'antakya', 'category': 'firin-tatli', 'lat': 36.2, 'lng': 36.16},
    });

void main() {
  group('biçimlendirme', () {
    test('canlı geri sayım', () {
      expect(LiveCountdown.format(const Duration(hours: 1, minutes: 2, seconds: 3)), '01:02:03');
      expect(LiveCountdown.format(const Duration(minutes: 5)), '00:05:00');
      expect(LiveCountdown.format(const Duration(hours: 50)), '2 gün 2 sa');
      expect(LiveCountdown.format(const Duration(seconds: -1)), 'Sona erdi');
    });

    test('mesafe', () {
      expect(formatDistance(0.35), '350 m');
      expect(formatDistance(2.46), '2,5 km');
      expect(formatDistance(14.2), '14 km');
    });

    test('önceki haftaya göre değişim', () {
      expect(VisibilityReport.change(120, 100), 20);
      expect(VisibilityReport.change(50, 100), -50);
      expect(VisibilityReport.change(10, 0), isNull);
    });
  });

  test('küçük resim adresi (R2 kampanya görseli)', () {
    final h = 'a' * 64;
    expect(thumbnailUrlFor('https://cdn.hatayesnafim.com/campaigns/$h.webp'), 'https://cdn.hatayesnafim.com/thumbnails/$h.webp');
    expect(thumbnailUrlFor('https://cdn.hatayesnafim.com/logos/$h.webp'), isNull);
    expect(thumbnailUrlFor('https://x.supabase.co/storage/v1/object/public/images/shops/1/campaign-1.jpg'), isNull);
  });

  test('iç bağlantılar: sekmeler seçilir, diğer sayfalar üstüne açılır (geri dönülebilir)', () {
    for (final r in ['/', '/map', '/shops', '/favorites', '/account', '/merchant/campaigns', '/merchant/subscription']) {
      expect(isTabRoot(r), isTrue, reason: r);
    }
    for (final r in ['/alerts', '/faq?audience=merchants', '/legal/kvkk', '/campaign/1', '/shop/x', '/privacy-request']) {
      expect(isTabRoot(r), isFalse, reason: r);
    }
  });

  group('modeller', () {
    test('anlık fırsat + stok', () {
      final c = _campaign(flash: true, total: 20, left: 5);
      expect(c.isFlash, isTrue);
      expect(c.hasStock, isTrue);
      expect(c.stockRatio, 0.25);
      expect(c.isSoldOut, isFalse);
      expect(c.shop.lat, 36.2);
      final sold = c.copyWithStock(0);
      expect(sold.isSoldOut, isTrue);
      expect(sold.title, c.title);
    });

    test('stoksuz kampanya', () {
      final c = _campaign();
      expect(c.hasStock, isFalse);
      expect(c.stockRatio, 1);
    });

    test('harita pini', () {
      final p = MapPin.fromJson({
        'shopId': 's1',
        'name': 'Usta Ali',
        'category': 'firin-tatli',
        'district': 'antakya',
        'lat': 36.2,
        'lng': 36.16,
        'campaignCount': 3,
        'maxDiscount': 40,
        'hasFlash': true,
        'top': {'id': 'c1', 'title': 'Künefe', 'endsAt': '2030-01-01T00:00:00Z', 'isFlash': true, 'stockLeft': 4},
      });
      expect(p.campaignCount, 3);
      expect(p.top?.stockLeft, 4);
      expect(p.hasFlash, isTrue);
    });
  });

  group('esnaf içgörüleri', () {
    test('aylık rapor + kategori kıyası + canlı not', () {
      final r = MonthlyReport.fromJson({
        'month': '2026-11',
        'isCurrent': true,
        'current': {'views': 1240, 'directions': 86, 'calls': 10, 'whatsapps': 5, 'newFollowers': 3, 'impressions': 4000},
        'previous': {'views': 1000, 'directions': 40},
      });
      expect(r.month, DateTime(2026, 11));
      expect(r.current.directions, 86);
      expect(VisibilityReport.change(r.current.views, r.previous.views), 24);

      final v = VisibilityReport.fromJson({
        'current': {'campaignViews': 80, 'shopViews': 20, 'calls': 3, 'whatsapps': 2, 'directions': 5},
        'previous': {},
        'daily': [],
        'category': {'key': 'giyim', 'shopCount': 4, 'avgViews': 90, 'avgConversion': 8.5},
        'liveNote': 'Bugün açığız',
      });
      expect(v.current.views, 100);
      expect(v.current.contacts, 10);
      expect(v.category!.avgConversion, 8.5);
      expect(v.liveNote, 'Bugün açığız');

      final c = Campaign.fromJson({
        'id': 'x', 'title': 't', 'startsAt': '2026-01-01T00:00:00Z', 'endsAt': '2030-01-01T00:00:00Z',
        'shop': {'id': 's', 'name': 'n', 'district': 'antakya', 'category': 'giyim', 'liveNote': 'Taze ürün geldi'},
      });
      expect(c.shop.liveNote, 'Taze ürün geldi');
    });
  });

  test('kategori ilgisi: son gezilenler öne çıkar, eskiler söner', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final interests = CategoryInterests(prefs);
    for (var i = 0; i < 3; i++) {
      interests.bump('giyim');
    }
    interests.bump('kafe-restoran');
    expect(interests.top().first, 'giyim');
    expect(interests.top(), contains('kafe-restoran'));
    // Uzun süre başka kategoriye bakılırsa eski ilgi söner
    for (var i = 0; i < 40; i++) {
      interests.bump('elektronik');
    }
    expect(interests.top().first, 'elektronik');
    expect(interests.top(), isNot(contains('kafe-restoran')));
  });

  group('arayüz', () {
    Future<void> pump(WidgetTester tester, Widget child, {bool dark = false}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      AppColors.apply(dark);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            home: Scaffold(body: SingleChildScrollView(child: Padding(padding: const EdgeInsets.all(16), child: child))),
          ),
        ),
      );
      await tester.pump();
    }

    for (final dark in [false, true]) {
      testWidgets('kampanya kartı (${dark ? 'koyu' : 'açık'} tema)', (tester) async {
        await pump(tester, CampaignCard(campaign: _campaign(flash: true, total: 10, left: 2)), dark: dark);
        expect(find.text('Künefe + çay'), findsOneWidget);
        expect(find.text('ANLIK FIRSAT'), findsOneWidget);
        expect(find.text('Son 2 adet!'), findsOneWidget);
        expect(find.textContaining(':'), findsWidgets); // canlı geri sayım
        await tester.pumpWidget(const SizedBox()); // sağlayıcılar ve zamanlayıcılar kapansın
      });
    }

    testWidgets('kaydet butonu iyimser çalışır ve cihazda saklanır', (tester) async {
      await pump(tester, const SaveButton(campaignId: 'c1'));
      expect(find.byIcon(LucideIcons.heart), findsOneWidget);
      await tester.tap(find.byType(SaveButton));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(PrefKeys.savedCampaigns), ['c1']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('iskelet grubu tek parıltı animasyonu kullanır', (tester) async {
      await pump(tester, const Shimmer(child: Column(children: [Skeleton(), Skeleton(), Skeleton()])));
      expect(find.byType(ShaderMask), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
