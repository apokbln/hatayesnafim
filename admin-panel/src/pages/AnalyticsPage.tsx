import { useQuery } from '@tanstack/react-query';
import { BadgeCheck, BarChart3, Download, Eye, MessageCircle, Phone, RefreshCcw, Store, Tag, Wallet } from 'lucide-react';
import { useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { CHART_COLORS, HBars, TrendChart } from '../components/charts';
import { Page } from '../components/Layout';
import { Avatar, Button, Card, ErrorState, ExportButton, IconButton, Input, Kpi, Loading, Segmented, Table, Tabs, Thumb } from '../components/ui';
import { downloadCsv } from '../lib/download';
import { formatDate, formatInt, formatPrice, formatShortDate, isoDate } from '../lib/format';
import { useCan, useMeta, useTabParam } from '../lib/hooks';
import { repo } from '../lib/repo';
import type { BreakdownRow } from '../lib/types';

const TABS = ['engagement', 'revenue'] as const;

export default function AnalyticsPage() {
  const can = useCan();
  const finance = can('finance');
  const [tab, setTab] = useTabParam<(typeof TABS)[number]>('engagement', finance ? TABS : ['engagement']);
  return (
    <Page title="Analiz ve Raporlar" subtitle="Görüntülenme, iletişim, ilçe ve kategori kırılımları; gelir ve abonelik yenileme oranı">
      <div className="mb-5">
        <Tabs
          value={tab}
          onChange={setTab}
          tabs={[
            { key: 'engagement', label: 'Etkileşim', icon: BarChart3 },
            ...(finance ? [{ key: 'revenue' as const, label: 'Gelir ve abonelik', icon: Wallet }] : []),
          ]}
        />
      </div>
      {tab === 'revenue' && finance ? <Revenue /> : <Engagement />}
    </Page>
  );
}

// ---------------------------------------------------------------------------
// Etkileşim
// ---------------------------------------------------------------------------

function delta(now: number, before: number) {
  return before === 0 ? null : (now - before) / before;
}

function Engagement() {
  const meta = useMeta();
  const [preset, setPreset] = useState<number | null>(30);
  const [custom, setCustom] = useState<{ from: string; to: string }>(() => {
    const to = new Date();
    return { from: isoDate(new Date(to.getTime() - 29 * 86400000)), to: isoDate(to) };
  });

  const range = useMemo(() => {
    if (preset) {
      const to = new Date();
      to.setHours(0, 0, 0, 0);
      return { from: new Date(to.getTime() - (preset - 1) * 86400000), to };
    }
    return { from: new Date(`${custom.from}T00:00`), to: new Date(`${custom.to}T00:00`) };
  }, [preset, custom]);

  const q = useQuery({ queryKey: ['analytics', isoDate(range.from), isoDate(range.to)], queryFn: () => repo.analytics(range.from, range.to) });

  const toolbar = (
    <div className="mb-5 flex flex-wrap items-center gap-3">
      <Segmented
        value={preset}
        onChange={setPreset}
        options={[
          { value: 7, label: '7 gün' },
          { value: 30, label: '30 gün' },
          { value: 90, label: '90 gün' },
          { value: 365, label: '1 yıl' },
          { value: null, label: 'Özel' },
        ]}
      />
      {preset == null && (
        <div className="flex items-center gap-2">
          <Input type="date" value={custom.from} max={custom.to} onChange={(e) => setCustom((c) => ({ ...c, from: e.target.value }))} className="w-40" />
          <span className="text-gray-400">–</span>
          <Input type="date" value={custom.to} min={custom.from} max={isoDate(new Date())} onChange={(e) => setCustom((c) => ({ ...c, to: e.target.value }))} className="w-40" />
        </div>
      )}
      <div className="ml-auto">
        <ExportButton base="isletme-istatistik" label="İşletme bazında indir" load={() => repo.export('shop_stats', range.from, range.to)} />
      </div>
    </div>
  );

  if (q.isLoading) return <>{toolbar}<Loading /></>;
  if (q.error || !q.data) return <>{toolbar}<ErrorState error={q.error} onRetry={() => q.refetch()} /></>;
  const a = q.data;
  const t = a.totals;
  const p = a.previousTotals;
  const views = t.campaignViews + t.shopViews;
  const daily = a.daily.map((x) => ({ ...x, label: formatShortDate(x.day) }));

  const breakdown = (title: string, rows: BreakdownRow[], color: string, base: string) => (
    <Card
      title={title}
      subtitle="Görüntülenme + iletişim"
      actions={
        <IconButton
          icon={Download}
          title="CSV indir"
          onClick={() =>
            downloadCsv(
              base,
              ['Ad', 'Kampanya görüntülenme', 'Profil görüntülenme', 'Arama', 'WhatsApp', 'Onaylı işletme', 'Yayındaki kampanya'],
              rows.map((r) => [r.label, r.campaignViews, r.shopViews, r.calls, r.whatsapps, r.shops, r.activeCampaigns]),
            )
          }
        />
      }
    >
      <HBars items={rows.map((r) => ({ label: r.label, value: r.views + r.contacts }))} color={color} />
      <div className="mt-5">
        <Table
          columns={['Ad', 'Görüntülenme', 'Arama', 'WhatsApp', 'İşletme', 'Kampanya']}
          numeric={[1, 2, 3, 4, 5]}
          rows={rows.slice(0, 15).map((r) => [r.label, formatInt(r.views), formatInt(r.calls), formatInt(r.whatsapps), r.shops, r.activeCampaigns])}
        />
      </div>
    </Card>
  );

  return (
    <div className="space-y-5">
      {toolbar}
      <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
        <Kpi label="Toplam görüntülenme" value={formatInt(views)} icon={Eye} tone="brand" delta={delta(views, p.campaignViews + p.shopViews)} />
        <Kpi label="Kampanya görüntülenme" value={formatInt(t.campaignViews)} icon={Tag} tone="purple" delta={delta(t.campaignViews, p.campaignViews)} />
        <Kpi label="Telefonla arama" value={formatInt(t.calls)} icon={Phone} tone="blue" delta={delta(t.calls, p.calls)} />
        <Kpi label="WhatsApp yönlendirme" value={formatInt(t.whatsapps)} icon={MessageCircle} tone="green" delta={delta(t.whatsapps, p.whatsapps)} />
      </div>

      <Card title="Günlük etkileşim" subtitle={`${formatDate(range.from)} – ${formatDate(range.to)} · değişim oranları bir önceki eşit süreye göre`}>
        <TrendChart
          data={daily}
          xKey="label"
          bars={daily.length <= 31}
          height={280}
          series={[
            { key: 'views', label: 'Görüntülenme', color: CHART_COLORS.brand },
            { key: 'calls', label: 'Arama', color: CHART_COLORS.blue },
            { key: 'whatsapps', label: 'WhatsApp', color: CHART_COLORS.green },
          ]}
        />
      </Card>

      <div className="grid gap-5 xl:grid-cols-2">
        {breakdown('İlçelere göre', a.byDistrict, CHART_COLORS.brand, 'ilce-istatistik')}
        {breakdown('Kategorilere göre', a.byCategory, CHART_COLORS.purple, 'kategori-istatistik')}
      </div>

      <div className="grid gap-5 xl:grid-cols-2">
        <Card title="En çok etkileşim alan esnaflar">
          {a.topShops.length === 0 ? (
            <p className="text-sm text-gray-500">Bu aralıkta veri yok</p>
          ) : (
            <ol className="divide-y divide-gray-100">
              {a.topShops.map((s, i) => (
                <li key={s.id}>
                  <Link to={`/shops/${s.id}`} className="flex items-center gap-3 py-2.5 hover:bg-gray-50/70">
                    <span className="w-5 text-center text-xs font-bold text-gray-400">{i + 1}</span>
                    <Avatar url={s.logoUrl} name={s.name} size={34} />
                    <div className="min-w-0 flex-1">
                      <div className="flex items-center gap-1 truncate font-semibold text-gray-900">
                        {s.name} {s.isVerified && <BadgeCheck size={15} className="shrink-0 text-blue-600" />}
                      </div>
                      <div className="text-xs text-gray-500">
                        {meta.districtLabel(s.district)} · {meta.categoryLabel(s.category)}
                      </div>
                    </div>
                    <div className="text-right text-xs">
                      <div className="font-bold text-gray-900">{formatInt(s.views)} gör.</div>
                      <div className="text-gray-500">{formatInt(s.contacts)} iletişim</div>
                    </div>
                  </Link>
                </li>
              ))}
            </ol>
          )}
        </Card>
        <Card title="En çok görüntülenen kampanyalar" subtitle="Aralıkta yayında olan kampanyalar (toplam sayaçlar)">
          {a.topCampaigns.length === 0 ? (
            <p className="text-sm text-gray-500">Bu aralıkta veri yok</p>
          ) : (
            <ul className="divide-y divide-gray-100">
              {a.topCampaigns.map((c) => (
                <li key={c.id}>
                  <Link to={`/shops/${c.shopId}`} className="flex items-center gap-3 py-2.5 hover:bg-gray-50/70">
                    <Thumb url={c.imageUrl} className="h-11 w-11 shrink-0 rounded-lg" />
                    <div className="min-w-0 flex-1">
                      <div className="truncate font-semibold text-gray-900">{c.title}</div>
                      <div className="truncate text-xs text-gray-500">
                        {c.shopName} · {meta.districtLabel(c.district)}
                      </div>
                    </div>
                    <div className="text-right text-xs">
                      <div className="font-bold text-gray-900">{formatInt(c.viewCount)} gör.</div>
                      <div className="text-gray-500">{formatInt(c.callCount + c.whatsappCount)} iletişim</div>
                    </div>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </Card>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Gelir ve abonelik
// ---------------------------------------------------------------------------

const MONTHS = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
const monthLabel = (ym: string) => {
  const [y, m] = ym.split('-');
  return `${MONTHS[(Number(m) || 1) - 1]} ${y.slice(2)}`;
};

function Revenue() {
  const [months, setMonths] = useState(12);
  const q = useQuery({ queryKey: ['revenue', months], queryFn: () => repo.revenue(months) });

  const toolbar = (
    <div className="mb-5 flex flex-wrap items-center gap-3">
      <Segmented
        value={months}
        onChange={setMonths}
        options={[
          { value: 6, label: '6 ay' },
          { value: 12, label: '12 ay' },
          { value: 24, label: '24 ay' },
        ]}
      />
      <div className="ml-auto flex gap-2">
        <Link to="/payments">
          <Button>Ödemeler</Button>
        </Link>
        <ExportButton base="odemeler" label="Ödemeleri indir" load={() => repo.export('payments')} />
      </div>
    </div>
  );
  if (q.isLoading) return <>{toolbar}<Loading /></>;
  if (q.error || !q.data) return <>{toolbar}<ErrorState error={q.error} onRetry={() => q.refetch()} /></>;
  const r = q.data;
  const due = r.months.reduce((a, m) => a + m.due, 0);
  const renewed = r.months.reduce((a, m) => a + m.renewed, 0);
  const rate = due ? renewed / due : null;
  const last = r.months[r.months.length - 1];
  const mrr = (r.activeSubscriptions * r.priceTry * 30) / (r.periodDays || 30);
  const data = r.months.map((m) => ({ ...m, label: monthLabel(m.month), churned: m.due - m.renewed }));

  return (
    <div className="space-y-5">
      {toolbar}
      <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
        <Kpi label={`Toplam gelir (${months} ay)`} value={formatPrice(r.totalRevenue)} icon={Wallet} tone="teal" />
        <Kpi label="Bu ay gelir" value={formatPrice(last?.revenue ?? 0)} icon={BarChart3} tone="green" />
        <Kpi label="Aktif abonelik" value={formatInt(r.activeSubscriptions)} icon={Store} tone="blue" hint={`Tahmini aylık gelir: ${formatPrice(mrr)}`} />
        <Kpi
          label="Abonelik yenileme oranı"
          value={rate == null ? '—' : `%${(rate * 100).toFixed(0)}`}
          icon={RefreshCcw}
          tone="purple"
          hint={rate == null ? 'Henüz biten dönem yok' : `Ayrılma (churn): %${((1 - rate) * 100).toFixed(0)}`}
        />
      </div>
      <Card title="Aylık gelir">
        <TrendChart data={data} xKey="label" bars format={(v) => formatPrice(v)} series={[{ key: 'revenue', label: 'Tahsilat (₺)', color: CHART_COLORS.teal }]} />
      </Card>
      <Card
        title="Abonelik yenileme"
        subtitle='Bir dönem bittiğinde 14 gün içinde yeni dönem başladıysa "yenilendi", başlamadıysa "ayrıldı" sayılır. Ücretsiz deneme dönemleri dahildir.'
      >
        <TrendChart
          data={data}
          xKey="label"
          bars
          stacked
          height={220}
          series={[
            { key: 'renewed', label: 'Yenilendi', color: CHART_COLORS.green },
            { key: 'churned', label: 'Ayrıldı', color: CHART_COLORS.red },
          ]}
        />
        <div className="mt-5">
          <Table
            columns={['Ay', 'Gelir', 'Ücretli ödeme', 'Yeni esnaf', 'Biten dönem', 'Yenilenen', 'Yenileme', 'Ay sonu aktif']}
            numeric={[1, 2, 3, 4, 5, 6, 7]}
            rows={[...data].reverse().map((m) => [
              m.label,
              formatPrice(m.revenue),
              m.paidCount,
              m.newShops,
              m.due,
              m.renewed,
              m.due ? `%${((m.renewed / m.due) * 100).toFixed(0)}` : '—',
              m.activeAtEnd,
            ])}
          />
        </div>
      </Card>
    </div>
  );
}
