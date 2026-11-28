import { useQuery } from '@tanstack/react-query';
import { toast } from 'sonner';
import { BadgeCheck, Ban, Calendar, Check, CheckCheck, ClipboardCheck, Hourglass, RefreshCw, X } from 'lucide-react';
import { useState } from 'react';
import { Link } from 'react-router-dom';
import { Page, Toolbar } from '../components/Layout';
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  Empty,
  ErrorState,
  Field,
  Loading,
  Modal,
  Pagination,
  Segmented,
  Switch,
  Textarea,
  Thumb,
  cn,
  runAction,
  useDialogs,
} from '../components/ui';
import { formatPrice, formatShortDate, timeAgo } from '../lib/format';
import { useCan, useDashboard, useInvalidate, useMeta } from '../lib/hooks';
import { repo } from '../lib/repo';
import type { Campaign } from '../lib/types';

const QUICK_REASONS = [
  'Fiyat bilgisi yanıltıcı veya eksik',
  'Görsel uygunsuz veya kampanyayla ilgisiz',
  'Başlık/açıklama kurallara aykırı',
  'Aynı kampanya zaten yayında',
];

export default function ModerationPage() {
  const [moderation, setModeration] = useState<'pending' | 'rejected'>('pending');
  const [page, setPage] = useState(1);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [notify, setNotify] = useState(true);
  const [busy, setBusy] = useState(false);
  const [rejecting, setRejecting] = useState<Campaign | null>(null);

  const canDo = useCan();
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const { data: dash } = useDashboard();

  const query = { status: 'active', moderation, page } as const;
  const { data, isLoading, error, refetch } = useQuery({ queryKey: ['campaigns', query], queryFn: () => repo.campaigns(query) });
  const items = data?.items ?? [];

  const refresh = () => invalidate('campaigns', 'dashboard');
  const unselect = (id: string) =>
    setSelected((s) => {
      const n = new Set(s);
      n.delete(id);
      return n;
    });

  const notifyShop = async (c: Campaign, approved: boolean, note?: string) => {
    if (!notify) return;
    await repo.notifyShop(
      c.shop.id,
      approved ? 'Kampanyanız yayında 🎉' : 'Kampanyanız onaylanmadı',
      approved ? `"${c.title}" onaylandı ve müşterilere gösteriliyor.` : `"${c.title}": ${note ?? 'Ayrıntılar için kampanyalarınıza bakın.'}`,
    );
  };

  const approve = async (c: Campaign) => {
    if (await runAction(() => repo.moderateCampaign(c.id, true), `"${c.title}" onaylandı`)) {
      unselect(c.id);
      refresh();
      await notifyShop(c, true);
    }
  };

  const reject = async (c: Campaign, note: string) => {
    if (await runAction(() => repo.moderateCampaign(c.id, false, note), 'Kampanya reddedildi, esnaf sebebi görecek')) {
      unselect(c.id);
      setRejecting(null);
      refresh();
      await notifyShop(c, false, note);
    }
  };

  const bulkApprove = async () => {
    const chosen = items.filter((c) => selected.has(c.id));
    if (!chosen.length) return;
    if (!(await confirm({ title: 'Toplu onay', message: `${chosen.length} kampanya onaylanıp yayına alınsın mı?`, confirmLabel: 'Onayla' }))) return;
    setBusy(true);
    let n = 0;
    const ok = await runAction(async () => {
      n = await repo.approveCampaigns(chosen.map((c) => c.id));
    });
    if (ok) {
      for (const c of chosen) await notifyShop(c, true);
      setSelected(new Set());
      refresh();
      toast.success(`${n} kampanya onaylandı`);
    }
    setBusy(false);
  };

  const allSelected = items.length > 0 && selected.size === items.length;

  return (
    <Page
      title="Onay Kuyruğu"
      subtitle="Yayına çıkmadan önce incelenmesi gereken kampanyalar"
      actions={
        <Button icon={RefreshCw} onClick={() => refetch()}>
          Yenile
        </Button>
      }
    >
      <Toolbar>
        <Segmented
          value={moderation}
          onChange={(v) => {
            setModeration(v);
            setPage(1);
            setSelected(new Set());
          }}
          options={[
            { value: 'pending', label: 'Bekleyen', icon: Hourglass },
            { value: 'rejected', label: 'Reddedilen', icon: Ban },
          ]}
        />
        <div className="rounded-lg bg-white px-3 py-2 ring-1 ring-gray-200">
          <Switch checked={notify} onChange={setNotify} label="Esnafa bildirim gönder" />
        </div>
      </Toolbar>

      {dash?.campaignApproval === false && (
        <div className="mb-4">
          <Alert
            tone="blue"
            action={
              canDo('super') ? (
                <Link to="/settings?tab=moderation" className="text-sm font-semibold text-blue-700 hover:underline">
                  Ayarlar
                </Link>
              ) : undefined
            }
          >
            Kampanya onayı şu an kapalı: yeni kampanyalar doğrudan yayına çıkıyor. Açmak için Uygulama Ayarları → Moderasyon.
          </Alert>
        </div>
      )}

      {moderation === 'pending' && items.length > 0 && (
        <div className="mb-3 flex flex-wrap items-center gap-3">
          <Checkbox
            checked={allSelected}
            indeterminate={selected.size > 0 && !allSelected}
            onChange={() => setSelected(allSelected ? new Set() : new Set(items.map((c) => c.id)))}
            label={selected.size ? `${selected.size} seçili` : 'Tümünü seç'}
          />
          <Button className="ml-auto" variant="success" icon={CheckCheck} disabled={!selected.size} loading={busy} onClick={bulkApprove}>
            Seçilenleri onayla
          </Button>
        </div>
      )}

      {isLoading ? (
        <Loading />
      ) : error ? (
        <ErrorState error={error} onRetry={() => refetch()} />
      ) : !items.length ? (
        <Empty
          icon={ClipboardCheck}
          title={moderation === 'pending' ? 'Onay bekleyen kampanya yok' : 'Reddedilen kampanya yok'}
          subtitle={moderation === 'pending' ? 'Yeni kampanyalar geldiğinde burada listelenir.' : undefined}
        />
      ) : (
        <>
          <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
            {items.map((c) => (
              <ReviewCard
                key={c.id}
                c={c}
                selectable={moderation === 'pending'}
                selected={selected.has(c.id)}
                onSelect={(v) =>
                  setSelected((s) => {
                    const n = new Set(s);
                    if (v) n.add(c.id);
                    else n.delete(c.id);
                    return n;
                  })
                }
                onApprove={() => approve(c)}
                onReject={moderation === 'pending' ? () => setRejecting(c) : undefined}
              />
            ))}
          </div>
          {data && (
            <div className="mt-4">
              <Pagination page={data.page} total={data.total} hasMore={data.hasMore} onPage={setPage} />
            </div>
          )}
        </>
      )}

      {rejecting && <RejectModal key={rejecting.id} campaign={rejecting} onClose={() => setRejecting(null)} onReject={(n) => reject(rejecting, n)} />}
    </Page>
  );
}

