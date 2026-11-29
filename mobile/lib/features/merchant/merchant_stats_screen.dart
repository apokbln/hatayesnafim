import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/formatters.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_exception.dart';
import '../../core/widgets/common.dart';
import '../meta/meta.dart';
import 'merchant_home.dart';
import 'merchant_providers.dart';

/// Görünürlük Merkezi: esnafın "neden başkası üstte?" sorusunun şeffaf cevabı.
/// Son 7 günün gösterim / görüntülenme / dokunma sayıları (önceki haftaya göre), ilçe ortalamasıyla kıyas,
/// adil gösterim açıklaması ve görünürlüğü artırma önerileri. Altında 30 günlük istatistikler.
class MerchantStatsScreen extends ConsumerWidget {
  const MerchantStatsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(merchantMonthlyReportProvider);
    await Future.wait([ref.refresh(merchantStatsProvider.future), ref.refresh(merchantVisibilityProvider.future)]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showVisibility = ref.watch(metaProvider.select((m) => m.flag(Flags.visibilityCenter, audience: 'merchants')));
    final stats = ref.watch(merchantStatsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(showVisibility ? 'Performans' : 'İstatistikler'), actions: const [MerchantMenuButton()]),
      body: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (showVisibility) const _VisibilitySection(),
            ...stats.when<List<Widget>>(
              loading:
                  () => [
                    const SizedBox(height: 12),
                    Shimmer(
                      child: Column(
                        children: [
                          for (var i = 0; i < 3; i++) ...[
                            if (i > 0) const SizedBox(height: 10),
                            const Skeleton(height: 80, radius: AppRadius.lg),
                          ],
                        ],
                      ),
                    ),
                  ],
              error: (e, _) => [ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(merchantStatsProvider))],
              data:
                  (s) => [
                    if (s.isEmpty && !showVisibility)
                      Card(
                        color: AppColors.brandSoft,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Icon(LucideIcons.chartLine, color: AppColors.inkSoft),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text(
                                  'Henüz veri yok. Kampanyaların görüntülendikçe ve sana ulaşıldıkça '
                                  'sayılar burada görünecek.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Text('Son 30 gün', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _Metric(icon: LucideIcons.eye, value: s.campaignViews30, label: 'Kampanya\ngörüntülenme'),
                        const SizedBox(width: 10),
                        _Metric(icon: LucideIcons.store, value: s.shopViews30, label: 'İşletme profili\nziyareti'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _Metric(icon: LucideIcons.phone, value: s.calls30, label: 'Arama\nbutonuna dokunma'),
                        const SizedBox(width: 10),
                        _Metric(icon: LucideIcons.messageCircle, value: s.whatsapps30, label: 'WhatsApp\nbutonuna dokunma'),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Card(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 12), child: _DailyViewsChart(days: s.daily))),
                    const SectionTitle('En çok ilgi gören kampanyalar'),
                    if (s.topCampaigns.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text('Henüz kampanyanız yok.', style: TextStyle(color: AppColors.muted)),
                      )
                    else
                      Card(
                        child: Column(
                          children: [
                            for (final (i, c) in s.topCampaigns.indexed) ...[
                              if (i > 0) const Divider(height: 1),
                              ListTile(
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(AppRadius.xs),
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: AppNetworkImage(url: c.imageUrl, placeholderIcon: LucideIcons.tag),
                                  ),
                                ),
                                title: Text(
                                  c.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  '${c.views} görüntülenme · ${c.calls} arama · ${c.whatsapps} WhatsApp dokunuşu${c.isExpired ? ' · sona erdi' : ''}',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      'Başından beri: ${s.totalViews} kampanya görüntülenmesi · ${s.totalCalls} arama · ${s.totalWhatsapps} WhatsApp dokunuşu · '
                      '${s.totalCampaigns} kampanya (${s.activeCampaigns} yayında)',
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Aynı kişinin kısa süre içinde tekrar bakması veya araması bir kez sayılır. Kimin baktığı ya da aradığı kaydedilmez. '
                      'Arama ve WhatsApp sayıları butona dokunma sayısıdır; gerçekleşen görüşme veya satış anlamına gelmez.',
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
                    ),
                  ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VisibilitySection extends ConsumerWidget {
  const _VisibilitySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(merchantVisibilityProvider);
    final theme = Theme.of(context);
    return async.when(
      loading:
          () => Shimmer(
            child: Column(
              children: const [
                Skeleton(height: 120, radius: AppRadius.xl),
                SizedBox(height: 12),
                Skeleton(height: 180, radius: AppRadius.lg),
                SizedBox(height: 12),
              ],
            ),
          ),
      error:
          (e, _) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(merchantVisibilityProvider)),
          ),
      data: (v) {
        final cur = v.current;
        final prev = v.previous;
        final districtLabel = ref.watch(metaProvider.select((m) => m.districtLabel(v.districtKey)));
        final boost = v.newShopBoostUntil != null && v.newShopBoostUntil!.isAfter(DateTime.now());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---- Adil gösterim durumu ----
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: AppColors.brandGradient,
                borderRadius: BorderRadius.circular(AppRadius.xl),
                boxShadow: kSoftShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: const Icon(LucideIcons.scale, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Adil gösterim sistemi aktif',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16.5),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(AppRadius.pill)),
                        child: Text('Son 7 gün', style: TextStyle(color: AppColors.brand, fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Sıralama otomatik ve herkese eşit: az gösterilen işletmeler öne alınır, her müşteri dükkanları farklı sırayla görür. '
                    'Senin mahallendeki müşteride de üst sıralarda sen çıkarsın.',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.95), height: 1.4, fontSize: 13.5),
                  ),
                  if (boost) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Text(
                        '🚀 Yeni işletme desteği: ${formatDayMonth(v.newShopBoostUntil!)} tarihine kadar',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ---- Sayılar ----
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.55,
              children: [
                _TrendTile(
                  icon: LucideIcons.layoutDashboard,
                  label: 'Listede gösterim',
                  value: cur.impressions,
                  previous: prev.impressions,
                ),
                _TrendTile(icon: LucideIcons.eye, label: 'Görüntülenme', value: cur.views, previous: prev.views),
                _TrendTile(icon: LucideIcons.route, label: 'Yol tarifi', value: cur.directions, previous: prev.directions),
                _TrendTile(icon: LucideIcons.phone, label: 'Arama', value: cur.calls, previous: prev.calls),
                _TrendTile(icon: LucideIcons.messageCircle, label: 'WhatsApp', value: cur.whatsapps, previous: prev.whatsapps),
                _TrendTile(icon: Icons.favorite_rounded, label: 'Takipçi', value: v.followerCount),
              ],
            ),
            const SizedBox(height: 14),

            // ---- Haftalık grafik ----
            Card(child: Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 12), child: _WeekChart(days: v.daily))),
            const SizedBox(height: 14),

            // ---- İlçe kıyası ----
            if (v.districtShopCount > 1)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$districtLabel ortalamasıyla kıyas', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(
                        '${v.districtShopCount} işletme · son 7 gün ana sayfa gösterimi',
                        style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft),
                      ),
                      const SizedBox(height: 14),
                      _CompareBar(
                        label: 'Siz',
                        value: cur.impressions,
                        max: [cur.impressions, v.districtAvgImpressions, 1].reduce((a, b) => a > b ? a : b),
                        color: AppColors.brand,
                      ),
                      const SizedBox(height: 8),
                      _CompareBar(
                        label: 'İlçe ortalaması',
                        value: v.districtAvgImpressions,
                        max: [cur.impressions, v.districtAvgImpressions, 1].reduce((a, b) => a > b ? a : b),
                        color: AppColors.inkSoft,
                      ),
                    ],
                  ),
                ),
              ),

            // ---- Benzer esnaflarla kıyas (kategori ortalaması; rakip adı yok) ----
            if (v.category != null && v.category!.shopCount >= 2) ...[const SizedBox(height: 14), _CategoryBenchmarkCard(report: v)],

            // ---- Aylık rapor ----
            const SizedBox(height: 14),
            const _MonthlyReportCard(),

            // ---- Görünürlüğü artırma önerileri ----
            const SectionTitle('Görünürlüğünü artır'),
            Card(
              child: Column(
                children: [
                  if (!v.hasLocation)
                    _Tip(
                      icon: LucideIcons.mapPinPlus,
                      color: AppColors.info,
                      title: 'Konumunu haritada işaretle',
                      body: 'Yakınındaki müşterilere ve haritada gösterilirsin.',
                      onTap: () => context.go('/merchant/shop'),
                    ),
                  if (v.liveNote == null)
                    _Tip(
                      icon: LucideIcons.megaphone,
                      color: AppColors.success,
                      title: 'Bugünün notunu paylaş',
                      body: '"Bugün açığız", "Taze ürün geldi" gibi bir not, profilinde ve kartlarında görünür.',
                      onTap: () => context.go('/merchant/campaigns'),
                    ),
                  if (v.activeCampaigns == 0)
                    _Tip(
                      icon: LucideIcons.tag,
                      color: AppColors.brand,
                      title: 'Yayında kampanyan yok',
                      body: 'Ana sayfada görünmek için en az bir aktif kampanya gerekir.',
                      onTap: () => context.push('/merchant/campaigns/new'),
                    ),
                  if (v.flashDailyLimit > 0 && v.flashUsedToday < v.flashDailyLimit)
                    _Tip(
                      icon: LucideIcons.zap,
                      color: AppColors.flash,
                      title: 'Anlık fırsat oluştur (${v.flashDailyLimit - v.flashUsedToday} hakkın var)',
                      body: 'Kalan ürünlerini birkaç saatlik fırsatla duyur; alarm kuran müşterilere bildirim gider.',
                      onTap: () => context.push('/merchant/campaigns/new'),
                    ),
                  _Tip(
                    icon: LucideIcons.camera,
                    color: AppColors.success,
                    title: 'Görsel ve gerçek fiyat ekle',
                    body: 'Fotoğraflı ve eski/yeni fiyatı girilmiş kampanyalar daha çok ilgi görür.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Gösterim: kartının bir müşterinin ekranına gelmesi (aynı cihazda günde bir kez sayılır). '
              'Herkese aynı tıklama ya da müşteri sayısı garanti edilmez; görünme fırsatı eşit dağıtılır.',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
            ),
            const SizedBox(height: 12),
            const Divider(),
          ],
        );
      },
    );
  }
}

