import { keepPreviousData, useQuery } from '@tanstack/react-query';
import { BadgeCheck, PlusCircle } from 'lucide-react';
import { useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { toast } from 'sonner';
import { Page, Toolbar } from '../components/Layout';
import { TempPasswordModal } from '../components/modals';
import { Avatar, Badge, Button, Card, Empty, ErrorState, ExportButton, Loading, Pagination, SearchInput, Segmented, Select } from '../components/ui';
import { formatDate, formatPhone } from '../lib/format';
import { useCan, useInvalidate, useMeta } from '../lib/hooks';
import { shopStatusLabel, shopStatusTone, type Tone } from '../lib/labels';
import { repo } from '../lib/repo';
import type { Subscription } from '../lib/types';
import { ShopFormModal } from './shopForms';

export function subscriptionText(s: Subscription) {
  if (!s.endsAt) return 'Abonelik yok';
  return s.isActive ? `${formatDate(s.endsAt)} · ${s.daysLeft} gün` : `Bitti: ${formatDate(s.endsAt)}`;
}
export function subscriptionTone(s: Subscription): Tone {
  if (!s.isActive) return 'red';
  return s.daysLeft <= 7 ? 'amber' : 'green';
}

export default function ShopsPage() {
  const [params, setParams] = useSearchParams();
  const navigate = useNavigate();
  const meta = useMeta();
  const can = useCan();
  const invalidate = useInvalidate();
  const status = params.get('status');
  const subscription = params.get('subscription');
  const district = params.get('district');
  const q = params.get('q') ?? '';
  const page = Number(params.get('page') ?? 1) || 1;
  const [creating, setCreating] = useState(params.get('new') === '1');
  const [temp, setTemp] = useState<{ name: string; email: string; password: string; phone?: string | null; shopId: string } | null>(null);

  const update = (patch: Record<string, string | null>) =>
    setParams((p) => {
      const n = new URLSearchParams(p);
      for (const [k, v] of Object.entries(patch)) v == null || v === '' ? n.delete(k) : n.set(k, v);
      if (!('page' in patch)) n.delete('page');
      n.delete('new');
      return n;
    });

  const query = { status, subscription, district, q, page };
  const list = useQuery({ queryKey: ['shops', query], queryFn: () => repo.shops(query), placeholderData: keepPreviousData });

  return (
    <Page
      title="Esnaflar"
      subtitle="Başvurular, abonelikler ve doğrulama rozetleri"
      actions={
        <>
          <ExportButton base="esnaflar" load={() => repo.export('shops')} />
          {can('super') && (
            <Button variant="primary" icon={PlusCircle} onClick={() => setCreating(true)}>
              Yeni esnaf
            </Button>
          )}
        </>
      }
    >
      <Toolbar>
        <Segmented
          value={status}
          onChange={(v) => update({ status: v })}
          options={[
            { value: null, label: 'Tümü' },
            { value: 'pending', label: 'Bekleyen' },
            { value: 'approved', label: 'Onaylı' },
            { value: 'rejected', label: 'Reddedilen' },
            { value: 'suspended', label: 'Askıda' },
          ]}
        />
        <Select value={subscription ?? ''} onChange={(e) => update({ subscription: e.target.value })} className="w-auto min-w-[200px]">
          <option value="">Tüm abonelikler</option>
          <option value="active">Aktif</option>
          <option value="expiring">7 gün içinde bitecek</option>
          <option value="expired">Süresi dolmuş</option>
          <option value="none">Hiç başlamamış</option>
          <option value="verified">Doğrulanmış işletmeler</option>
        </Select>
        <Select value={district ?? ''} onChange={(e) => update({ district: e.target.value })} className="w-auto min-w-[160px]">
          <option value="">Tüm ilçeler</option>
          {meta.districts.map((d) => (
            <option key={d.key} value={d.key}>
              {d.label}
            </option>
          ))}
        </Select>
        <SearchInput value={q} onSearch={(v) => update({ q: v })} placeholder="İşletme adı" className="w-full sm:w-64" />
      </Toolbar>

      <Card padded={false}>
        {list.isLoading ? (
          <Loading />
        ) : list.error || !list.data ? (
          <ErrorState error={list.error} onRetry={() => list.refetch()} />
        ) : list.data.items.length === 0 ? (
          <Empty title="Kayıt bulunamadı" subtitle="Filtreleri değiştirmeyi deneyin." />
        ) : (
          <div className="divide-y divide-gray-100">
            {list.data.items.map((s) => (
              <button
                key={s.id}
                type="button"
                onClick={() => navigate(`/shops/${s.id}`)}
                className="flex w-full flex-col gap-3 px-5 py-3.5 text-left transition hover:bg-gray-50 sm:flex-row sm:items-center"
              >
                <div className="flex min-w-0 flex-1 items-center gap-3">
                  <Avatar url={s.logoUrl} name={s.name} size={42} />
                  <div className="min-w-0">
                    <div className="flex items-center gap-1.5 font-semibold text-gray-900">
                      <span className="truncate">{s.name}</span>
                      {s.isVerified && <BadgeCheck size={16} className="shrink-0 text-blue-600" />}
                    </div>
                    <div className="truncate text-[13px] text-gray-500">
                      {meta.categoryLabel(s.category)} · {meta.districtLabel(s.district)}
                      {s.owner && ` · ${s.owner.name} · ${formatPhone(s.owner.phone ?? s.phone)}`}
                    </div>
                  </div>
                </div>
                <div className="flex flex-wrap items-center gap-2 sm:justify-end">
                  <Badge tone={shopStatusTone[s.status]}>{shopStatusLabel[s.status]}</Badge>
                  <Badge tone={subscriptionTone(s.subscription)}>{subscriptionText(s.subscription)}</Badge>
                </div>
              </button>
            ))}
          </div>
        )}
        {list.data && (
          <div className="px-5 pb-3">
            <Pagination page={list.data.page} total={list.data.total} hasMore={list.data.hasMore} onPage={(p) => update({ page: String(p) })} />
          </div>
        )}
      </Card>

      <ShopFormModal
        open={creating}
        onClose={() => setCreating(false)}
        onSubmit={async (body) => {
          const r = await repo.createShop(body);
          invalidate('shops', 'dashboard');
          setCreating(false);
          const owner = body.owner as { name: string; email: string; phone?: string };
          toast.success('Esnaf oluşturuldu');
          setTemp({ name: owner.name, email: owner.email, password: r.temporaryPassword, phone: owner.phone ?? r.shop.whatsapp ?? r.shop.phone, shopId: r.shop.id });
        }}
      />
      <TempPasswordModal
        data={temp}
        onClose={() => {
          const id = temp?.shopId;
          setTemp(null);
          if (id) navigate(`/shops/${id}`);
        }}
      />
    </Page>
  );
}
