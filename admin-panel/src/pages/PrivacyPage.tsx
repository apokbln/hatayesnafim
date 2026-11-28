import { useQuery } from '@tanstack/react-query';
import { CheckCircle2, Clock, Download, Hourglass, Mail, Phone, ShieldCheck, Trash2, XCircle } from 'lucide-react';
import { useEffect, useState } from 'react';
import { toast } from 'sonner';
import { Page, Toolbar } from '../components/Layout';
import {
  Alert,
  Badge,
  Button,
  Card,
  Empty,
  ErrorState,
  ExportButton,
  Field,
  Loading,
  Modal,
  Pagination,
  Segmented,
  Textarea,
  cn,
  runAction,
  useDialogs,
} from '../components/ui';
import { errorMessage } from '../lib/api';
import { downloadJson } from '../lib/download';
import { daysUntil, formatDate, formatDateTime, formatPhone, timeAgo } from '../lib/format';
import { useInvalidate } from '../lib/hooks';
import { privacyKindLabel, privacyStatusLabel, userRoleLabel, type Tone } from '../lib/labels';
import { repo } from '../lib/repo';
import type { PrivacyRequest, PrivacyStatus } from '../lib/types';

type Filter = 'pending' | 'open' | 'in_progress' | 'completed' | 'rejected' | 'all';

const statusTone: Record<PrivacyStatus, Tone> = { open: 'blue', in_progress: 'amber', completed: 'green', rejected: 'gray' };

export default function PrivacyPage() {
  const [filter, setFilter] = useState<Filter>('pending');
  const [page, setPage] = useState(1);
  const [finish, setFinish] = useState<{ req: PrivacyRequest; status: 'completed' | 'rejected' } | null>(null);
  const invalidate = useInvalidate();
  useEffect(() => setPage(1), [filter]);

  const query = useQuery({
    queryKey: ['privacy', filter, page],
    queryFn: () => repo.privacyRequests(filter === 'all' ? null : filter, page),
    placeholderData: (prev) => prev,
  });

  const refresh = () => invalidate('privacy', 'dashboard');

  return (
    <Page
      title="KVKK Başvuruları"
      subtitle="Kişisel verilerle ilgili bilgi, kopya, silme, düzeltme ve itiraz talepleri"
      actions={<ExportButton base="kvkk-basvurulari" load={() => repo.export('privacy')} />}
    >
      <div className="mb-4">
        <Alert tone="amber" icon={Clock}>
          KVKK md. 13 uyarınca başvurular <strong>en geç 30 gün içinde</strong> sonuçlandırılmalı ve başvuru sahibine yazılı olarak bildirilmelidir. Süresi yaklaşan ve geçen
          başvurular kırmızı ile işaretlenir.
        </Alert>
      </div>
      <Toolbar>
        <Segmented<Filter>
          value={filter}
          onChange={setFilter}
          options={[
            { value: 'pending', label: 'Bekleyen' },
            { value: 'open', label: 'Yeni' },
            { value: 'in_progress', label: 'İşlemde' },
            { value: 'completed', label: 'Tamamlandı' },
            { value: 'rejected', label: 'Reddedildi' },
            { value: 'all', label: 'Tümü' },
          ]}
        />
      </Toolbar>

      {query.isLoading ? (
        <Loading />
      ) : query.error ? (
        <ErrorState error={query.error} onRetry={() => query.refetch()} />
      ) : !query.data?.items.length ? (
        <Card>
          <Empty icon={ShieldCheck} title={filter === 'pending' ? 'Bekleyen başvuru yok' : 'Başvuru bulunamadı'} subtitle="Kullanıcılar uygulamadaki Hesabım → KVKK başvurusu formundan başvurabilir." />
        </Card>
      ) : (
        <>
          <div className="grid gap-4 xl:grid-cols-2">
            {query.data.items.map((r) => (
              <RequestCard key={r.id} req={r} onChanged={refresh} onFinish={(status) => setFinish({ req: r, status })} />
            ))}
          </div>
          <div className="mt-4">
            <Pagination page={query.data.page} total={query.data.total} hasMore={query.data.hasMore} onPage={setPage} />
          </div>
        </>
      )}

      {finish && (
        <FinishModal
          req={finish.req}
          status={finish.status}
          onClose={() => setFinish(null)}
          onDone={() => {
            setFinish(null);
            refresh();
          }}
        />
      )}
    </Page>
  );
}

