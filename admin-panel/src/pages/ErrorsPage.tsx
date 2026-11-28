import { useQuery } from '@tanstack/react-query';
import { AlertOctagon, Bug, Check, Copy, RefreshCw, ShieldCheck, Trash2, Undo2 } from 'lucide-react';
import { useState } from 'react';
import { toast } from 'sonner';
import { Page, Toolbar } from '../components/Layout';
import { Badge, Button, Empty, ErrorState, IconButton, Loading, Modal, Pagination, Segmented, runAction, useDialogs } from '../components/ui';
import { formatDateTime, formatInt } from '../lib/format';
import { useInvalidate } from '../lib/hooks';
import { repo } from '../lib/repo';
import type { ClientError } from '../lib/types';

export default function ErrorsPage() {
  const [resolved, setResolved] = useState<'open' | 'resolved' | 'all'>('open');
  const [page, setPage] = useState(1);
  const [detail, setDetail] = useState<ClientError | null>(null);
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();

  const filter = resolved === 'all' ? null : resolved === 'resolved';
  const { data, isLoading, error, refetch } = useQuery({
    queryKey: ['clientErrors', resolved, page],
    queryFn: () => repo.clientErrors(filter, page),
  });

  const after = () => invalidate('clientErrors', 'dashboard');

  const toggle = async (e: ClientError) => {
    if (await runAction(() => repo.setClientErrorResolved(e.id, !e.resolved), e.resolved ? 'Kayıt tekrar açıldı' : 'Çözüldü olarak işaretlendi')) after();
  };

  const clean = async () => {
    if (!(await confirm({ title: 'Çözülmüş kayıtları sil', message: '"Çözüldü" olarak işaretlenen tüm hata kayıtları silinsin mi?', confirmLabel: 'Sil', danger: true }))) return;
    if (await runAction(() => repo.deleteResolvedClientErrors(), 'Çözülmüş kayıtlar silindi')) after();
  };

  return (
    <Page
      title="Uygulama Hataları"
      subtitle="Mobil uygulamada yakalanan hatalar (aynı hata tek kayıtta toplanır)"
      actions={
        <>
          <Button icon={Trash2} onClick={clean}>
            Çözülmüşleri temizle
          </Button>
          <Button icon={RefreshCw} onClick={() => refetch()}>
            Yenile
          </Button>
        </>
      }
    >
      <Toolbar>
        <Segmented
          value={resolved}
          onChange={(v) => {
            setResolved(v);
            setPage(1);
          }}
          options={[
            { value: 'open', label: 'Açık' },
            { value: 'resolved', label: 'Çözüldü' },
            { value: 'all', label: 'Tümü' },
          ]}
        />
      </Toolbar>

      {isLoading ? (
        <Loading />
      ) : error ? (
        <ErrorState error={error} onRetry={() => refetch()} />
      ) : !data?.items.length ? (
        <Empty icon={ShieldCheck} title="Hata kaydı yok" subtitle="Uygulamada yakalanmamış bir hata olursa burada görünür (geliştirme modundaki hatalar gönderilmez)." />
      ) : (
        <div className="space-y-2.5">
          {data.items.map((e) => {
            const first = e.message.split('\n')[0];
            return (
              <div
                key={e.id}
                onClick={() => setDetail(e)}
                className="flex cursor-pointer items-center gap-3 rounded-xl border border-gray-200 bg-white p-3.5 shadow-card transition hover:bg-gray-50/70"
              >
                <span className={e.fatal ? 'text-red-600' : 'text-amber-600'}>{e.fatal ? <AlertOctagon size={20} /> : <Bug size={20} />}</span>
                <div className="min-w-0 flex-1">
                  <div className="truncate font-semibold text-gray-900">{first.length > 160 ? `${first.slice(0, 160)}…` : first}</div>
                  <div className="text-[12.5px] text-gray-500">
                    {[`${formatInt(e.count)} kez`, e.platform, e.appVersion && `v${e.appVersion}`, `Son: ${formatDateTime(e.lastSeenAt)}`].filter(Boolean).join(' · ')}
                  </div>
                </div>
                {e.resolved && <Badge tone="green">Çözüldü</Badge>}
                <IconButton
                  icon={e.resolved ? Undo2 : Check}
                  title={e.resolved ? 'Tekrar aç' : 'Çözüldü olarak işaretle'}
                  tone={e.resolved ? undefined : 'success'}
                  onClick={(ev) => {
                    ev.stopPropagation();
                    toggle(e);
                  }}
                />
              </div>
            );
          })}
          <Pagination page={data.page} total={data.total} hasMore={data.hasMore} onPage={setPage} />
        </div>
      )}

      {detail && (
        <Modal
          open
          onClose={() => setDetail(null)}
          title="Hata ayrıntısı"
          size="lg"
          footer={
            <>
              <Button
                icon={Copy}
                onClick={async () => {
                  await navigator.clipboard.writeText(`${detail.message}\n${detail.context ?? ''}\n${detail.stack ?? ''}`);
                  toast.success('Kopyalandı');
                }}
              >
                Kopyala
              </Button>
              <Button variant="primary" onClick={() => setDetail(null)}>
                Kapat
              </Button>
            </>
          }
        >
          <div className="mb-3 flex flex-wrap gap-1.5">
            {detail.fatal && <Badge tone="red">Ölümcül</Badge>}
            <Badge>{formatInt(detail.count)} kez</Badge>
            {detail.platform && <Badge tone="blue">{detail.platform}</Badge>}
            {detail.appVersion && <Badge>v{detail.appVersion}</Badge>}
            <Badge>İlk: {formatDateTime(detail.firstSeenAt)}</Badge>
            <Badge>Son: {formatDateTime(detail.lastSeenAt)}</Badge>
          </div>
          <pre className="max-h-[60vh] overflow-auto whitespace-pre-wrap break-words rounded-lg bg-gray-900 p-4 font-mono text-[12px] leading-relaxed text-gray-100">
            {[detail.message, detail.context ? `\nBağlam: ${detail.context}` : '', detail.stack ? `\n${detail.stack}` : ''].join('\n')}
          </pre>
        </Modal>
      )}
    </Page>
  );
}
