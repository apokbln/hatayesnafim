import { useQuery } from '@tanstack/react-query';
import { ArrowDown, ArrowUp, ImagePlus, Megaphone, Pencil, Plus, Search, Star, Trash2, LayoutTemplate, AlertTriangle, Trash } from 'lucide-react';
import { useState } from 'react';
import { Page } from '../components/Layout';
import { FeatureModal } from '../components/modals';
import {
  Avatar,
  Badge,
  Button,
  Card,
  DateTimeInput,
  Empty,
  ErrorState,
  Field,
  IconButton,
  Input,
  Loading,
  Modal,
  SearchInput,
  Segmented,
  Select,
  Switch,
  Tabs,
  Textarea,
  Thumb,
  cn,
  runAction,
  useDialogs,
} from '../components/ui';
import { formatDate, formatDateTime, formatPrice } from '../lib/format';
import { useInvalidate, useMeta, useTabParam } from '../lib/hooks';
import { APP_ROUTES, audienceLabel, routeLabel, type Tone } from '../lib/labels';
import { IMAGE_ACCEPT } from '../lib/images';
import { repo } from '../lib/repo';
import { imageUrl } from '../lib/supabase';
import type { Announcement, Audience, Banner, Campaign, ImageRef, LinkType } from '../lib/types';

const TABS = ['banners', 'featured', 'announcements'] as const;
type TabKey = (typeof TABS)[number];

const PALETTE = ['#C9481C', '#E0602C', '#111827', '#2563EB', '#059669', '#7C3AED', '#0D9488', '#DB2777'];

export default function ShowcasePage() {
  const [tab, setTab] = useTabParam<TabKey>('banners', TABS);
  return (
    <Page title="Vitrin" subtitle="Ana sayfa bannerları, öne çıkan / sponsorlu kampanyalar ve uygulama içi duyurular">
      <div className="mb-5">
        <Tabs
          value={tab}
          onChange={setTab}
          tabs={[
            { key: 'banners', label: 'Bannerlar', icon: LayoutTemplate },
            { key: 'featured', label: 'Öne çıkanlar', icon: Star },
            { key: 'announcements', label: 'Duyurular', icon: Megaphone },
          ]}
        />
      </div>
      {tab === 'banners' && <BannersTab />}
      {tab === 'featured' && <FeaturedTab />}
      {tab === 'announcements' && <AnnouncementsTab />}
    </Page>
  );
}

// ---------------------------------------------------------------------------
// Ortak: durum, bağlantı düzenleyici, seçiciler
// ---------------------------------------------------------------------------

function liveStatus(x: { isActive: boolean; isLive: boolean; startsAt: string | null }): { label: string; tone: Tone } {
  if (x.isLive) return { label: 'Yayında', tone: 'green' };
  if (x.isActive && x.startsAt && new Date(x.startsAt) > new Date()) return { label: 'Planlı', tone: 'blue' };
  if (x.isActive) return { label: 'Süresi doldu', tone: 'gray' };
  return { label: 'Pasif', tone: 'gray' };
}

function windowText(s: string | null, e: string | null) {
  if (!s && !e) return 'Süresiz';
  return `${s ? formatDateTime(s) : 'Hemen'} → ${e ? formatDateTime(e) : 'Süresiz'}`;
}

const LINK_TYPES: { value: LinkType; label: string }[] = [
  { value: 'none', label: 'Bağlantı yok' },
  { value: 'route', label: 'Uygulama sayfası' },
  { value: 'campaign', label: 'Kampanya' },
  { value: 'shop', label: 'İşletme' },
  { value: 'url', label: 'Web adresi' },
];

function linkText(t: LinkType, v: string | null) {
  if (t === 'none' || !v) return 'Bağlantı yok';
  if (t === 'route') return `Sayfa: ${routeLabel(v)}`;
  if (t === 'campaign') return 'Kampanya';
  if (t === 'shop') return `İşletme: ${v}`;
  return v;
}

