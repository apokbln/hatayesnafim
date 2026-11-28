import { useQuery } from '@tanstack/react-query';
import { Check, EyeOff, Flag, RefreshCw, Store, Tag, Undo2, X } from 'lucide-react';
import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { Page, Toolbar } from '../components/Layout';
import { Badge, Button, Empty, ErrorState, ExportButton, Field, Loading, Modal, Pagination, Segmented, Textarea, runAction } from '../components/ui';
import { formatDateTime } from '../lib/format';
import { useInvalidate } from '../lib/hooks';
import type { Tone } from '../lib/labels';
import { repo } from '../lib/repo';
import type { Report } from '../lib/types';

const STATUS: Record<Report['status'], { label: string; tone: Tone }> = {
  open: { label: 'Açık', tone: 'red' },
  resolved: { label: 'Gereği yapıldı', tone: 'green' },
  dismissed: { label: 'Haksız bulundu', tone: 'gray' },
};

type Pending = { report: Report; status: 'resolved' | 'dismissed'; hide: boolean; success: string };

export default function ReportsPage() {
  const [status, setStatus] = useState<string>('open');
  const [page, setPage] = useState(1);
  const [pending, setPending] = useState<Pending | null>(null);
  const invalidate = useInvalidate();
  const navigate = useNavigate();

  const { data, isLoading, error, refetch } = useQuery({
    queryKey: ['reports', status, page],
    queryFn: () => repo.reports(status || null, page),
  });

  const update = async (r: Report, s: string, note: string | null, hide: boolean, success: string) => {
    if (await runAction(() => repo.updateReport(r.id, s, note, hide), success)) {
      invalidate('reports', 'dashboard', ...(hide ? ['campaigns'] : []));
      return true;
    }
    return false;
  };

  return (
    <Page
      title="Şikayetler"
      subtitle="Kullanıcıların bildirdiği kampanya ve işletmeler"
      actions={
        <>
          <ExportButton base="sikayetler" load={() => repo.export('reports')} />
          <Button icon={RefreshCw} onClick={() => refetch()}>
            Yenile
          </Button>
        </>
      }
    >
      <Toolbar>
        <Segmented
          value={status}
          onChange={(v) => {
            setStatus(v);
            setPage(1);
          }}
          options={[
            { value: 'open', label: 'Açık' },
            { value: 'resolved', label: 'Gereği yapıldı' },
            { value: 'dismissed', label: 'Haksız' },
            { value: '', label: 'Tümü' },
          ]}
        />
      </Toolbar>

      {isLoading ? (
        <Loading />
      ) : error ? (
        <ErrorState error={error} onRetry={() => refetch()} />
      ) : !data?.items.length ? (
        <Empty icon={Flag} title={status === 'open' ? 'Açık şikayet yok' : 'Şikayet bulunamadı'} />
      ) : (
        <div className="space-y-3">
          {data.items.map((r) => {
            const isCampaign = !!r.campaignId || r.targetType === 'campaign';
            const st = STATUS[r.status];
            return (
              <div key={r.id} className="rounded-xl border border-gray-200 bg-white p-4 shadow-card">
                <div className="flex items-start gap-3">
                  <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-gray-100 text-gray-500">
                    {isCampaign ? <Tag size={18} /> : <Store size={18} />}
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="font-bold text-gray-900">{isCampaign ? r.campaignTitle ?? '(silinmiş kampanya)' : r.shopName ?? '(silinmiş işletme)'}</div>
                    <div className="text-[13px] text-gray-500">{isCampaign ? `Kampanya · ${r.shopName ?? '(silinmiş işletme)'}` : 'İşletme'}</div>
                  </div>
                  <Badge tone={st.tone}>{st.label}</Badge>
                </div>
                <div className="mt-3 text-sm font-semibold text-gray-800">Sebep: {r.reasonLabel}</div>
                {r.note && <p className="mt-1 text-sm text-gray-700">"{r.note}"</p>}
                <div className="mt-1 text-[12.5px] text-gray-500">
                  {r.reporter ? `${r.reporter.name} (${r.reporter.email})` : 'Misafir kullanıcı'} · {formatDateTime(r.createdAt)}
                </div>
                {r.adminNote && <div className="mt-1 text-[12.5px] italic text-gray-600">Yönetici notu: {r.adminNote}</div>}
                <div className="mt-3 flex flex-wrap gap-2">
                  {r.shopId && (
                    <Button size="sm" variant="ghost" icon={Store} onClick={() => navigate(`/shops/${r.shopId}`)}>
                      İşletmeye git
                    </Button>
                  )}
                  {r.status === 'open' ? (
                    <>
                      {r.campaignId && (
                        <Button
                          size="sm"
                          variant="ghost"
                          icon={EyeOff}
                          className="text-red-600"
                          onClick={() => setPending({ report: r, status: 'resolved', hide: true, success: 'Kampanya gizlendi, şikayet kapatıldı' })}
                        >
                          Kampanyayı gizle
                        </Button>
                      )}
                      <Button size="sm" variant="ghost" icon={Check} onClick={() => setPending({ report: r, status: 'resolved', hide: false, success: 'Şikayet kapatıldı' })}>
                        Gereği yapıldı
                      </Button>
                      <Button size="sm" variant="ghost" icon={X} onClick={() => setPending({ report: r, status: 'dismissed', hide: false, success: 'Şikayet haksız olarak kapatıldı' })}>
                        Haksız
                      </Button>
                    </>
                  ) : (
                    <Button size="sm" variant="ghost" icon={Undo2} onClick={() => update(r, 'open', null, false, 'Şikayet yeniden açıldı')}>
                      Yeniden aç
                    </Button>
                  )}
                </div>
              </div>
            );
          })}
          <Pagination page={data.page} total={data.total} hasMore={data.hasMore} onPage={setPage} />
        </div>
      )}

      {pending && (
        <NoteModal
          key={pending.report.id + pending.status + pending.hide}
          title={pending.hide ? 'Kampanyayı gizle ve kapat' : pending.status === 'dismissed' ? 'Haksız bulundu' : 'Gereği yapıldı'}
          onClose={() => setPending(null)}
          onSave={async (note) => {
            if (await update(pending.report, pending.status, note || null, pending.hide, pending.success)) setPending(null);
          }}
        />
      )}
    </Page>
  );
}

function NoteModal({ title, onClose, onSave }: { title: string; onClose: () => void; onSave: (note: string) => Promise<void> }) {
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  return (
    <Modal
      open
      onClose={onClose}
      title={title}
      size="sm"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button
            variant="primary"
            loading={busy}
            onClick={async () => {
              setBusy(true);
              await onSave(note.trim());
              setBusy(false);
            }}
          >
            Kaydet
          </Button>
        </>
      }
    >
      <Field label="Not (isteğe bağlı)" hint="Ör. esnafla görüşüldü, fiyat düzeltildi">
        <Textarea autoFocus maxLength={300} rows={3} value={note} onChange={(e) => setNote(e.target.value)} />
      </Field>
    </Modal>
  );
}