class _TrendTile extends StatelessWidget {
  const _TrendTile({required this.icon, required this.label, required this.value, this.previous});

  final IconData icon;
  final String label;
  final int value;
  final int? previous;

  @override
  Widget build(BuildContext context) {
    final change = previous == null ? null : VisibilityReport.change(value, previous!);
    final up = (change ?? 0) >= 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.inkSoft),
              const Spacer(),
              if (change != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (up ? AppColors.success : AppColors.danger).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  child: Text(
                    '${up ? '↑' : '↓'} %${change.abs()}',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: up ? AppColors.success : AppColors.danger),
                  ),
                ),
            ],
          ),
          Text(formatInt(value), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AppColors.inkSoft)),
        ],
      ),
    );
  }
}

/// Son 7 gün: gösterim (dolu) + görüntülenme (açık) çift sütun
class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.days});

  final List<VisibilityDay> days;

  static const _h = 130.0;
  static const _weekdays = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final maxV = days.fold<int>(1, (m, e) => [m, e.impressions, e.views].reduce((a, b) => a > b ? a : b));
    double h(int v) => v == 0 ? 2 : (v / maxV * (_h - 6)).clamp(2, _h - 6).toDouble();
    Widget legend(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 4),
        Text(t, style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Haftalık görünürlük', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            ),
            legend(AppColors.brand, 'Gösterim'),
            const SizedBox(width: 10),
            legend(AppColors.info.withValues(alpha: 0.55), 'Görüntülenme'),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: _h,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final d in days)
                Expanded(
                  child: Tooltip(
                    message: '${formatDayMonth(d.day)}: ${d.impressions} gösterim · ${d.views} görüntülenme',
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          width: 11,
                          height: h(d.impressions),
                          decoration: BoxDecoration(
                            color: AppColors.brand,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Container(
                          width: 11,
                          height: h(d.views),
                          decoration: BoxDecoration(
                            color: AppColors.info.withValues(alpha: 0.55),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: AppColors.line),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final d in days)
              Expanded(
                child: Text(
                  _weekdays[d.day.weekday - 1],
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: AppColors.inkSoft),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CompareBar extends StatelessWidget {
  const _CompareBar({required this.label, required this.value, required this.max, required this.color});

  final String label;
  final int value;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 110, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: max == 0 ? 0 : value / max,
              minHeight: 10,
              color: color,
              backgroundColor: AppColors.surfaceAlt,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 48, child: Text(formatInt(value), textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
      ],
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.icon, required this.color, required this.title, required this.body, this.onTap});

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(AppRadius.sm)),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
      subtitle: Text(body, style: const TextStyle(fontSize: 12.5)),
      trailing: onTap == null ? null : const Icon(LucideIcons.chevronRight),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.value, required this.label});

  final IconData icon;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: AppColors.inkSoft),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatInt(value), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppColors.inkSoft, height: 1.25),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tek seri sütun grafiği: son 14 günün görüntülenmesi (kampanya + profil).
