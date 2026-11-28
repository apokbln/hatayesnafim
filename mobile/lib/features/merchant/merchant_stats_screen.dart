import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/app_theme.dart';
import '../../core/network/api_exception.dart';
import '../../core/widgets/common.dart';
import 'merchant_home.dart';
import 'merchant_providers.dart';

/// Esnafın "kampanyalarım işe yarıyor mu?" sorusunun cevabı:
/// son 30 günün görüntülenme / arama / WhatsApp sayıları, 14 günlük grafik ve en çok ilgi gören kampanyalar.
class MerchantStatsScreen extends ConsumerWidget {
  const MerchantStatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(merchantStatsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('İstatistikler'), actions: const [MerchantMenuButton()]),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(message: ApiException.from(e).message, onRetry: () => ref.invalidate(merchantStatsProvider)),
        data: (s) => RefreshIndicator(
          onRefresh: () => ref.refresh(merchantStatsProvider.future),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (s.isEmpty)
                Card(
                  color: AppColors.brandSoft,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(Icons.insights_outlined, color: AppColors.inkSoft),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Henüz veri yok. Kampanyalarınız müşteriler tarafından görüntülendikçe ve size ulaşıldıkça '
                            'sayılar burada görünecek.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Text('Son 30 gün', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              Row(
                children: [
                  _Metric(icon: Icons.visibility_outlined, value: s.campaignViews30, label: 'Kampanya\ngörüntülenme'),
                  const SizedBox(width: 10),
                  _Metric(icon: Icons.storefront_outlined, value: s.shopViews30, label: 'İşletme profili\nziyareti'),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _Metric(icon: Icons.call_outlined, value: s.calls30, label: 'Arama\nbutonuna basan'),
                  const SizedBox(width: 10),
                  _Metric(icon: Icons.chat_outlined, value: s.whatsapps30, label: 'WhatsApp\nbutonuna basan'),
                ],
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: _DailyViewsChart(days: s.daily),
                ),
              ),
              const SectionTitle('En çok ilgi gören kampanyalar'),
              if (s.topCampaigns.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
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
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(width: 48, height: 48, child: AppNetworkImage(url: c.imageUrl, placeholderIcon: Icons.local_offer_outlined)),
                          ),
                          title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            '${c.views} görüntülenme · ${c.calls} arama · ${c.whatsapps} WhatsApp${c.isExpired ? ' · sona erdi' : ''}',
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Başından beri: ${s.totalViews} kampanya görüntülenmesi · ${s.totalCalls} arama · ${s.totalWhatsapps} WhatsApp · '
                '${s.totalCampaigns} kampanya (${s.activeCampaigns} yayında)',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
              ),
              const SizedBox(height: 6),
              Text(
                'Aynı kişinin kısa süre içinde tekrar bakması veya araması bir kez sayılır. '
                'Kimin baktığı ya da aradığı kaydedilmez. Aramanın gerçekten yapılıp yapılmadığı bilinemez; '
                'sayı, butona basılma sayısıdır.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.inkSoft),
              ),
            ],
          ),
        ),
      ),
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
                    Text(NumberFormat.decimalPattern('tr_TR').format(value),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                    Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.inkSoft, height: 1.25)),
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
    final dayLabel = isToday ? 'Bugün' : DateFormat('d MMMM EEEE', 'tr_TR').format(d.day);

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
                    label: '${DateFormat('d MMMM', 'tr_TR').format(e.day)}: ${e.views} görüntülenme',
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
        const Divider(height: 1, thickness: 1, color: AppColors.line),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(DateFormat('d MMM', 'tr_TR').format(days.first.day), style: const TextStyle(fontSize: 11, color: AppColors.inkSoft)),
            const Spacer(),
            if (maxV > 0) Text('En yüksek: $maxV', style: const TextStyle(fontSize: 11, color: AppColors.inkSoft)),
            const Spacer(),
            const Text('Bugün', style: TextStyle(fontSize: 11, color: AppColors.inkSoft)),
          ],
        ),
      ],
    );
  }
}