function LinkEditor({
  type,
  value,
  onChange,
  routeAudience = 'customers',
}: {
  type: LinkType;
  value: string | null;
  onChange: (t: LinkType, v: string | null) => void;
  routeAudience?: 'customers' | 'merchants' | 'all';
}) {
  const [picker, setPicker] = useState<'campaign' | 'shop' | null>(null);
  const [label, setLabel] = useState<string | null>(null);
  const routes = APP_ROUTES.filter((r) => routeAudience === 'all' || r.audience === routeAudience);
  return (
    <div className="space-y-3">
      <Field label="Dokununca açılacak">
        <Select
          value={type}
          onChange={(e) => {
            const t = e.target.value as LinkType;
            setLabel(null);
            onChange(t, t === 'route' ? routes[0]?.value ?? '/' : null);
          }}
        >
          {LINK_TYPES.map((l) => (
            <option key={l.value} value={l.value}>
              {l.label}
            </option>
          ))}
        </Select>
      </Field>
      {type === 'route' && (
        <Field label="Sayfa">
          <Select value={value ?? '/'} onChange={(e) => onChange('route', e.target.value)}>
            {routes.map((r) => (
              <option key={r.value} value={r.value}>
                {r.label}
              </option>
            ))}
          </Select>
        </Field>
      )}
      {type === 'url' && (
        <Field label="Web adresi" hint="https:// ile başlamalı; tarayıcıda açılır">
          <Input value={value ?? ''} placeholder="https://..." onChange={(e) => onChange('url', e.target.value)} />
        </Field>
      )}
      {(type === 'campaign' || type === 'shop') && (
        <div className="flex items-center gap-3 rounded-lg bg-gray-50 px-3 py-2.5 ring-1 ring-inset ring-gray-200">
          <span className="min-w-0 flex-1 truncate text-sm">
            {value ? label ?? (type === 'shop' ? `İşletme: ${value.length === 36 ? value.slice(0, 8) + '…' : value}` : `Kampanya: ${value.slice(0, 8)}…`) : <span className="text-gray-500">Seçilmedi</span>}
          </span>
          <Button size="sm" icon={Search} onClick={() => setPicker(type)}>
            {value ? 'Değiştir' : type === 'shop' ? 'İşletme seç' : 'Kampanya seç'}
          </Button>
        </div>
      )}
      <CampaignPicker
        open={picker === 'campaign'}
        onClose={() => setPicker(null)}
        onPick={(c) => {
          setLabel(`${c.title} · ${c.shop.name}`);
          onChange('campaign', c.id);
          setPicker(null);
        }}
      />
      <ShopPicker
        open={picker === 'shop'}
        onClose={() => setPicker(null)}
        onPick={(s) => {
          setLabel(s.name);
          // Slug işletme adı değişince yenilenir; kimlik (uuid) kalıcıdır, uygulama ikisini de açar
          onChange('shop', s.id);
          setPicker(null);
        }}
      />
    </div>
  );
}

function CampaignPicker({ open, onClose, onPick }: { open: boolean; onClose: () => void; onPick: (c: Campaign) => void }) {
  const [q, setQ] = useState('');
  const query = useQuery({
    queryKey: ['picker-campaigns', q],
    queryFn: () => repo.campaigns({ status: 'active', q, page: 1 }),
    enabled: open,
  });
  return (
    <Modal open={open} onClose={onClose} title="Kampanya seç" size="md">
      <SearchInput value={q} onSearch={setQ} placeholder="Kampanya veya işletme adı…" />
      <div className="mt-3 divide-y divide-gray-100">
        {query.isLoading && <Loading className="py-10" />}
        {query.error && <ErrorState error={query.error} onRetry={() => query.refetch()} />}
        {query.data?.items.length === 0 && <Empty title="Devam eden kampanya bulunamadı" />}
        {query.data?.items.map((c) => (
          <button key={c.id} type="button" onClick={() => onPick(c)} className="flex w-full items-center gap-3 rounded-lg px-2 py-2.5 text-left hover:bg-gray-50">
            <Thumb url={c.image?.url} className="h-12 w-12 shrink-0 rounded-lg" />
            <span className="min-w-0 flex-1">
              <span className="block truncate text-sm font-semibold">{c.title}</span>
              <span className="block truncate text-xs text-gray-500">
                {c.shop.name} · {formatDate(c.endsAt)} bitiş{c.newPrice != null ? ` · ${formatPrice(c.newPrice)}` : ''}
              </span>
            </span>
            {c.featured && <Badge tone={c.featured.kind === 'sponsored' ? 'brand' : 'blue'}>{c.featured.kind === 'sponsored' ? 'Sponsorlu' : 'Öne çıkan'}</Badge>}
          </button>
        ))}
      </div>
    </Modal>
  );
}