/// Bir sütuna dokununca o günün değeri başlıkta gösterilir (varsayılan: bugün).
class _DailyViewsChart extends StatefulWidget {
  const _DailyViewsChart({required this.days});

  final List<DailyCount> days;

  @override
  State<_DailyViewsChart> createState() => _DailyViewsChartState();
}

class _DailyViewsChartState extends State<_DailyViewsChart> {
  int? _selected;

  static const _chartHeight = 120.0;

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final theme = Theme.of(context);
    if (days.isEmpty) return const SizedBox.shrink();

    final sel = (_selected ?? days.length - 1).clamp(0, days.length - 1);
    final d = days[sel];
    final maxV = days.fold<int>(0, (m, e) => e.views > m ? e.views : m);
    final isToday = sel == days.length - 1;
    final dayLabel = isToday ? 'Bugün' : formatDayMonthWeekday(d.day);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Günlük görüntülenme (son 14 gün)', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          '$dayLabel: ${d.views} görüntülenme · ${d.contacts} arama/WhatsApp',
          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: _chartHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, e) in days.indexed)
                Expanded(
                  child: Semantics(
                    label: '${formatDayMonth(e.day)}: ${e.views} görüntülenme',
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque, // tüm sütun yüksekliği dokunma alanı
                      onTap: () => setState(() => _selected = i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1), // sütunlar arası 2px boşluk
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 24),
                            child: Container(
                              // Sıfır günler de taban çizgisinde ince bir iz bırakır
                              height: maxV == 0 ? 2 : (e.views / maxV * (_chartHeight - 4)).clamp(2, _chartHeight - 4).toDouble(),
                              decoration: BoxDecoration(
                                color: i == sel ? AppColors.brand : AppColors.brand.withValues(alpha: 0.45),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: AppColors.line),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(formatShortDate(days.first.day), style: TextStyle(fontSize: 11, color: AppColors.inkSoft)),
            const Spacer(),
            if (maxV > 0) Text('En yüksek: $maxV', style: TextStyle(fontSize: 11, color: AppColors.inkSoft)),
            const Spacer(),
            Text('Bugün', style: TextStyle(fontSize: 11, color: AppColors.inkSoft)),
          ],
        ),
      ],
    );
  }
}

