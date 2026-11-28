import { useQuery } from '@tanstack/react-query';
import { BadgeCheck, CheckCircle2, Eye, EyeOff, RefreshCw, Star, Store, Tag, Trash2, X } from 'lucide-react';
import { useState } from 'react';
import { Link, useNavigate, useSearchParams } from 'react-router-dom';
import { Page, Toolbar } from '../components/Layout';
import { FeatureModal } from '../components/modals';
import { Badge, Button, Empty, ErrorState, ExportButton, Field, IconButton, Loading, Pagination, SearchInput, Select, Thumb, runAction, useDialogs } from '../components/ui';
import { formatDate, formatInt, formatPrice, formatShortDate } from '../lib/format';
import { useCan, useInvalidate, useMeta } from '../lib/hooks';
import { campaignStatusLabel, campaignStatusTone } from '../lib/labels';
import { repo, type CampaignQuery } from '../lib/repo';
import type { Campaign } from '../lib/types';

export default function CampaignsPage() {
  const [params, setParams] = useSearchParams();
  const shopId = params.get('shopId');
  const moderation = params.get('moderation');
  const [status, setStatus] = useState<string>('active');
  const [hidden, setHidden] = useState<string>('');
  const [featured, setFeatured] = useState<string>('');
  const [q, setQ] = useState('');
  const [page, setPage] = useState(1);
  const [featureFor, setFeatureFor] = useState<Campaign | null>(null);

  const meta = useMeta();
  const canDo = useCan();
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const navigate = useNavigate();

  const query: CampaignQuery = {
    shopId,
    status: status || null,
    moderation: moderation || null,
    hidden: hidden === '' ? null : hidden === 'true',
    featured: featured === '' ? null : featured === 'true',
    q,
    page,
  };
  const { data, isLoading, error, refetch } = useQuery({ queryKey: ['campaigns', query], queryFn: () => repo.campaigns(query) });

  const setParam = (k: string, v: string | null) => {
    setParams(
      (p) => {
        const n = new URLSearchParams(p);
        if (v) n.set(k, v);
        else n.delete(k);
        return n;
      },
      { replace: true },
    );
    setPage(1);
  };

  const after = () => invalidate('campaigns', 'dashboard', 'featured');
  const act = async (fn: () => Promise<unknown>, msg: string) => {
    if (await runAction(fn, msg)) after();
  };

  const remove = async (c: Campaign) => {
    if (await confirm({ title: 'Kampanyayı sil', message: `"${c.title}" kalıcı olarak silinsin mi?`, confirmLabel: 'Sil', danger: true })) {
      await act(() => repo.deleteCampaign(c.id), 'Kampanya silindi');
    }
  };

  return (
    <Page
      title="Kampanyalar"
      subtitle={shopId ? 'Tek işletmenin kampanyaları' : 'Tüm işletmelerin kampanyaları: gizle, sil, onayla, vitrine al'}
      actions={
        <>
          {shopId && (
            <Button icon={X} variant="ghost" onClick={() => setParam('shopId', null)}>
              İşletme filtresini kaldır
            </Button>
          )}
          <ExportButton base="kampanyalar" load={() => repo.export('campaigns')} />
          <Button icon={RefreshCw} onClick={() => refetch()}>
            Yenile
          </Button>
        </>
      }
    >
      <Toolbar>
        <Field label="Süre" className="w-40">
          <Select value={status} onChange={(e) => { setStatus(e.target.value); setPage(1); }}>
            <option value="">Tümü</option>
            <option value="active">Devam eden</option>
            <option value="expired">Biten</option>
          </Select>
        </Field>
        <Field label="Onay" className="w-44">
          <Select value={moderation ?? ''} onChange={(e) => setParam('moderation', e.target.value || null)}>
            <option value="">Tümü</option>
            <option value="pending">Onay bekleyen</option>
            <option value="approved">Onaylı</option>
            <option value="rejected">Reddedilen</option>
          </Select>
        </Field>
        <Field label="Görünürlük" className="w-40">
          <Select value={hidden} onChange={(e) => { setHidden(e.target.value); setPage(1); }}>
            <option value="">Tümü</option>
            <option value="false">Görünür</option>
            <option value="true">Admin gizledi</option>
          </Select>
        </Field>
        <Field label="Vitrin" className="w-40">
          <Select value={featured} onChange={(e) => { setFeatured(e.target.value); setPage(1); }}>
            <option value="">Tümü</option>
            <option value="true">Vitrinde</option>
            <option value="false">Vitrinde değil</option>
          </Select>
        </Field>
        <SearchInput className="w-full sm:w-72" value={q} onSearch={(v) => { setQ(v); setPage(1); }} placeholder="Başlık veya işletmede ara" />
      </Toolbar>

      {isLoading ? (
        <Loading />
      ) : error ? (
        <ErrorState error={error} onRetry={() => refetch()} />
      ) : !data?.items.length ? (
        <Empty icon={Tag} title="Kampanya bulunamadı" subtitle="Filtreleri değiştirmeyi deneyin." />
      ) : (
        <div className="space-y-2.5">
          {data.items.map((c) => (
            <div key={c.id} className="flex flex-col gap-3 rounded-xl border border-gray-200 bg-white p-3 shadow-card sm:flex-row sm:items-center">
              <div className="flex min-w-0 flex-1 gap-3">
                <Thumb url={c.image?.url} className="h-16 w-16 shrink-0 rounded-lg" />
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="font-bold text-gray-900">{c.title}</span>
                    <Badge tone={campaignStatusTone[c.status]}>{campaignStatusLabel[c.status]}</Badge>
                    {c.featured && (
                      <Badge tone={c.featured.kind === 'sponsored' ? 'brand' : 'blue'} icon={Star}>
                        {c.featured.kind === 'sponsored' ? 'Sponsorlu' : 'Öne çıkan'}
                      </Badge>
                    )}
                  </div>
                  <div className="mt-0.5 flex flex-wrap items-center gap-1 text-[13px] text-gray-500">
                    <Link to={`/shops/${c.shop.id}`} className="font-semibold text-gray-700 hover:underline">
                      {c.shop.name}
                    </Link>
                    {c.shop.isVerified && <BadgeCheck size={14} className="text-blue-600" />}
                    <span>· {meta.districtLabel(c.shop.district)}</span>
                  </div>
                  <div className="mt-0.5 text-[12.5px] text-gray-500">
                    {formatShortDate(c.startsAt)} – {formatDate(c.endsAt)}
                    {c.newPrice != null && c.oldPrice != null && ` · ${formatPrice(c.newPrice)} (eski ${formatPrice(c.oldPrice)})`}
                    {` · ${formatInt(c.viewCount)} görüntülenme · ${formatInt(c.callCount + c.whatsappCount)} iletişim`}
                  </div>
                  {c.moderationStatus === 'rejected' && c.moderationNote && <div className="mt-1 text-[12.5px] font-medium text-red-600">Red sebebi: {c.moderationNote}</div>}
                </div>
              </div>
              <div className="flex shrink-0 items-center gap-1 self-end sm:self-center">
                {c.moderationStatus === 'pending' && (
                  <IconButton icon={CheckCircle2} title="Onayla" tone="success" onClick={() => act(() => repo.moderateCampaign(c.id, true), 'Kampanya onaylandı')} />
                )}
                <IconButton
                  icon={c.isHiddenByAdmin ? Eye : EyeOff}
                  title={c.isHiddenByAdmin ? 'Görünür yap' : 'Gizle'}
                  onClick={() => act(() => repo.hideCampaign(c.id, !c.isHiddenByAdmin), c.isHiddenByAdmin ? 'Kampanya tekrar görünür' : 'Kampanya gizlendi')}
                />
                {canDo('super') && <IconButton icon={Star} title={c.featured ? 'Vitrin ayarları' : 'Vitrine al'} onClick={() => setFeatureFor(c)} />}
                <IconButton icon={Store} title="İşletmeye git" onClick={() => navigate(`/shops/${c.shop.id}`)} />
                <IconButton icon={Trash2} title="Sil" tone="danger" onClick={() => remove(c)} />
              </div>
            </div>
          ))}
          <Pagination page={data.page} total={data.total} hasMore={data.hasMore} onPage={setPage} />
        </div>
      )}

      {featureFor && (
        <FeatureModal
          key={featureFor.id}
          campaign={featureFor}
          onClose={() => setFeatureFor(null)}
          onSave={async (r) => {
            const ok = await runAction(() => repo.featureCampaign(featureFor.id, r.kind, r.until, r.rank), r.kind ? 'Kampanya vitrine alındı' : 'Vitrinden kaldırıldı');
            if (ok) {
              after();
              setFeatureFor(null);
            }
          }}
        />
      )}
    </Page>
  );
}