function ShopPicker({ open, onClose, onPick }: { open: boolean; onClose: () => void; onPick: (s: { id: string; name: string; slug: string }) => void }) {
  const [q, setQ] = useState('');
  const { districtLabel } = useMeta();
  const query = useQuery({ queryKey: ['picker-shops', q], queryFn: () => repo.shops({ status: 'approved', q, page: 1 }), enabled: open });
  return (
    <Modal open={open} onClose={onClose} title="İşletme seç" size="md">
      <SearchInput value={q} onSearch={setQ} placeholder="İşletme adı…" />
      <div className="mt-3 divide-y divide-gray-100">
        {query.isLoading && <Loading className="py-10" />}
        {query.error && <ErrorState error={query.error} onRetry={() => query.refetch()} />}
        {query.data?.items.length === 0 && <Empty title="Onaylı işletme bulunamadı" />}
        {query.data?.items.map((s) => (
          <button key={s.id} type="button" onClick={() => onPick(s)} className="flex w-full items-center gap-3 rounded-lg px-2 py-2.5 text-left hover:bg-gray-50">
            <Avatar url={s.logoUrl} name={s.name} />
            <span className="min-w-0 flex-1">
              <span className="block truncate text-sm font-semibold">{s.name}</span>
              <span className="block truncate text-xs text-gray-500">{districtLabel(s.district)}</span>
            </span>
          </button>
        ))}
      </div>
    </Modal>
  );
}

function DistrictSelect({ value, onChange }: { value: string | null; onChange: (v: string | null) => void }) {
  const { activeDistricts } = useMeta();
  return (
    <Select value={value ?? ''} onChange={(e) => onChange(e.target.value || null)}>
      <option value="">Tüm ilçeler</option>
      {activeDistricts.map((d) => (
        <option key={d.key} value={d.key}>
          {d.label}
        </option>
      ))}
    </Select>
  );
}

/** Sıralama: id listesinde bir öğeyi yukarı/aşağı taşır */
function moved(ids: string[], index: number, dir: -1 | 1): string[] {
  const next = [...ids];
  const j = index + dir;
  if (j < 0 || j >= next.length) return next;
  [next[index], next[j]] = [next[j], next[index]];
  return next;
}

// ---------------------------------------------------------------------------
// Bannerlar
// ---------------------------------------------------------------------------

function BannerPreview({ title, subtitle, image, bgColor, className }: { title: string; subtitle?: string | null; image?: ImageRef | null; bgColor?: string | null; className?: string }) {
  const src = imageUrl(image?.url);
  const color = bgColor || '#C9481C';
  return (
    <div
      className={cn('relative aspect-[16/7] w-full overflow-hidden rounded-xl', className)}
      style={src ? undefined : { background: `linear-gradient(135deg, ${color}, ${color}cc 60%, ${color}99)` }}
    >
      {src && <img src={src} alt="" className="absolute inset-0 h-full w-full object-cover" />}
      <div className={cn('absolute inset-0 flex flex-col justify-end p-4', src && 'bg-gradient-to-t from-black/60 via-black/10 to-transparent')}>
        <div className="line-clamp-2 text-lg font-extrabold leading-tight text-white drop-shadow">{title || 'Banner başlığı'}</div>
        {subtitle && <div className="mt-0.5 line-clamp-2 text-[13px] text-white/90">{subtitle}</div>}
      </div>
    </div>
  );
}