function RequestCard({ req: r, onChanged, onFinish }: { req: PrivacyRequest; onChanged: () => void; onFinish: (s: 'completed' | 'rejected') => void }) {
  const { confirm } = useDialogs();
  const open = r.status === 'open' || r.status === 'in_progress';
  const days = daysUntil(r.dueAt);
  const overdue = open && days < 0;
  const soon = open && days >= 0 && days <= 5;
  const user = r.user;
  const canDelete = !!user && user.role !== 'admin';

  const exportData = async () => {
    if (!user) return;
    try {
      downloadJson('kullanici-verisi', await repo.exportUserData(user.id));
      toast.success('Kişisel veriler indirildi (JSON) — başvuru sahibine iletebilirsiniz');
    } catch (e) {
      toast.error(errorMessage(e));
    }
  };

  const deleteAccount = async () => {
    if (!user) return;
    const ok = await confirm({
      title: 'Hesap ve veriler kalıcı olarak silinsin mi?',
      message: (
        <>
          <strong>{user.name}</strong> ({user.email}) hesabı silinecek.
          {user.role === 'merchant' && ' İşletmesi, tüm kampanyaları ve görselleri de silinir.'} Ödeme kayıtları yasal saklama süresi boyunca tutulur. Bu işlem geri alınamaz.
        </>
      ),
      confirmLabel: 'Kalıcı olarak sil',
      danger: true,
    });
    if (!ok) return;
    if (!(await runAction(() => repo.deleteUser(user.id), 'Hesap ve ilişkili veriler silindi'))) return;
    onChanged();
    if (open && (await confirm({ title: 'Başvuru tamamlansın mı?', message: 'Hesap silindi. Başvuruyu "Tamamlandı" olarak işaretleyip yanıt yazmak ister misiniz?', confirmLabel: 'Tamamla' }))) {
      onFinish('completed');
    }
  };

  return (
    <article className={cn('flex flex-col rounded-xl border bg-white shadow-card', overdue ? 'border-red-300 ring-1 ring-red-200' : 'border-gray-200')}>
      <header className="flex flex-wrap items-start gap-2 border-b border-gray-100 px-5 py-4">
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <h3 className="font-bold text-gray-900">{privacyKindLabel[r.kind]}</h3>
            {r.kind === 'deletion' && open && <Badge tone="red">Silme talebi</Badge>}
          </div>
          <p className="mt-0.5 text-xs text-gray-500" title={formatDateTime(r.createdAt)}>
            Başvuru: {formatDate(r.createdAt)} · {timeAgo(r.createdAt)}
          </p>
        </div>
        <Badge tone={statusTone[r.status]}>{privacyStatusLabel[r.status]}</Badge>
      </header>

      <div className="flex-1 space-y-3 px-5 py-4 text-sm">
        <div className="space-y-1">
          <div className="font-semibold text-gray-900">{r.name}</div>
          <div className="flex flex-wrap gap-x-4 gap-y-1 text-[13px] text-gray-600">
            <a href={`mailto:${r.email}`} className="inline-flex items-center gap-1.5 hover:text-brand-700">
              <Mail size={14} /> {r.email}
            </a>
            {r.phone && (
              <span className="inline-flex items-center gap-1.5">
                <Phone size={14} /> {formatPhone(r.phone)}
              </span>
            )}
          </div>
        </div>

        {r.message && <p className="whitespace-pre-line rounded-lg bg-gray-50 px-3 py-2 text-[13px] text-gray-700">“{r.message}”</p>}

        <div className="flex flex-wrap items-center gap-2 text-[13px]">
          {open ? (
            <span
              className={cn(
                'inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 font-semibold',
                overdue ? 'bg-red-600 text-white' : soon ? 'bg-red-50 text-red-700' : 'bg-gray-100 text-gray-700',
              )}
            >
              <Hourglass size={13} />
              {overdue ? `Süresi geçti (${Math.abs(days)} gün)` : days === 0 ? 'Bugün son gün' : `${days} gün kaldı`}
            </span>
          ) : (
            r.completedAt && <span className="text-gray-500">Sonuçlandı: {formatDate(r.completedAt)}</span>
          )}
          <span className="text-gray-400">Son tarih: {formatDate(r.dueAt)}</span>
        </div>

        <div className="rounded-lg border border-gray-100 px-3 py-2 text-[13px]">
          {user ? (
            <span>
              Eşleşen hesap: <strong>{user.name}</strong> · {userRoleLabel(user.role)}
              {!user.isActive && <span className="text-red-600"> · devre dışı</span>}
            </span>
          ) : (
            <span className="text-gray-500">Bu e-posta ile kayıtlı hesap bulunamadı (misafir başvurusu veya hesap silinmiş).</span>
          )}
        </div>

        {(r.response || r.adminNote) && (
          <div className="space-y-1.5 text-[13px]">
            {r.response && (
              <p>
                <span className="font-semibold text-gray-700">Başvuru sahibine yanıt: </span>
                {r.response}
              </p>
            )}
            {r.adminNote && (
              <p className="text-gray-500">
                <span className="font-semibold">İç not: </span>
                {r.adminNote}
              </p>
            )}
          </div>
        )}
        {r.handledByName && <p className="text-xs text-gray-400">İşlemi yapan: {r.handledByName}</p>}
      </div>

      <footer className="flex flex-wrap gap-2 border-t border-gray-100 bg-gray-50/60 px-5 py-3">
        {r.status === 'open' && (
          <Button size="sm" icon={Clock} onClick={async () => (await runAction(() => repo.updatePrivacyRequest(r.id, 'in_progress'), 'Başvuru işleme alındı')) && onChanged()}>
            İşleme al
          </Button>
        )}
        {open && (
          <>
            <Button size="sm" variant="success" icon={CheckCircle2} onClick={() => onFinish('completed')}>
              Tamamla
            </Button>
            <Button size="sm" variant="ghost" icon={XCircle} className="text-red-600" onClick={() => onFinish('rejected')}>
              Reddet
            </Button>
          </>
        )}
        {!open && (
          <Button size="sm" variant="ghost" onClick={async () => (await runAction(() => repo.updatePrivacyRequest(r.id, 'open'), 'Başvuru yeniden açıldı')) && onChanged()}>
            Yeniden aç
          </Button>
        )}
        <span className="flex-1" />
        {user && (
          <Button size="sm" icon={Download} onClick={exportData}>
            Verileri indir
          </Button>
        )}
        {canDelete && (
          <Button size="sm" variant={r.kind === 'deletion' && open ? 'danger' : 'secondary'} icon={Trash2} onClick={deleteAccount}>
            Hesabı sil
          </Button>
        )}
      </footer>
    </article>
  );
}

