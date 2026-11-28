import { useQuery } from '@tanstack/react-query';
import {
  ChevronDown,
  Download,
  Flag,
  Gavel,
  History,
  LayoutTemplate,
  Megaphone,
  ShieldCheck,
  SlidersHorizontal,
  Store,
  Tag,
  User,
  type LucideIcon,
} from 'lucide-react';
import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { Page, Toolbar } from '../components/Layout';
import { Card, Empty, ErrorState, ExportButton, Loading, Pagination, SearchInput, Select, cn } from '../components/ui';
import { formatDateTime, timeAgo } from '../lib/format';
import { AUDIT_GROUPS, auditLabel } from '../lib/labels';
import { repo } from '../lib/repo';
import type { AuditEntry } from '../lib/types';

function groupIcon(action: string): { Icon: LucideIcon; tone: string } {
  const g = action.split('.')[0];
  switch (g) {
    case 'shop':
      return { Icon: Store, tone: 'bg-emerald-50 text-emerald-700' };
    case 'campaign':
      return { Icon: Tag, tone: 'bg-blue-50 text-blue-700' };
    case 'report':
      return { Icon: Flag, tone: 'bg-red-50 text-red-700' };
    case 'config':
    case 'maintenance':
    case 'flag':
    case 'lookup':
      return { Icon: SlidersHorizontal, tone: 'bg-gray-100 text-gray-700' };
    case 'banner':
    case 'announcement':
    case 'content':
      return { Icon: LayoutTemplate, tone: 'bg-violet-50 text-violet-700' };
    case 'legal':
    case 'faq':
      return { Icon: Gavel, tone: 'bg-amber-50 text-amber-700' };
    case 'message':
    case 'template':
      return { Icon: Megaphone, tone: 'bg-brand-50 text-brand-700' };
    case 'user':
      return { Icon: User, tone: 'bg-sky-50 text-sky-700' };
    case 'privacy':
      return { Icon: ShieldCheck, tone: 'bg-teal-50 text-teal-700' };
    case 'export':
      return { Icon: Download, tone: 'bg-gray-100 text-gray-700' };
    default:
      return { Icon: History, tone: 'bg-gray-100 text-gray-700' };
  }
}

const DETAIL_LABELS: Record<string, string> = {
  reason: 'Sebep',
  note: 'Not',
  trialDays: 'Deneme süresi (gün)',
  extendDays: 'Eklenen gün',
  endsAt: 'Yeni bitiş',
  amount: 'Tutar',
  fields: 'Alanlar',
  shop: 'İşletme',
  kind: 'Tür',
  until: 'Bitiş',
  rank: 'Sıra',
  active: 'Aktif',
  audience: 'Hedef kitle',
  channel: 'Kanal',
  targetCount: 'Hedef',
  successCount: 'Ulaşan',
  scheduledAt: 'Gönderim zamanı',
  adminRole: 'Rol',
  email: 'E-posta',
  role: 'Hesap türü',
  owner: 'Hesap sahibi',
  version: 'Sürüm',
  count: 'Adet',
  hideCampaign: 'Kampanya gizlendi',
  from: 'Başlangıç',
  to: 'Bitiş',
};

function formatDetail(v: unknown): string {
  if (v == null) return '—';
  if (typeof v === 'boolean') return v ? 'Evet' : 'Hayır';
  if (Array.isArray(v)) return v.map(formatDetail).join(', ');
  if (typeof v === 'object') return JSON.stringify(v);
  const s = String(v);
  if (/^\d{4}-\d{2}-\d{2}T/.test(s)) return formatDateTime(s);
  return s;
}