function BannersTab() {
  const q = useQuery({ queryKey: ['banners'], queryFn: repo.banners });
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const { districtLabel } = useMeta();
  const [editing, setEditing] = useState<Banner | 'new' | null>(null);

  if (q.isLoading) return <Loading />;
  if (q.error) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;
  const list = q.data ?? [];

  const reorder = (i: number, dir: -1 | 1) =>
    runAction(() => repo.reorder('banners', moved(list.map((b) => b.id), i, dir))).then((ok) => ok && invalidate('banners'));

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <p className="flex-1 text-sm text-gray-500">Müşteri ana sayfasının üstünde kayan bannerlar. Sıra, uygulamadaki gösterim sırasıdır.</p>
        <Button variant="primary" icon={Plus} onClick={() => setEditing('new')}>
          Banner ekle
        </Button>
      </div>
      {list.length === 0 ? (
        <Card>
          <Empty icon={ImagePlus} title="Henüz banner yok" subtitle="Kampanya dönemleri, duyurular veya yeni esnaflar için ana sayfaya banner ekleyin." />
        </Card>
      ) : (
        <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
          {list.map((b, i) => {
            const st = liveStatus(b);
            return (
              <div key={b.id} className="overflow-hidden rounded-xl border border-gray-200 bg-white shadow-card">
                <div className="p-3 pb-0">
                  <BannerPreview title={b.title} subtitle={b.subtitle} image={b.image} bgColor={b.bgColor} />
                </div>
                <div className="space-y-2 p-4">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <Badge tone={st.tone}>{st.label}</Badge>
                    <Badge>{b.district ? districtLabel(b.district) : 'Tüm ilçeler'}</Badge>
                    <span className="ml-auto text-xs font-semibold text-gray-400">#{i + 1}</span>
                  </div>
                  <div className="text-xs text-gray-500">{windowText(b.startsAt, b.endsAt)}</div>
                  <div className="truncate text-xs text-gray-500">{linkText(b.linkType, b.linkValue)}</div>
                  <div className="flex items-center gap-1 border-t border-gray-100 pt-2">
                    <IconButton icon={ArrowUp} title="Yukarı taşı" disabled={i === 0} onClick={() => reorder(i, -1)} />
                    <IconButton icon={ArrowDown} title="Aşağı taşı" disabled={i === list.length - 1} onClick={() => reorder(i, 1)} />
                    <div className="ml-auto flex gap-1">
                      <IconButton icon={Pencil} title="Düzenle" onClick={() => setEditing(b)} />
                      <IconButton
                        icon={Trash2}
                        tone="danger"
                        title="Sil"
                        onClick={async () => {
                          if (await confirm({ title: 'Banner silinsin mi?', message: `"${b.title}" kalıcı olarak silinecek.`, confirmLabel: 'Sil', danger: true })) {
                            if (await runAction(() => repo.deleteBanner(b.id), 'Banner silindi')) invalidate('banners');
                          }
                        }}
                      />
                    </div>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}
      {editing && (
        <BannerModal
          banner={editing === 'new' ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            invalidate('banners');
          }}
        />
      )}
    </>
  );
}

function BannerModal({ banner, onClose, onSaved }: { banner: Banner | null; onClose: () => void; onSaved: () => void }) {
  const [title, setTitle] = useState(banner?.title ?? '');
  const [subtitle, setSubtitle] = useState(banner?.subtitle ?? '');
  const [image, setImage] = useState<ImageRef | null>(banner?.image ?? null);
  const [bgColor, setBgColor] = useState<string>(banner?.bgColor ?? '#C9481C');
  const [linkType, setLinkType] = useState<LinkType>(banner?.linkType ?? 'none');
  const [linkValue, setLinkValue] = useState<string | null>(banner?.linkValue ?? null);
  const [district, setDistrict] = useState<string | null>(banner?.district ?? null);
  const [startsAt, setStartsAt] = useState<string | null>(banner?.startsAt ?? null);
  const [endsAt, setEndsAt] = useState<string | null>(banner?.endsAt ?? null);
  const [isActive, setIsActive] = useState(banner?.isActive ?? true);
  const [uploading, setUploading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const upload = async (file: File | undefined) => {
    if (!file) return;
    setUploading(true);
    await runAction(async () => setImage(await repo.uploadImage(file, 'banner')), 'Görsel yüklendi');
    setUploading(false);
  };

  const save = async () => {
    if (title.trim().length < 2) {
      setErrors({ title: 'Başlık en az 2 karakter olmalı' });
      return;
    }
    setBusy(true);
    setErrors({});
    try {
      await repo.saveBanner(banner?.id ?? null, {
        title: title.trim(),
        subtitle: subtitle.trim() || null,
        image: image ? { url: image.url, publicId: image.publicId ?? null } : null,
        bgColor,
        linkType,
        linkValue: linkType === 'none' ? null : linkValue,
        district,
        startsAt,
        endsAt,
        isActive,
      });
      onSaved();
    } catch (e) {
      const err = e as { fields?: Record<string, string> };
      setErrors(err.fields ?? {});
      await runAction(() => Promise.reject(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open
      onClose={onClose}
      title={banner ? 'Banner düzenle' : 'Yeni banner'}
      size="lg"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" loading={busy} disabled={uploading} onClick={save}>
            Kaydet
          </Button>
        </>
      }
    >
      <div className="grid gap-6 md:grid-cols-[1fr_320px]">
        <div className="space-y-4">
          <Field label="Başlık" error={errors.title}>
            <Input value={title} maxLength={80} onChange={(e) => setTitle(e.target.value)} placeholder="ör. Kış indirimleri başladı" />
          </Field>
          <Field label="Alt başlık (isteğe bağlı)" error={errors.subtitle}>
            <Input value={subtitle} maxLength={160} onChange={(e) => setSubtitle(e.target.value)} />
          </Field>
          <Field label="Görsel" hint="JPG, PNG, WEBP veya HEIC. Otomatik olarak 1280 × 720 sınırına küçültülüp WebP'ye çevrilir. Görsel yoksa renk kullanılır." error={errors.image}>
            <div className="flex flex-wrap items-center gap-2">
              <label className={cn('inline-flex h-10 cursor-pointer items-center gap-2 rounded-lg bg-white px-4 text-sm font-semibold text-gray-800 shadow-sm ring-1 ring-inset ring-gray-200 hover:bg-gray-50', uploading && 'opacity-50')}>
                <ImagePlus size={16} />
                {uploading ? 'Yükleniyor…' : image ? 'Görseli değiştir' : 'Görsel yükle'}
                <input type="file" accept={IMAGE_ACCEPT} className="hidden" disabled={uploading} onChange={(e) => { void upload(e.target.files?.[0]); e.target.value = ''; }} />
              </label>
              {image && (
                <Button variant="ghost" icon={Trash} onClick={() => setImage(null)}>
                  Görseli kaldır
                </Button>
              )}
            </div>
          </Field>
          {!image && (
            <Field label="Arka plan rengi" error={errors.bgColor}>
              <div className="flex flex-wrap gap-2">
                {PALETTE.map((c) => (
                  <button
                    key={c}
                    type="button"
                    title={c}
                    onClick={() => setBgColor(c)}
                    className={cn('h-9 w-9 rounded-full ring-offset-2 transition', bgColor.toUpperCase() === c ? 'ring-2 ring-gray-900' : 'hover:scale-105')}
                    style={{ background: c }}
                  />
                ))}
              </div>
            </Field>
          )}
          <LinkEditor
            type={linkType}
            value={linkValue}
            onChange={(t, v) => {
              setLinkType(t);
              setLinkValue(v);
            }}
          />
          {errors.linkValue && <p className="text-xs font-medium text-red-600">{errors.linkValue}</p>}
          <Field label="İlçe" hint="Seçilirse yalnızca o ilçeyi seçen kullanıcılara gösterilir" error={errors.district}>
            <DistrictSelect value={district} onChange={setDistrict} />
          </Field>
          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="Başlangıç" hint="Boş: hemen" error={errors.startsAt}>
              <DateTimeInput value={startsAt} onChange={setStartsAt} />
            </Field>
            <Field label="Bitiş" hint="Boş: süresiz" error={errors.endsAt}>
              <DateTimeInput value={endsAt} onChange={setEndsAt} />
            </Field>
          </div>
          <Switch checked={isActive} onChange={setIsActive} label="Aktif" description="Pasif bannerlar tarih aralığında olsa da gösterilmez" />
        </div>
        <div>
          <div className="mb-2 text-[13px] font-semibold text-gray-700">Önizleme</div>
          <div className="rounded-2xl bg-gray-100 p-3">
            <BannerPreview title={title} subtitle={subtitle} image={image} bgColor={bgColor} />
          </div>
          <p className="mt-2 text-xs text-gray-500">Mobil uygulamanın ana sayfasında bu şekilde görünür.</p>
        </div>
      </div>
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// Öne çıkanlar
// ---------------------------------------------------------------------------

function FeaturedTab() {
  const q = useQuery({ queryKey: ['featured'], queryFn: repo.featured });
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const [editing, setEditing] = useState<Campaign | null>(null);
  const [picking, setPicking] = useState(false);

  if (q.isLoading) return <Loading />;
  if (q.error) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;
  const list = q.data ?? [];
  const refresh = () => invalidate('featured', 'campaigns', 'dashboard');

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <p className="flex-1 text-sm text-gray-500">"Öne çıkanlar" şeridinde gösterilen kampanyalar. Sponsorlu kampanyalar önce gelir ve her müşteri oturumunda kendi aralarında adil şekilde döner (sabit 1. sıra yok). Kapasite Ayarlar → Keşif ve bildirim bölümünden belirlenir.</p>
        <Button variant="primary" icon={Plus} onClick={() => setPicking(true)}>
          Kampanya ekle
        </Button>
      </div>
      {list.length === 0 ? (
        <Card>
          <Empty icon={Star} title="Vitrinde kampanya yok" subtitle="Bir kampanyayı öne çıkarın veya sponsorlu yapın." />
        </Card>
      ) : (
        <Card padded={false}>
          <div className="divide-y divide-gray-100">
            {list.map((c) => {
              const expired = c.featured?.until ? new Date(c.featured.until) <= new Date() : false;
              return (
                <div key={c.id} className="flex flex-wrap items-center gap-4 px-5 py-3.5">
                  <Thumb url={c.image?.url} className="h-14 w-14 shrink-0 rounded-lg" />
                  <div className="min-w-0 flex-1">
                    <div className="truncate font-semibold text-gray-900">{c.title}</div>
                    <div className="truncate text-[13px] text-gray-500">
                      {c.shop.name} · Kampanya bitişi {formatDate(c.endsAt)}
                    </div>
                    {c.isPublic === false && (
                      <div className="mt-1 flex items-center gap-1 text-xs font-semibold text-amber-700">
                        <AlertTriangle size={13} /> Kampanya şu an yayında değil; vitrinde görünmez
                      </div>
                    )}
                  </div>
                  <div className="flex flex-wrap items-center gap-1.5">
                    {c.featured && (
                      <Badge tone={c.featured.kind === 'sponsored' ? 'brand' : 'blue'} icon={Star}>
                        {c.featured.kind === 'sponsored' ? 'Sponsorlu' : 'Öne çıkan'}
                      </Badge>
                    )}
                    <Badge tone={expired ? 'red' : 'gray'}>{c.featured?.until ? `${expired ? 'Bitti' : 'Bitiş'}: ${formatDate(c.featured.until)}` : 'Kampanya bitene kadar'}</Badge>
                    <Badge>Sıra {c.featured?.rank ?? 0}</Badge>
                  </div>
                  <div className="flex gap-1">
                    <IconButton icon={Pencil} title="Vitrin ayarları" onClick={() => setEditing(c)} />
                    <IconButton
                      icon={Trash2}
                      tone="danger"
                      title="Vitrinden kaldır"
                      onClick={async () => {
                        if (await confirm({ title: 'Vitrinden kaldırılsın mı?', message: `"${c.title}" öne çıkanlar şeridinden kaldırılacak.`, confirmLabel: 'Kaldır', danger: true })) {
                          if (await runAction(() => repo.featureCampaign(c.id, null), 'Vitrinden kaldırıldı')) refresh();
                        }
                      }}
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </Card>
      )}
      <CampaignPicker
        open={picking}
        onClose={() => setPicking(false)}
        onPick={(c) => {
          setPicking(false);
          setEditing(c);
        }}
      />
      {editing && (
        <FeatureModal
          key={editing.id}
          campaign={editing}
          onClose={() => setEditing(null)}
          onSave={async (r) => {
            const ok = await runAction(() => repo.featureCampaign(editing.id, r.kind, r.until, r.rank), r.kind ? 'Vitrin güncellendi' : 'Vitrinden kaldırıldı');
            if (ok) {
              setEditing(null);
              refresh();
            }
          }}
        />
      )}
    </>
  );
}

// ---------------------------------------------------------------------------
// Duyurular
// ---------------------------------------------------------------------------

const KINDS: { value: Announcement['kind']; label: string; tone: Tone; box: string }[] = [
  { value: 'info', label: 'Bilgi', tone: 'blue', box: 'bg-blue-50 ring-blue-200 text-blue-900' },
  { value: 'success', label: 'Müjde', tone: 'green', box: 'bg-emerald-50 ring-emerald-200 text-emerald-900' },
  { value: 'warning', label: 'Uyarı', tone: 'amber', box: 'bg-amber-50 ring-amber-200 text-amber-900' },
  { value: 'promo', label: 'Kampanya', tone: 'brand', box: 'bg-brand-50 ring-brand-200 text-brand-800' },
];
const kindOf = (k: string) => KINDS.find((x) => x.value === k) ?? KINDS[0];

function AnnouncementPreview({ title, body, kind }: { title: string; body: string; kind: Announcement['kind'] }) {
  const k = kindOf(kind);
  return (
    <div className={cn('rounded-xl px-4 py-3 ring-1 ring-inset', k.box)}>
      <div className="font-bold">{title || 'Duyuru başlığı'}</div>
      <div className="mt-0.5 whitespace-pre-line text-[13px] opacity-90">{body || 'Duyuru metni burada görünecek.'}</div>
    </div>
  );
}

function AnnouncementsTab() {
  const q = useQuery({ queryKey: ['announcements'], queryFn: repo.announcements });
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const { districtLabel } = useMeta();
  const [editing, setEditing] = useState<Announcement | 'new' | null>(null);

  if (q.isLoading) return <Loading />;
  if (q.error) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;
  const list = q.data ?? [];
  const reorder = (i: number, dir: -1 | 1) =>
    runAction(() => repo.reorder('announcements', moved(list.map((a) => a.id), i, dir))).then((ok) => ok && invalidate('announcements'));

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <p className="flex-1 text-sm text-gray-500">Müşteri ana sayfasında ve esnaf panelinde gösterilen duyuru kartları.</p>
        <Button variant="primary" icon={Plus} onClick={() => setEditing('new')}>
          Duyuru ekle
        </Button>
      </div>
      {list.length === 0 ? (
        <Card>
          <Empty icon={Megaphone} title="Henüz duyuru yok" subtitle="Yenilikleri, bakım çalışmalarını veya kampanyaları kullanıcılara duyurun." />
        </Card>
      ) : (
        <div className="grid gap-4 lg:grid-cols-2">
          {list.map((a, i) => {
            const st = liveStatus(a);
            return (
              <div key={a.id} className="rounded-xl border border-gray-200 bg-white p-4 shadow-card">
                <AnnouncementPreview title={a.title} body={a.body} kind={a.kind} />
                <div className="mt-3 flex flex-wrap items-center gap-1.5">
                  <Badge tone={st.tone}>{st.label}</Badge>
                  <Badge tone={kindOf(a.kind).tone}>{kindOf(a.kind).label}</Badge>
                  <Badge>{audienceLabel(a.audience)}</Badge>
                  <Badge>{a.district ? districtLabel(a.district) : 'Tüm ilçeler'}</Badge>
                  {a.dismissible && <Badge>Kapatılabilir</Badge>}
                </div>
                <div className="mt-2 text-xs text-gray-500">
                  {windowText(a.startsAt, a.endsAt)} · {linkText(a.linkType, a.linkValue)}
                </div>
                <div className="mt-2 flex items-center gap-1 border-t border-gray-100 pt-2">
                  <IconButton icon={ArrowUp} title="Yukarı taşı" disabled={i === 0} onClick={() => reorder(i, -1)} />
                  <IconButton icon={ArrowDown} title="Aşağı taşı" disabled={i === list.length - 1} onClick={() => reorder(i, 1)} />
                  <div className="ml-auto flex gap-1">
                    <IconButton icon={Pencil} title="Düzenle" onClick={() => setEditing(a)} />
                    <IconButton
                      icon={Trash2}
                      tone="danger"
                      title="Sil"
                      onClick={async () => {
                        if (await confirm({ title: 'Duyuru silinsin mi?', message: `"${a.title}" kalıcı olarak silinecek.`, confirmLabel: 'Sil', danger: true })) {
                          if (await runAction(() => repo.deleteAnnouncement(a.id), 'Duyuru silindi')) invalidate('announcements');
                        }
                      }}
                    />
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}
      {editing && (
        <AnnouncementModal
          item={editing === 'new' ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            invalidate('announcements');
          }}
        />
      )}
    </>
  );
}

function AnnouncementModal({ item, onClose, onSaved }: { item: Announcement | null; onClose: () => void; onSaved: () => void }) {
  const [title, setTitle] = useState(item?.title ?? '');
  const [body, setBody] = useState(item?.body ?? '');
  const [kind, setKind] = useState<Announcement['kind']>(item?.kind ?? 'info');
  const [audience, setAudience] = useState<Audience>(item?.audience ?? 'all');
  const [district, setDistrict] = useState<string | null>(item?.district ?? null);
  const [linkType, setLinkType] = useState<LinkType>(item?.linkType ?? 'none');
  const [linkValue, setLinkValue] = useState<string | null>(item?.linkValue ?? null);
  const [startsAt, setStartsAt] = useState<string | null>(item?.startsAt ?? null);
  const [endsAt, setEndsAt] = useState<string | null>(item?.endsAt ?? null);
  const [isActive, setIsActive] = useState(item?.isActive ?? true);
  const [dismissible, setDismissible] = useState(item?.dismissible ?? true);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const save = async () => {
    const e: Record<string, string> = {};
    if (title.trim().length < 2) e.title = 'Başlık en az 2 karakter olmalı';
    if (body.trim().length < 2) e.body = 'Metin girin';
    if (Object.keys(e).length) return setErrors(e);
    setBusy(true);
    setErrors({});
    try {
      await repo.saveAnnouncement(item?.id ?? null, {
        title: title.trim(),
        body: body.trim(),
        kind,
        audience,
        district,
        linkType,
        linkValue: linkType === 'none' ? null : linkValue,
        startsAt,
        endsAt,
        isActive,
        dismissible,
      });
      onSaved();
    } catch (err) {
      setErrors((err as { fields?: Record<string, string> }).fields ?? {});
      await runAction(() => Promise.reject(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open
      onClose={onClose}
      title={item ? 'Duyuru düzenle' : 'Yeni duyuru'}
      size="lg"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" loading={busy} onClick={save}>
            Kaydet
          </Button>
        </>
      }
    >
      <div className="grid gap-6 md:grid-cols-[1fr_300px]">
        <div className="space-y-4">
          <Field label="Başlık" error={errors.title}>
            <Input value={title} maxLength={80} onChange={(e) => setTitle(e.target.value)} />
          </Field>
          <Field label={`Metin (${body.length}/600)`} error={errors.body}>
            <Textarea value={body} maxLength={600} rows={4} onChange={(e) => setBody(e.target.value)} />
          </Field>
          <Field label="Tür">
            <Segmented value={kind} onChange={setKind} options={KINDS.map((k) => ({ value: k.value, label: k.label }))} />
          </Field>
          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="Kime gösterilsin?" error={errors.audience}>
              <Select value={audience} onChange={(e) => setAudience(e.target.value as Audience)}>
                <option value="all">Herkes (müşteri + esnaf)</option>
                <option value="customers">Müşteriler (ana sayfa)</option>
                <option value="merchants">Esnaflar (esnaf paneli)</option>
              </Select>
            </Field>
            <Field label="İlçe" error={errors.district}>
              <DistrictSelect value={district} onChange={setDistrict} />
            </Field>
          </div>
          <LinkEditor
            type={linkType}
            value={linkValue}
            routeAudience={audience}
            onChange={(t, v) => {
              setLinkType(t);
              setLinkValue(v);
            }}
          />
          {errors.linkValue && <p className="text-xs font-medium text-red-600">{errors.linkValue}</p>}
          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="Başlangıç" hint="Boş: hemen" error={errors.startsAt}>
              <DateTimeInput value={startsAt} onChange={setStartsAt} />
            </Field>
            <Field label="Bitiş" hint="Boş: süresiz" error={errors.endsAt}>
              <DateTimeInput value={endsAt} onChange={setEndsAt} />
            </Field>
          </div>
          <Switch checked={isActive} onChange={setIsActive} label="Aktif" />
          <Switch checked={dismissible} onChange={setDismissible} label="Kullanıcı kapatabilir" description="Kapatılan duyuru, içeriği değişene kadar o cihazda tekrar gösterilmez" />
        </div>
        <div>
          <div className="mb-2 text-[13px] font-semibold text-gray-700">Önizleme</div>
          <div className="rounded-2xl bg-gray-100 p-3">
            <AnnouncementPreview title={title} body={body} kind={kind} />
          </div>
        </div>
      </div>
    </Modal>
  );
}