function FinishModal({ req, status, onClose, onDone }: { req: PrivacyRequest; status: 'completed' | 'rejected'; onClose: () => void; onDone: () => void }) {
  const [response, setResponse] = useState(req.response ?? '');
  const [note, setNote] = useState(req.adminNote ?? '');
  const [busy, setBusy] = useState(false);
  const reject = status === 'rejected';
  const valid = !reject || response.trim().length >= 3;

  const save = async () => {
    setBusy(true);
    const ok = await runAction(
      () => repo.updatePrivacyRequest(req.id, status, response.trim() || null, note.trim() || null),
      reject ? 'Başvuru reddedildi' : 'Başvuru tamamlandı',
    );
    setBusy(false);
    if (ok) onDone();
  };

  return (
    <Modal
      open
      onClose={onClose}
      title={reject ? 'Başvuruyu reddet' : 'Başvuruyu tamamla'}
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant={reject ? 'danger' : 'success'} loading={busy} disabled={!valid} onClick={save}>
            {reject ? 'Reddet' : 'Tamamlandı olarak işaretle'}
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <p className="text-sm text-gray-600">
          <strong>{req.name}</strong> · {privacyKindLabel[req.kind]}
        </p>
        <Field
          label="Başvuru sahibine yanıt"
          hint={reject ? 'Ret gerekçesi zorunludur; başvuru sahibi uygulamada görür.' : 'Başvuru sahibi bu yanıtı uygulamada "Başvurularım" bölümünde görür.'}
        >
          <Textarea
            autoFocus
            rows={4}
            maxLength={2000}
            value={response}
            onChange={(e) => setResponse(e.target.value)}
            placeholder={reject ? 'Örn. Kimlik doğrulaması yapılamadığı için talebiniz sonuçlandırılamadı.' : 'Örn. Verileriniz e-posta adresinize gönderildi.'}
          />
        </Field>
        <Field label="İç not (yalnızca yöneticiler görür)">
          <Textarea rows={2} maxLength={1000} value={note} onChange={(e) => setNote(e.target.value)} />
        </Field>
      </div>
    </Modal>
  );
}