export default function AuditPage() {
  const [q, setQ] = useState('');
  const [action, setAction] = useState('');
  const [page, setPage] = useState(1);
  useEffect(() => setPage(1), [q, action]);

  const query = useQuery({
    queryKey: ['audit', q, action, page],
    queryFn: () => repo.audit(q, action || null, page),
    placeholderData: (prev) => prev,
  });

  return (
    <Page
      title="İşlem Kaydı"
      subtitle="Hangi yönetici, ne zaman, neyi değiştirdi"
      actions={<ExportButton base="islem-kaydi" load={() => repo.export('audit')} />}
    >
      <Toolbar>
        <SearchInput value={q} onSearch={setQ} placeholder="Yönetici veya hedef adı" className="w-full sm:w-72" />
        <Select value={action} onChange={(e) => setAction(e.target.value)} className="w-full sm:w-56">
          {AUDIT_GROUPS.map((g) => (
            <option key={g.value} value={g.value}>
              {g.label}
            </option>
          ))}
        </Select>
      </Toolbar>
      <Card padded={false}>
        {query.isLoading ? (
          <Loading />
        ) : query.error ? (
          <ErrorState error={query.error} onRetry={() => query.refetch()} />
        ) : !query.data?.items.length ? (
          <Empty icon={History} title="Kayıt bulunamadı" subtitle="Yöneticilerin yaptığı işlemler burada listelenir." />
        ) : (
          <>
            <ol className="relative px-4 py-2">
              {query.data.items.map((e, i) => (
                <AuditRow key={e.id} entry={e} last={i === query.data.items.length - 1} />
              ))}
            </ol>
            <div className="px-4 pb-3">
              <Pagination page={query.data.page} total={query.data.total} hasMore={query.data.hasMore} onPage={setPage} />
            </div>
          </>
        )}
      </Card>
    </Page>
  );
}

function AuditRow({ entry: e, last }: { entry: AuditEntry; last: boolean }) {
  const [open, setOpen] = useState(false);
  const { Icon, tone } = groupIcon(e.action);
  const details = Object.entries(e.details ?? {}).filter(([, v]) => v != null);
  const target =
    e.targetLabel &&
    (e.targetType === 'shop' && e.targetId ? (
      <Link to={`/shops/${e.targetId}`} className="font-semibold text-brand-700 hover:underline">
        {e.targetLabel}
      </Link>
    ) : (
      <span className="font-semibold text-gray-900">{e.targetLabel}</span>
    ));

  return (
    <li className="relative flex gap-3 py-3">
      {!last && <span className="absolute left-[17px] top-12 bottom-0 w-px bg-gray-200" />}
      <span className={cn('relative z-[1] flex h-9 w-9 shrink-0 items-center justify-center rounded-full', tone)}>
        <Icon size={17} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-x-2">
          <p className="text-sm text-gray-700">
            <span className="font-bold text-gray-900">{e.actorName ?? 'Sistem'}</span> {auditLabel(e.action).toLocaleLowerCase('tr-TR')}
            {target && <>: {target}</>}
          </p>
          <span className="ml-auto whitespace-nowrap text-xs text-gray-400" title={formatDateTime(e.createdAt)}>
            {timeAgo(e.createdAt)}
          </span>
        </div>
        <div className="mt-0.5 flex items-center gap-2 text-xs text-gray-400">
          <span className="font-mono">{e.action}</span>
          <span>·</span>
          <span>{formatDateTime(e.createdAt)}</span>
          {details.length > 0 && (
            <button type="button" onClick={() => setOpen((o) => !o)} className="inline-flex items-center gap-0.5 font-semibold text-gray-500 hover:text-gray-800">
              Ayrıntılar <ChevronDown size={13} className={cn('transition', open && 'rotate-180')} />
            </button>
          )}
        </div>
        {open && details.length > 0 && (
          <dl className="mt-2 grid gap-x-4 gap-y-1 rounded-lg bg-gray-50 px-3 py-2 text-[13px] sm:grid-cols-[160px_1fr]">
            {details.map(([k, v]) => (
              <div key={k} className="contents">
                <dt className="text-gray-500">{DETAIL_LABELS[k] ?? k}</dt>
                <dd className="break-words font-medium text-gray-800">{formatDetail(v)}</dd>
              </div>
            ))}
          </dl>
        )}
      </div>
    </li>
  );
}
