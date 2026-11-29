import { useQuery } from '@tanstack/react-query';
import { Broom, CheckCircle2, Cloud, HardDrive, Image as ImageIcon, Link2Off, RefreshCw, Upload } from 'lucide-react';
import { Page } from '../components/Layout';
import { Alert, Badge, Button, Card, ErrorState, Kpi, Loading, Table, cn, runAction, useDialogs } from '../components/ui';
import { formatDateTime, formatInt } from '../lib/format';
import { useCan, useInvalidate } from '../lib/hooks';
import type { Tone } from '../lib/labels';
import { repo } from '../lib/repo';
import type { StorageLevel } from '../lib/types';

const GB = 1024 ** 3;

export function formatBytes(b: number): string {
  if (b >= GB) return `${(b / GB).toLocaleString('tr-TR', { maximumFractionDigits: 2 })} GB`;
  if (b >= 1024 ** 2) return `${(b / 1024 ** 2).toLocaleString('tr-TR', { maximumFractionDigits: 1 })} MB`;
  return `${Math.round(b / 1024).toLocaleString('tr-TR')} KB`;
}

const KIND_LABEL: Record<string, string> = {
  campaign: 'Kampanya görseli',
  thumbnail: 'Küçük resim',
  logo: 'İşletme logosu',
  cover: 'İşletme kapağı',
  banner: 'Banner',
  avatar: 'Profil fotoğrafı',
  category: 'Kategori görseli',
};

const LEVEL: Record<StorageLevel, { tone: Tone; label: string; text: string }> = {
  normal: { tone: 'green', label: 'Normal', text: 'Depolama kullanımı normal.' },
  info: { tone: 'blue', label: 'Bilgi', text: 'Kullanım 5 GB\'ı geçti. Günlük temizlik devam ediyor.' },
  cleanup: { tone: 'amber', label: 'Temizlik', text: 'Kullanım yüksek: bitmiş kampanyaların görselleri daha erken (30 gün) siliniyor.' },
  warn: { tone: 'red', label: 'Uyarı', text: 'Kullanım kritik seviyeye yakın: bitmiş kampanya görselleri 14 gün sonra siliniyor. Kota sınırına ulaşılırsa yeni yükleme durur.' },
  blocked: { tone: 'red', label: 'Yükleme durdu', text: 'Kota sınırına ulaşıldı: yeni görsel yüklenemiyor. Temizliği çalıştırın veya kotayı gözden geçirin.' },
};