/// "Benzer esnafların ortalamasına göre %20 daha iyi" — motive edici, rakip ifşa etmeyen kıyas
class _CategoryBenchmarkCard extends ConsumerWidget {
  const _CategoryBenchmarkCard({required this.report});

  final VisibilityReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = report.category!;
    final label = ref.watch(metaProvider.select((m) => m.categoryLabel(b.key)));
    final cur = report.current;
    final mine = cur.views == 0 ? 0.0 : cur.contacts / cur.views * 100;
    final diff = b.avgConversion <= 0 ? null : ((mine - b.avgConversion) / b.avgConversion * 100).round();
    final good = (diff ?? 0) >= 0;
    final String headline;
    if (cur.views < 10) {
      headline = 'Kıyas için biraz daha görüntülenme gerekiyor';
    } else if (diff == null) {
      headline = 'Benzer esnaflarda henüz yeterli veri yok';
    } else if (diff.abs() < 5) {
      headline = 'Benzer esnaflarla aynı seviyedesin';
    } else {
      headline = good ? 'Benzer esnaflardan %$diff daha iyi dönüşüm 🎉' : 'Ortalamanın %${diff.abs()} altındasın';
    }
    final maxV = [mine, b.avgConversion, 1.0].reduce((a, c) => a > c ? a : c);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$label kategorisinde', style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(headline, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            _RateBar(label: 'Sen', value: mine, max: maxV, color: good ? AppColors.success : AppColors.brand),
            const SizedBox(height: 8),
            _RateBar(label: 'Ortalama', value: b.avgConversion, max: maxV, color: AppColors.inkSoft),
            const SizedBox(height: 10),
            Text(
              'Dönüşüm: görüntüleyenlerin arama, WhatsApp veya yol tarifine dokunma oranı. ${b.shopCount} benzer işletmenin ortalaması; isimleri gösterilmez.',
              style: TextStyle(fontSize: 12, color: AppColors.inkSoft, height: 1.35),
            ),
            if (!good && cur.views >= 10) ...[
              const SizedBox(height: 8),
              Text(
                'İpucu: net fiyat, gerçek indirim ve kaliteli fotoğraf dönüşümü artırır.',
                style: TextStyle(fontSize: 12.5, color: AppColors.ink, fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RateBar extends StatelessWidget {
  const _RateBar({required this.label, required this.value, required this.max, required this.color});

  final String label;
  final double value;
  final double max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 72, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: max == 0 ? 0 : value / max,
              minHeight: 10,
              color: color,
              backgroundColor: AppColors.surfaceAlt,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 52,
          child: Text(
            '%${value.toStringAsFixed(1).replaceAll('.', ',')}',
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

/// Aylık performans raporu: bu ay / önceki aylar (ok tuşlarıyla), bir önceki aya göre değişim
class _MonthlyReportCard extends ConsumerStatefulWidget {
  const _MonthlyReportCard();

  @override
  ConsumerState<_MonthlyReportCard> createState() => _MonthlyReportCardState();
}

class _MonthlyReportCardState extends ConsumerState<_MonthlyReportCard> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  static const _months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];

  bool get _isThisMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  void _shift(int delta) {
    Haptics.selection();
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(merchantMonthlyReportProvider(_month));
    final oldest = DateTime(DateTime.now().year, DateTime.now().month - 11);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(onPressed: _month.isAfter(oldest) ? () => _shift(-1) : null, icon: const Icon(LucideIcons.chevronLeft)),
                Expanded(
                  child: Column(
                    children: [
                      Text('Aylık rapor', style: TextStyle(fontSize: 12, color: AppColors.inkSoft, fontWeight: FontWeight.w700)),
                      Text(
                        '${_months[_month.month - 1]} ${_month.year}${_isThisMonth ? ' (devam ediyor)' : ''}',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
                IconButton(onPressed: _isThisMonth ? null : () => _shift(1), icon: const Icon(LucideIcons.chevronRight)),
              ],
            ),
            const SizedBox(height: 8),
            async.when(
              loading:
                  () => const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Shimmer(child: Skeleton(height: 120, radius: AppRadius.md)),
                  ),
              error:
                  (e, _) => Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(ApiException.from(e).message, style: TextStyle(color: AppColors.danger)),
                  ),
              data: (r) {
                final c = r.current;
                final p = r.previous;
                Widget row(IconData icon, String label, int now, int before) {
                  final ch = VisibilityReport.change(now, before);
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      children: [
                        Icon(icon, size: 18, color: AppColors.inkSoft),
                        const SizedBox(width: 10),
                        Expanded(child: Text(label)),
                        Text(formatInt(now), style: const TextStyle(fontWeight: FontWeight.w900)),
                        SizedBox(
                          width: 64,
                          child: Text(
                            ch == null ? '' : '${ch >= 0 ? '↑' : '↓'} %${ch.abs()}',
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: (ch ?? 0) >= 0 ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return Column(
                  children: [
                    row(LucideIcons.eye, 'Görüntülenme', c.views, p.views),
                    row(LucideIcons.layoutDashboard, 'Listede gösterim', c.impressions, p.impressions),
                    row(LucideIcons.route, 'Yol tarifi', c.directions, p.directions),
                    row(LucideIcons.phone, 'Arama + WhatsApp', c.calls + c.whatsapps, p.calls + p.whatsapps),
                    row(Icons.favorite_rounded, 'Yeni takipçi', c.newFollowers, p.newFollowers),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                      child: Text(
                        'Önceki aya göre değişim. Her ayın 1\'inde geçen ayın özeti bildirim olarak da gelir.',
                        style: TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