function ReviewCard({
  c,
  selectable,
  selected,
  onSelect,
  onApprove,
  onReject,
}: {
  c: Campaign;
  selectable: boolean;
  selected: boolean;
  onSelect: (v: boolean) => void;
  onApprove: () => void;
  onReject?: () => void;
}) {
  const meta = useMeta();
  return (
    <div className={cn('flex flex-col overflow-hidden rounded-xl border bg-white shadow-card', selected ? 'border-brand-500 ring-2 ring-brand-200' : 'border-gray-200')}>
      <div className="relative aspect-video">
        <Thumb url={c.image?.url} className="h-full w-full" />
        {selectable && (
          <label className="absolute left-2 top-2 flex h-8 w-8 cursor-pointer items-center justify-center rounded-full bg-white shadow">
            <input type="checkbox" checked={selected} onChange={(e) => onSelect(e.target.checked)} className="h-4 w-4 rounded border-gray-300 text-brand-600 focus:ring-brand-500" />
          </label>
        )}
        {c.discountPercent != null && (
          <span className="absolute right-2 top-2">
            <Badge tone="brand" solid>
              %{c.discountPercent} indirim
            </Badge>
          </span>
        )}
      </div>
      <div className="flex flex-1 flex-col p-4">
        <h3 className="font-extrabold text-gray-900">{c.title}</h3>
        <div className="mt-1 flex flex-wrap items-center gap-1 text-[13px] text-gray-500">
          <Link to={`/shops/${c.shop.id}`} className="font-semibold text-gray-700 hover:underline">
            {c.shop.name}
          </Link>
          {c.shop.isVerified && <BadgeCheck size={14} className="text-blue-600" />}
          <span>· {meta.districtLabel(c.shop.district)}</span>
        </div>
        <div className="mt-2 flex flex-wrap gap-1.5">
          {c.newPrice != null && c.oldPrice != null && (
            <Badge tone="green">
              {formatPrice(c.newPrice)} (eski {formatPrice(c.oldPrice)})
            </Badge>
          )}
          <Badge icon={Calendar}>
            {formatShortDate(c.startsAt)} – {formatShortDate(c.endsAt)}
          </Badge>
          {c.createdAt && <Badge tone="blue">Gönderim: {timeAgo(c.createdAt)}</Badge>}
        </div>
        {c.description && <p className="mt-2 line-clamp-4 text-[13px] leading-relaxed text-gray-700">{c.description}</p>}
        {c.moderationStatus === 'rejected' && c.moderationNote && (
          <div className="mt-2 rounded-lg bg-red-50 px-3 py-2 text-[12.5px] font-medium text-red-700">Red sebebi: {c.moderationNote}</div>
        )}
        <div className="mt-auto flex gap-2 pt-4">
          {onReject && (
            <Button className="flex-1 text-red-600" icon={X} onClick={onReject}>
              Reddet
            </Button>
          )}
          <Button className="flex-1" variant="success" icon={Check} onClick={onApprove}>
            {c.moderationStatus === 'rejected' ? 'Yine de onayla' : 'Onayla'}
          </Button>
        </div>
      </div>
    </div>
  );
}

function RejectModal({ campaign, onClose, onReject }: { campaign: Campaign; onClose: () => void; onReject: (note: string) => Promise<void> }) {
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const valid = note.trim().length >= 3;
  return (
    <Modal
      open
      onClose={onClose}
      title="Kampanyayı reddet"
      size="sm"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button
            variant="danger"
            disabled={!valid}
            loading={busy}
            onClick={async () => {
              setBusy(true);
              await onReject(note.trim());
              setBusy(false);
            }}
          >
            Reddet
          </Button>
        </>
      }
    >
      <p className="mb-3 font-semibold text-gray-900">"{campaign.title}"</p>
      <div className="mb-3 flex flex-wrap gap-1.5">
        {QUICK_REASONS.map((r) => (
          <button key={r} type="button" onClick={() => setNote(r)} className="rounded-full bg-gray-100 px-3 py-1 text-xs font-medium text-gray-700 hover:bg-gray-200">
            {r}
          </button>
        ))}
      </div>
      <Field label="Red sebebi (esnafa gösterilir)" hint="Esnaf kampanyayı düzelttiğinde tekrar onay kuyruğuna düşer.">
        <Textarea autoFocus maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} rows={3} />
      </Field>
    </Modal>
  );
}