export default function StoragePage() {
  const can = useCan();
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const { data, isLoading, error, refetch, isFetching } = useQuery({ queryKey: ['storage'], queryFn: repo.storageOverview });

  const runCleanup = async () => {
    if (!(await confirm({ title: 'Temizliği şimdi çalıştır', message: 'Hiçbir kayda bağlı olmayan ve 24 saatten eski görseller ile arşiv süresi dolan kampanya görselleri silinecek. Devam edilsin mi?', confirmLabel: 'Çalıştır' }))) return;
    const ok = await runAction(() => repo.runStorageCleanup(), 'Temizlik tamamlandı');
    if (ok) invalidate('storage');
  };

  return (
    <Page
      title="Görsel Depolama"
      subtitle="Cloudflare R2 · tüm görseller WebP olarak, içerik özetiyle (SHA-256) adlandırılır ve CDN'de 1 yıl önbelleğe alınır"
      actions={
        <>
          {can('super') && (
            <Button icon={Broom} onClick={runCleanup}>
              Temizliği çalıştır
            </Button>
          )}
          <Button icon={RefreshCw} onClick={() => refetch()} loading={isFetching && !isLoading}>
            Yenile
          </Button>
        </>
      }
    >
      {isLoading ? (
        <Loading />
      ) : error ? (
        <ErrorState error={error} onRetry={() => refetch()} />
      ) : data ? (
        <div className="space-y-5">
          <Alert tone={LEVEL[data.level].tone} icon={data.level === 'normal' ? CheckCircle2 : HardDrive}>
            <span className="font-semibold">{LEVEL[data.level].label}:</span> {LEVEL[data.level].text}
          </Alert>

          <Card title="Kota" subtitle={`${formatBytes(data.usageBytes)} / ${data.limits.blockGb} GB kullanılıyor`}>
            <UsageBar used={data.usageBytes} limits={data.limits} />
          </Card>

          <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            <Kpi label="Toplam dosya" value={formatInt(data.totalCount)} icon={ImageIcon} tone="brand" />
            <Kpi label="Son 7 günde yükleme" value={formatInt(data.uploads7d)} icon={Upload} tone="blue" />
            <Kpi
              label="Bağlanmayı bekleyen"
              value={formatInt(data.byStatus.pending?.count ?? 0)}
              hint={data.byStatus.pending ? formatBytes(data.byStatus.pending.bytes) : undefined}
              icon={Cloud}
              tone="amber"
            />
            <Kpi
              label="Kullanılmayan (silinecek)"
              value={formatInt(data.byStatus.orphaned?.count ?? 0)}
              hint={data.byStatus.orphaned ? formatBytes(data.byStatus.orphaned.bytes) : undefined}
              icon={Link2Off}
              tone="red"
            />
          </div>

          <div className="grid gap-5 lg:grid-cols-2">
            <Card title="Görsel türleri" subtitle="Ortalama boyut hedefle karşılaştırılabilir" padded={false}>
              <Table
                columns={['Tür', 'Adet', 'Toplam', 'Ortalama']}
                numeric={[1, 2, 3]}
                empty="Henüz görsel yüklenmedi"
                rows={data.byKind.map((k) => [KIND_LABEL[k.kind] ?? k.kind, formatInt(k.count), formatBytes(k.bytes), formatBytes(k.avgBytes)])}
              />
            </Card>

            <Card title="Otomatik temizlik" subtitle="Her gün 03:30'da çalışır">
              <ul className="space-y-2 text-[13.5px] text-gray-700">
                <li>• Yüklenip hiçbir kayda bağlanmayan görseller 24 saat sonra silinir.</li>
                <li>• Değiştirilen logo, kapak ve kampanya görsellerinin eski sürümleri 24 saat sonra silinir.</li>
                <li>• Silinen kampanyaların başka yerde kullanılmayan görselleri silinir.</li>
                <li>
                  • Bitmiş kampanyaların görselleri <b>{data.limits.archiveDays} gün</b> sonra kaldırılır (kota doldukça bu süre 30 → 14 → 7 güne iner).
                </li>
                <li>• Aynı görsel birden fazla yerde kullanılıyorsa tek kopya saklanır.</li>
              </ul>
              <div className="mt-4 rounded-lg bg-gray-50 p-3 text-[13px] text-gray-600">
                {data.lastCleanup ? (
                  <>
                    Son çalışma: <b>{formatDateTime(data.lastCleanup.at)}</b> · {formatInt(data.lastCleanup.deleted)} dosya silindi
                    {data.lastCleanup.failed ? <span className="text-red-600"> · {data.lastCleanup.failed} başarısız</span> : null}
                    {data.lastCleanup.archivedCampaigns ? <> · {formatInt(data.lastCleanup.archivedCampaigns)} arşiv görseli kaldırıldı</> : null}
                  </>
                ) : (
                  'Temizlik henüz çalışmadı.'
                )}
              </div>
            </Card>
          </div>
        </div>
      ) : null}
    </Page>
  );
}

function UsageBar({ used, limits }: { used: number; limits: { infoGb: number; cleanupGb: number; warnGb: number; blockGb: number } }) {
  const max = limits.blockGb * GB * 1.05;
  const pct = (v: number) => `${Math.min(100, (v / max) * 100)}%`;
  const marks = [
    { at: limits.infoGb, label: 'Bilgi' },
    { at: limits.cleanupGb, label: 'Temizlik' },
    { at: limits.warnGb, label: 'Uyarı' },
    { at: limits.blockGb, label: 'Durdur' },
  ];
  const ratio = used / (limits.blockGb * GB);
  return (
    <div className="pb-6">
      <div className="relative h-3 overflow-hidden rounded-full bg-gray-100">
        <div
          className={cn('h-full rounded-full transition-all', ratio >= limits.warnGb / limits.blockGb ? 'bg-red-500' : ratio >= limits.cleanupGb / limits.blockGb ? 'bg-amber-500' : 'bg-emerald-500')}
          style={{ width: pct(used) }}
        />
      </div>
      <div className="relative mt-1">
        {marks.map((m) => (
          <div key={m.label} className="absolute -translate-x-1/2 text-center" style={{ left: pct(m.at * GB) }}>
            <div className="mx-auto h-2 w-px bg-gray-300" />
            <div className="whitespace-nowrap text-[11px] text-gray-500">
              {m.at} GB <Badge tone="gray">{m.label}</Badge>
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
