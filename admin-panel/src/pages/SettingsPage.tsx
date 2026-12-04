import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  ArrowDown,
  ArrowUp,
  Armchair,
  Baby,
  Bed,
  BookOpen,
  Cake,
  Car,
  CarFront,
  ClipboardCheck,
  Database,
  Coffee,
  Construction,
  Croissant,
  Dumbbell,
  Egg,
  Fish,
  Flower2,
  Fuel,
  Gem,
  GraduationCap,
  Hammer,
  Hotel,
  IceCreamCone,
  Laptop,
  List,
  MonitorSmartphone,
  PartyPopper,
  PawPrint,
  Pencil,
  Pill,
  Pizza,
  Plus,
  Refrigerator,
  Sandwich,
  Save,
  Scissors,
  Settings,
  Shirt,
  ShoppingBasket,
  ShoppingCart,
  Smartphone,
  Sparkles,
  Stethoscope,
  Store,
  ToggleLeft,
  ToyBrick,
  Trash2,
  TriangleAlert,
  UtensilsCrossed,
  Volleyball,
  WashingMachine,
  Wrench,
  X,
  type LucideIcon,
} from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { Page } from '../components/Layout';
import {
  Badge,
  Button,
  Card,
  Empty,
  ErrorState,
  Field,
  IconButton,
  Input,
  Loading,
  Modal,
  Segmented,
  Select,
  Switch,
  Tabs,
  Textarea,
  cn,
  runAction,
  useDialogs,
} from '../components/ui';
import { ApiError, errorMessage } from '../lib/api';
import { formatDateTime } from '../lib/format';
import { useInvalidate, useTabParam } from '../lib/hooks';
import { audienceLabel } from '../lib/labels';
import { repo } from '../lib/repo';
import type { AppConfig, Audience, DemoCounts, Flag, LookupItem, LookupKind } from '../lib/types';
import { toast } from 'sonner';

const TABS = ['general', 'moderation', 'maintenance', 'lists', 'flags', 'demo'] as const;
type Tab = (typeof TABS)[number];

/** Kategori simgeleri: veritabanında Material simge adı tutulur (mobil uygulama ile aynı liste) */
const CATEGORY_ICONS: { name: string; Icon: LucideIcon }[] = [
  { name: 'shopping_cart', Icon: ShoppingCart },
  { name: 'local_grocery_store', Icon: ShoppingBasket },
  { name: 'set_meal', Icon: Fish },
  { name: 'egg', Icon: Egg },
  { name: 'bakery_dining', Icon: Croissant },
  { name: 'cake', Icon: Cake },
  { name: 'icecream', Icon: IceCreamCone },
  { name: 'restaurant', Icon: UtensilsCrossed },
  { name: 'local_cafe', Icon: Coffee },
  { name: 'local_pizza', Icon: Pizza },
  { name: 'lunch_dining', Icon: Sandwich },
  { name: 'checkroom', Icon: Shirt },
  { name: 'diamond', Icon: Gem },
  { name: 'devices', Icon: MonitorSmartphone },
  { name: 'phone_iphone', Icon: Smartphone },
  { name: 'computer', Icon: Laptop },
  { name: 'spa', Icon: Sparkles },
  { name: 'content_cut', Icon: Scissors },
  { name: 'local_pharmacy', Icon: Pill },
  { name: 'chair', Icon: Armchair },
  { name: 'bed', Icon: Bed },
  { name: 'kitchen', Icon: Refrigerator },
  { name: 'handyman', Icon: Hammer },
  { name: 'build', Icon: Wrench },
  { name: 'car_repair', Icon: CarFront },
  { name: 'directions_car', Icon: Car },
  { name: 'local_gas_station', Icon: Fuel },
  { name: 'local_florist', Icon: Flower2 },
  { name: 'pets', Icon: PawPrint },
  { name: 'child_friendly', Icon: Baby },
  { name: 'toys', Icon: ToyBrick },
  { name: 'sports_soccer', Icon: Volleyball },
  { name: 'fitness_center', Icon: Dumbbell },
  { name: 'menu_book', Icon: BookOpen },
  { name: 'school', Icon: GraduationCap },
  { name: 'medical_services', Icon: Stethoscope },
  { name: 'hotel', Icon: Hotel },
  { name: 'celebration', Icon: PartyPopper },
  { name: 'local_laundry_service', Icon: WashingMachine },
  { name: 'storefront', Icon: Store },
];
const iconFor = (name?: string | null): LucideIcon => CATEGORY_ICONS.find((i) => i.name === name)?.Icon ?? Store;

export default function SettingsPage() {
  const [tab, setTab] = useTabParam<Tab>('general', TABS);
  const q = useQuery({ queryKey: ['config'], queryFn: repo.config });

  return (
    <Page title="Uygulama Ayarları" subtitle="Abonelik, kampanya kuralları, bakım modu, listeler ve özellik anahtarları">
      <div className="mb-5">
        <Tabs<Tab>
          value={tab}
          onChange={setTab}
          tabs={[
            { key: 'general', label: 'Genel', icon: Settings },
            { key: 'moderation', label: 'Moderasyon', icon: ClipboardCheck },
            { key: 'maintenance', label: 'Bakım modu', icon: Construction },
            { key: 'lists', label: 'Listeler', icon: List },
            { key: 'flags', label: 'Özellik anahtarları', icon: ToggleLeft },
            { key: 'demo', label: 'Demo verisi', icon: Database },
          ]}
        />
      </div>
      {tab === 'demo' ? (
        <DemoTab />
      ) : tab === 'lists' ? (
        <ListsTab />
      ) : tab === 'flags' ? (
        <FlagsTab />
      ) : q.isLoading ? (
        <Loading />
      ) : q.error || !q.data ? (
        <ErrorState error={q.error} onRetry={() => q.refetch()} />
      ) : tab === 'general' ? (
        <GeneralTab key={q.data.updatedAt} config={q.data} />
      ) : tab === 'moderation' ? (
        <ModerationTab key={q.data.updatedAt} config={q.data} />
      ) : (
        <MaintenanceTab key={q.data.updatedAt} config={q.data} />
      )}
    </Page>
  );
}

// ---------------------------------------------------------------------------
// Genel
// ---------------------------------------------------------------------------

type FieldDef = { key: keyof AppConfig; label: string; type: 'number' | 'text'; hint?: string; suffix?: string; placeholder?: string };

const GROUPS: { title: string; subtitle: string; fields: FieldDef[] }[] = [
  {
    title: 'Abonelik',
    subtitle: 'Esnaf aboneliği ücreti ve süreleri',
    fields: [
      { key: 'subscriptionPriceTry', label: 'Abonelik ücreti', type: 'number', suffix: '₺' },
      { key: 'subscriptionPeriodDays', label: 'Abonelik süresi', type: 'number', suffix: 'gün' },
      { key: 'trialDays', label: 'Ücretsiz deneme süresi', type: 'number', suffix: 'gün', hint: 'Yeni onaylanan esnafa verilir (0 = yok)' },
    ],
  },
  {
    title: 'Kampanya kuralları',
    subtitle: 'Esnafların kampanya ekleme sınırları',
    fields: [
      { key: 'maxCampaignDays', label: 'En uzun kampanya süresi', type: 'number', suffix: 'gün' },
      { key: 'maxActiveCampaigns', label: 'Aynı anda yayında kampanya sınırı', type: 'number', suffix: 'adet' },
      { key: 'flashMaxHours', label: 'Anlık fırsat en uzun süresi', type: 'number', suffix: 'saat', hint: 'Esnafın saatlik "anlık fırsat" kampanyası için üst sınır (1-24)' },
      { key: 'flashDailyLimit', label: 'Günlük anlık fırsat hakkı', type: 'number', suffix: 'adet', hint: 'Esnaf başına günde en fazla (0 = özellik kapalı)' },
    ],
  },
  {
    title: 'Keşif ve bildirim',
    subtitle: 'Fırsat alarmı bildirimleri ve vitrin kapasitesi (spam önleme)',
    fields: [
      { key: 'alertDailyCap', label: 'Cihaz başına günlük alarm bildirimi', type: 'number', suffix: 'adet', hint: 'Bir müşteri günde en fazla bu kadar kampanya bildirimi alır' },
      { key: 'shopAlertDailyCap', label: 'İşletme başına günlük bildirim', type: 'number', suffix: 'kampanya', hint: 'Bir işletmenin günde en fazla kaç kampanyası takipçilerine bildirilir' },
      { key: 'sponsoredSlots', label: 'Vitrin Paketi kapasitesi', type: 'number', suffix: 'kampanya', hint: 'Aynı anda en fazla kaç sponsorlu kampanya olabilir' },
    ],
  },
  {
    title: 'Destek',
    subtitle: 'Uygulamada "Bize ulaşın" bölümünde gösterilir',
    fields: [
      { key: 'supportPhone', label: 'Destek telefonu', type: 'text', placeholder: '0326 123 45 67' },
      { key: 'supportWhatsapp', label: 'WhatsApp numarası', type: 'text', placeholder: '0535 123 45 67' },
      { key: 'supportEmail', label: 'Destek e-postası', type: 'text', placeholder: 'destek@alanadiniz.com' },
    ],
  },
  {
    title: 'Uygulama',
    subtitle: 'Sürüm zorunluluğu ve mağaza bağlantıları',
    fields: [
      { key: 'minAppVersion', label: 'En düşük uygulama sürümü', type: 'text', placeholder: '1.0.0', hint: 'Bu sürümün altındaki uygulamalar güncellemeye zorlanır' },
      { key: 'storeUrlAndroid', label: 'Google Play adresi', type: 'text', placeholder: 'https://play.google.com/store/apps/details?id=...' },
      { key: 'storeUrlIos', label: 'App Store adresi', type: 'text', placeholder: 'https://apps.apple.com/...' },
      { key: 'legalBaseUrl', label: 'Yasal metinler web adresi', type: 'text', placeholder: 'https://alanadiniz.com', hint: 'Uygulama içi metni olmayan yasal sayfalar bu adresten açılır' },
    ],
  },
];

const ALL_FIELDS = GROUPS.flatMap((g) => g.fields);

function GeneralTab({ config }: { config: AppConfig }) {
  const invalidate = useInvalidate();
  const initial = useMemo(() => Object.fromEntries(ALL_FIELDS.map((f) => [f.key, config[f.key] == null ? '' : String(config[f.key])])), [config]);
  const [values, setValues] = useState<Record<string, string>>(initial);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);

  const changed = ALL_FIELDS.filter((f) => values[f.key] !== initial[f.key]);

  const save = async () => {
    const body: Record<string, unknown> = {};
    const errs: Record<string, string> = {};
    for (const f of changed) {
      const raw = values[f.key].trim();
      if (f.type === 'number') {
        const n = Number(raw.replace(',', '.'));
        if (raw === '' || !Number.isFinite(n)) errs[f.key] = 'Geçerli bir sayı girin';
        else body[f.key] = n;
      } else {
        body[f.key] = raw === '' ? null : raw;
      }
    }
    setErrors(errs);
    if (Object.keys(errs).length) return;
    setBusy(true);
    try {
      await repo.updateConfig(body as Partial<AppConfig>);
      toast.success('Ayarlar kaydedildi');
      invalidate('config', 'meta', 'dashboard');
    } catch (e) {
      if (e instanceof ApiError && Object.keys(e.fields).length) setErrors(e.fields);
      toast.error(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-5">
      <div className="grid gap-5 xl:grid-cols-2">
        {GROUPS.map((g) => (
          <Card key={g.title} title={g.title} subtitle={g.subtitle}>
            <div className="grid gap-4 sm:grid-cols-2">
              {g.fields.map((f) => (
                <Field key={f.key} label={f.label} hint={f.hint} error={errors[f.key]} className={f.type === 'text' && f.key !== 'supportPhone' && f.key !== 'supportWhatsapp' ? 'sm:col-span-2' : ''}>
                  <div className="relative">
                    <Input
                      type={f.type === 'number' ? 'number' : 'text'}
                      inputMode={f.type === 'number' ? 'decimal' : undefined}
                      value={values[f.key]}
                      placeholder={f.placeholder}
                      invalid={!!errors[f.key]}
                      onChange={(e) => setValues((v) => ({ ...v, [f.key]: e.target.value }))}
                      className={f.suffix ? 'pr-12' : ''}
                    />
                    {f.suffix && <span className="pointer-events-none absolute right-3 top-1/2 -translate-y-1/2 text-sm text-gray-400">{f.suffix}</span>}
                  </div>
                </Field>
              ))}
            </div>
          </Card>
        ))}
      </div>
      <div className="sticky bottom-4 z-10 flex items-center justify-end gap-3 rounded-xl border border-gray-200 bg-white/95 p-3 shadow-lg backdrop-blur">
        <span className="mr-auto text-sm text-gray-500">
          {changed.length ? `${changed.length} alan değişti` : `Son güncelleme: ${formatDateTime(config.updatedAt)}`}
        </span>
        <Button variant="ghost" disabled={!changed.length || busy} onClick={() => { setValues(initial); setErrors({}); }}>
          Geri al
        </Button>
        <Button variant="primary" icon={Save} loading={busy} disabled={!changed.length} onClick={save}>
          Kaydet
        </Button>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Moderasyon
// ---------------------------------------------------------------------------

function ModerationTab({ config }: { config: AppConfig }) {
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const [words, setWords] = useState<string[]>(config.bannedWords ?? []);
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const dirty = JSON.stringify([...words].sort()) !== JSON.stringify([...(config.bannedWords ?? [])].sort());

  const toggleApproval = async (v: boolean) => {
    const ok = await confirm({
      title: v ? 'Kampanya onayı açılsın mı?' : 'Kampanya onayı kapatılsın mı?',
      message: v
        ? 'Esnafların yeni eklediği veya içeriğini değiştirdiği kampanyalar, siz onaylayana kadar müşterilere gösterilmez.'
        : 'Yeni kampanyalar doğrudan yayına çıkar. Onay kuyruğunda bekleyen kampanyalar orada kalmaya devam eder.',
      confirmLabel: v ? 'Onayı aç' : 'Onayı kapat',
    });
    if (!ok) return;
    await runAction(() => repo.updateConfig({ requireCampaignApproval: v }), v ? 'Kampanya onayı açıldı' : 'Kampanya onayı kapatıldı');
    invalidate('config', 'meta', 'dashboard');
  };

  const add = (raw: string) => {
    const parts = raw
      .split(/[,\n]/)
      .map((w) => w.trim().toLocaleLowerCase('tr-TR'))
      .filter((w) => w && w.length <= 60);
    if (!parts.length) return;
    setWords((ws) => Array.from(new Set([...ws, ...parts])));
    setText('');
  };

  const saveWords = async () => {
    setBusy(true);
    const ok = await runAction(() => repo.updateConfig({ bannedWords: words }), 'Yasaklı kelimeler kaydedildi');
    setBusy(false);
    if (ok) invalidate('config');
  };

  return (
    <div className="grid gap-5 xl:grid-cols-2">
      <Card title="Kampanya onayı" subtitle="Kampanyalar yayına çıkmadan önce yönetici incelemesinden geçsin mi?">
        <Switch
          checked={config.requireCampaignApproval}
          onChange={toggleApproval}
          label={config.requireCampaignApproval ? 'Onay açık' : 'Onay kapalı'}
          description="Açıkken yeni kampanyalar ve içeriği değiştirilen kampanyalar Onay Kuyruğu'na düşer. Esnaf, kampanyasını “İncelemede” sekmesinde görür; reddedilirse sebebini de görür."
        />
        <div className="mt-4">
          <Link to="/moderation" className="inline-flex items-center gap-1.5 text-sm font-semibold text-brand-700 hover:underline">
            <ClipboardCheck size={16} /> Onay Kuyruğu'na git
          </Link>
        </div>
      </Card>
      <Card
        title="Yasaklı kelimeler"
        subtitle="Kampanya başlığı/açıklaması ve işletme adı/tanıtımında bu ifadeler varsa kayıt reddedilir (Türkçe harf ve büyük/küçük harf duyarsız, tam kelime)"
      >
        <div className="flex gap-2">
          <Input
            value={text}
            placeholder="Kelime veya ifade yazıp Enter'a basın (virgülle birden fazla)"
            onChange={(e) => {
              const v = e.target.value;
              if (v.includes(',')) add(v);
              else setText(v);
            }}
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                e.preventDefault();
                add(text);
              }
            }}
          />
          <Button icon={Plus} onClick={() => add(text)} disabled={!text.trim()}>
            Ekle
          </Button>
        </div>
        <div className="mt-4 flex min-h-12 flex-wrap gap-2">
          {words.length === 0 && <p className="text-sm text-gray-500">Henüz yasaklı kelime yok.</p>}
          {words.map((w) => (
            <span key={w} className="inline-flex items-center gap-1 rounded-full bg-red-50 py-1 pl-3 pr-1 text-sm font-medium text-red-700 ring-1 ring-inset ring-red-200">
              {w}
              <button type="button" onClick={() => setWords((ws) => ws.filter((x) => x !== w))} className="rounded-full p-0.5 hover:bg-red-100" aria-label={`${w} kaldır`}>
                <X size={13} />
              </button>
            </span>
          ))}
        </div>
        <div className="mt-4 flex items-center justify-end gap-2 border-t border-gray-100 pt-4">
          <span className="mr-auto text-xs text-gray-500">{words.length} ifade</span>
          {dirty && (
            <Button variant="ghost" onClick={() => setWords(config.bannedWords ?? [])}>
              Geri al
            </Button>
          )}
          <Button variant="primary" icon={Save} disabled={!dirty} loading={busy} onClick={saveWords}>
            Kaydet
          </Button>
        </div>
      </Card>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Bakım modu
// ---------------------------------------------------------------------------

function MaintenanceTab({ config }: { config: AppConfig }) {
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const [on, setOn] = useState(config.maintenanceMode);
  const [message, setMessage] = useState(config.maintenanceMessage ?? '');
  const [busy, setBusy] = useState(false);
  const dirty = on !== config.maintenanceMode || message !== (config.maintenanceMessage ?? '');

  const save = async () => {
    if (on && !config.maintenanceMode) {
      const ok = await confirm({
        title: 'Bakım modu AÇILSIN mı?',
        message: (
          <>
            <strong className="text-red-600">Mobil uygulama tüm müşteri ve esnaflara kapanacak.</strong> Kullanıcılar yalnızca bakım ekranını görecek; kampanyalar,
            esnaf paneli ve kayıt işlemleri kullanılamayacak. Yönetim paneli çalışmaya devam eder.
          </>
        ),
        confirmLabel: 'Bakım modunu aç',
        danger: true,
      });
      if (!ok) return;
    }
    setBusy(true);
    const ok = await runAction(
      () => repo.updateConfig({ maintenanceMode: on, maintenanceMessage: message.trim() || null }),
      on ? (config.maintenanceMode ? 'Bakım mesajı güncellendi' : 'Bakım modu açıldı') : 'Bakım modu kapalı, uygulama kullanıma açık',
    );
    setBusy(false);
    if (ok) invalidate('config', 'dashboard', 'meta');
  };

  return (
    <div className="grid gap-5 lg:grid-cols-[1fr_320px]">
      <div className="space-y-5">
        <div
          className={cn(
            'flex items-center gap-4 rounded-xl p-5 ring-1 ring-inset',
            config.maintenanceMode ? 'bg-red-600 text-white ring-red-700' : 'bg-emerald-50 text-emerald-900 ring-emerald-200',
          )}
        >
          <span className={cn('flex h-12 w-12 shrink-0 items-center justify-center rounded-full', config.maintenanceMode ? 'bg-white/20' : 'bg-emerald-100')}>
            <Construction size={24} />
          </span>
          <div>
            <div className="text-lg font-extrabold">{config.maintenanceMode ? 'Bakım modu AÇIK' : 'Uygulama kullanıma açık'}</div>
            <div className={cn('text-sm', config.maintenanceMode ? 'text-white/85' : 'text-emerald-800')}>
              {config.maintenanceMode ? 'Mobil uygulama şu an kullanıcılara kapalı.' : 'Bakım modu kapalı; müşteriler ve esnaflar uygulamayı normal kullanıyor.'}
            </div>
          </div>
        </div>
        <Card title="Bakım ayarları">
          <div className="space-y-5">
            <Switch
              checked={on}
              onChange={setOn}
              label="Bakım modu"
              description="Açıkken mobil uygulama (müşteri ve esnaf) yalnızca bakım ekranını gösterir. Değişiklik uygulamaya en geç birkaç dakika içinde yansır."
            />
            <Field label="Kullanıcılara gösterilecek mesaj" hint={`${message.length}/300 · Boş bırakılırsa varsayılan mesaj gösterilir`}>
              <Textarea value={message} maxLength={300} rows={4} onChange={(e) => setMessage(e.target.value)} placeholder="Örn. Daha iyi hizmet için kısa bir bakım yapıyoruz. Saat 14:00'te geri döneceğiz." />
            </Field>
            <div className="flex justify-end gap-2">
              {dirty && (
                <Button variant="ghost" onClick={() => { setOn(config.maintenanceMode); setMessage(config.maintenanceMessage ?? ''); }}>
                  Geri al
                </Button>
              )}
              <Button variant={on && !config.maintenanceMode ? 'danger' : 'primary'} icon={Save} loading={busy} disabled={!dirty} onClick={save}>
                Kaydet
              </Button>
            </div>
          </div>
        </Card>
      </div>
      <div>
        <div className="mb-2 text-[13px] font-semibold text-gray-500">Kullanıcının göreceği ekran</div>
        <div className="mx-auto w-[280px] rounded-[2.2rem] border-[10px] border-gray-900 bg-gray-900 shadow-xl">
          <div className="flex h-[520px] flex-col items-center justify-center rounded-[1.6rem] bg-white px-6 text-center">
            <span className="flex h-16 w-16 items-center justify-center rounded-full bg-amber-50 text-amber-600">
              <Construction size={30} />
            </span>
            <div className="mt-4 text-lg font-extrabold text-gray-900">Kısa bir bakımdayız</div>
            <p className="mt-2 text-[13px] leading-relaxed text-gray-600">
              {message.trim() || 'Uygulamayı sizin için daha iyi hâle getiriyoruz. Lütfen biraz sonra tekrar deneyin.'}
            </p>
            <div className="mt-6 rounded-xl bg-brand-600 px-5 py-2.5 text-sm font-bold text-white">Tekrar dene</div>
          </div>
        </div>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Demo verisi: önizleme + iki aşamalı onayla sıfırlama
// ---------------------------------------------------------------------------

const CONFIRM_WORD = 'ONAYLIYORUM';

const DEMO_ROWS: { key: keyof DemoCounts; label: string }[] = [
  { key: 'customers', label: 'Müşteri hesabı' },
  { key: 'merchants', label: 'Esnaf hesabı' },
  { key: 'shops', label: 'İşletme' },
  { key: 'campaigns', label: 'Kampanya' },
  { key: 'payments', label: 'Ödeme kaydı' },
  { key: 'reports', label: 'Şikayet' },
  { key: 'banners', label: 'Banner' },
  { key: 'announcements', label: 'Duyuru' },
  { key: 'notifications', label: 'Bildirim geçmişi' },
  { key: 'privacyRequests', label: 'KVKK başvurusu' },
  { key: 'follows', label: 'Takip kaydı' },
  { key: 'alerts', label: 'Fırsat alarmı' },
];

function DemoTab() {
  const qc = useQueryClient();
  const { confirm } = useDialogs();
  const q = useQuery({ queryKey: ['demoSummary'], queryFn: repo.demoSummary });
  const [step2, setStep2] = useState(false);
  const [typed, setTyped] = useState('');
  const [busy, setBusy] = useState(false);

  const total = q.data ? DEMO_ROWS.reduce((n, r) => n + (q.data[r.key] ?? 0), 0) : 0;

  const start = async () => {
    const ok = await confirm({
      title: 'Tüm demo verisi silinsin mi?',
      message: (
        <>
          Demo hesapları, işletmeleri, kampanyaları ve demo betiklerinin eklediği diğer tüm kayıtlar <strong className="text-red-600">kalıcı olarak silinecek</strong>.
          Bu işlem geri alınamaz. Gerçek kullanıcıların ve yöneticilerin verilerine dokunulmaz.
        </>
      ),
      confirmLabel: 'Evet',
      cancelLabel: 'Hayır',
      danger: true,
    });
    if (!ok) return;
    setTyped('');
    setStep2(true);
  };

  const run = async () => {
    if (typed !== CONFIRM_WORD) return;
    setBusy(true);
    try {
      const r = await repo.resetDemoData(typed);
      setStep2(false);
      if (r.failedUsers > 0) toast.warning(`Demo verisi silindi, ancak ${r.failedUsers} hesap silinemedi. Tekrar deneyin.`);
      else toast.success(`Demo verisi silindi (${r.deletedUsers} hesap)`);
      await qc.invalidateQueries();
    } catch (e) {
      toast.error(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  if (q.isLoading) return <Loading />;
  if (q.error || !q.data) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;

  return (
    <div className="max-w-3xl space-y-5">
      <Card
        title="Demo verisini sıfırla"
        subtitle="Test için yüklenen örnek veriler (demo betikleri: seed_demo.sql ve seed.mjs --demo). Uygulama yayına çıkmadan önce temizleyin."
      >
        {total === 0 ? (
          <Empty title="Demo verisi yok" subtitle="Sistemde silinecek demo kaydı bulunmuyor." />
        ) : (
          <>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
              {DEMO_ROWS.filter((r) => q.data[r.key] > 0).map((r) => (
                <div key={r.key} className="flex items-center justify-between rounded-lg bg-gray-50 px-3 py-2 text-sm ring-1 ring-inset ring-gray-100">
                  <span className="text-gray-600">{r.label}</span>
                  <span className="font-bold tabular-nums text-gray-900">{q.data[r.key].toLocaleString('tr-TR')}</span>
                </div>
              ))}
            </div>
            <p className="mt-4 text-[12.5px] text-gray-500">
              Silinecek hesaplar: <code>*@hatayesnafim.test</code> ve <code>demo-*@hatayesnafim.com</code>. Yönetici hesapları hiçbir koşulda silinmez. Görseller günlük temizlikte kaldırılır.
            </p>
            <div className="mt-4 flex justify-end">
              <Button variant="danger" icon={Trash2} onClick={start}>
                Tüm demo verisini sil
              </Button>
            </div>
          </>
        )}
      </Card>

      <Modal
        open={step2}
        onClose={() => !busy && setStep2(false)}
        title="Son onay"
        size="sm"
        footer={
          <>
            <Button variant="ghost" disabled={busy} onClick={() => setStep2(false)}>
              Vazgeç
            </Button>
            <Button variant="danger" icon={Trash2} loading={busy} disabled={typed !== CONFIRM_WORD} onClick={run}>
              Kalıcı olarak sil
            </Button>
          </>
        }
      >
        <div className="space-y-4">
          <div className="flex gap-3 rounded-xl bg-red-50 p-3 text-sm text-red-800 ring-1 ring-inset ring-red-200">
            <TriangleAlert size={18} className="mt-0.5 shrink-0" />
            <span>
              {q.data.users.toLocaleString('tr-TR')} demo hesap ve ilişkili tüm kayıtlar silinecek. Bu işlem <strong>geri alınamaz</strong>.
            </span>
          </div>
          <Field label={<>Devam etmek için <strong>{CONFIRM_WORD}</strong> yazın</>}>
            <Input
              autoFocus
              value={typed}
              autoComplete="off"
              spellCheck={false}
              placeholder={CONFIRM_WORD}
              onChange={(e) => setTyped(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && run()}
            />
          </Field>
        </div>
      </Modal>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Listeler: ilçe / kategori / şikayet sebebi
// ---------------------------------------------------------------------------

const KIND_LABEL: Record<LookupKind, { plural: string; single: string }> = {
  districts: { plural: 'İlçeler', single: 'İlçe' },
  categories: { plural: 'Kategoriler', single: 'Kategori' },
  reportReasons: { plural: 'Şikayet sebepleri', single: 'Şikayet sebebi' },
};

function ListsTab() {
  const [kind, setKind] = useState<LookupKind>('districts');
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const q = useQuery({ queryKey: ['lookups'], queryFn: repo.lookups });
  const [editing, setEditing] = useState<LookupItem | 'new' | null>(null);
  const items = q.data?.[kind] ?? [];

  const after = () => invalidate('lookups', 'meta');

  const toggle = async (i: LookupItem, active: boolean) => {
    if (await runAction(() => repo.saveLookup(kind, i.key, { label: i.label, active, ...(kind === 'categories' ? { icon: i.icon ?? 'storefront' } : {}) }), active ? 'Aktif yapıldı' : 'Pasif yapıldı')) after();
  };

  const move = async (index: number, dir: -1 | 1) => {
    const keys = items.map((i) => i.key);
    const j = index + dir;
    if (j < 0 || j >= keys.length) return;
    [keys[index], keys[j]] = [keys[j], keys[index]];
    if (await runAction(() => repo.reorderLookup(kind, keys))) after();
  };

  const remove = async (i: LookupItem) => {
    const ok = await confirm({
      title: `${KIND_LABEL[kind].single} silinsin mi?`,
      message: `"${i.label}" kalıcı olarak silinecek. Kullanımda olan kayıtlar silinemez; bunun yerine pasif yapabilirsiniz.`,
      confirmLabel: 'Sil',
      danger: true,
    });
    if (ok && (await runAction(() => repo.deleteLookup(kind, i.key), 'Silindi'))) after();
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <Segmented<LookupKind>
          value={kind}
          onChange={setKind}
          options={(Object.keys(KIND_LABEL) as LookupKind[]).map((k) => ({ value: k, label: `${KIND_LABEL[k].plural}${q.data ? ` (${q.data[k].length})` : ''}` }))}
        />
        <Button variant="primary" icon={Plus} className="ml-auto" onClick={() => setEditing('new')}>
          Yeni {KIND_LABEL[kind].single.toLocaleLowerCase('tr-TR')}
        </Button>
      </div>
      <p className="text-[13px] text-gray-500">
        Pasif kayıtlar uygulamadaki seçicilerde gösterilmez ama mevcut işletme ve şikayetlerde etiketi görünmeye devam eder. Sıra, uygulamadaki listeleme sırasıdır.
      </p>
      <Card padded={false}>
        {q.isLoading ? (
          <Loading />
        ) : q.error ? (
          <ErrorState error={q.error} onRetry={() => q.refetch()} />
        ) : !items.length ? (
          <Empty title="Kayıt yok" />
        ) : (
          <ul className="divide-y divide-gray-100">
            {items.map((i, idx) => {
              const I = iconFor(i.icon);
              return (
                <li key={i.key} className={cn('flex items-center gap-3 px-4 py-3', !i.active && 'bg-gray-50/70')}>
                  <div className="flex flex-col">
                    <IconButton icon={ArrowUp} title="Yukarı taşı" disabled={idx === 0} onClick={() => move(idx, -1)} className="h-6 w-6" />
                    <IconButton icon={ArrowDown} title="Aşağı taşı" disabled={idx === items.length - 1} onClick={() => move(idx, 1)} className="h-6 w-6" />
                  </div>
                  {kind === 'categories' && (
                    <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg bg-brand-50 text-brand-700">
                      <I size={18} />
                    </span>
                  )}
                  <div className="min-w-0 flex-1">
                    <div className={cn('truncate font-semibold', i.active ? 'text-gray-900' : 'text-gray-400 line-through')}>{i.label}</div>
                    <div className="truncate font-mono text-xs text-gray-500">{i.key}</div>
                  </div>
                  <Badge tone={i.usage ? 'blue' : 'gray'}>
                    {i.usage} {kind === 'reportReasons' ? 'şikayet' : 'işletme'}
                  </Badge>
                  <Switch checked={i.active} onChange={(v) => toggle(i, v)} />
                  <IconButton icon={Pencil} title="Düzenle" onClick={() => setEditing(i)} />
                  <IconButton icon={Trash2} title="Sil" tone="danger" onClick={() => remove(i)} />
                </li>
              );
            })}
          </ul>
        )}
      </Card>
      {editing && <LookupModal kind={kind} item={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={after} />}
    </div>
  );
}

function LookupModal({ kind, item, onClose, onSaved }: { kind: LookupKind; item: LookupItem | null; onClose: () => void; onSaved: () => void }) {
  const [label, setLabel] = useState(item?.label ?? '');
  const [icon, setIcon] = useState(item?.icon ?? 'storefront');
  const [active, setActive] = useState(item?.active ?? true);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const valid = label.trim().length >= 2;

  const save = async () => {
    setBusy(true);
    setError(null);
    try {
      await repo.saveLookup(kind, item?.key ?? null, { label: label.trim(), active, ...(kind === 'categories' ? { icon } : {}) });
      toast.success(item ? 'Kaydedildi' : 'Eklendi');
      onSaved();
      onClose();
    } catch (e) {
      setError(e instanceof ApiError ? e.fields.label ?? e.message : errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open
      onClose={onClose}
      title={item ? `${KIND_LABEL[kind].single} düzenle` : `Yeni ${KIND_LABEL[kind].single.toLocaleLowerCase('tr-TR')}`}
      size={kind === 'categories' ? 'md' : 'sm'}
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" loading={busy} disabled={!valid} onClick={save}>
            Kaydet
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <Field label="Ad" error={error} hint={item ? `Anahtar: ${item.key} (değiştirilemez)` : 'Anahtar addan otomatik üretilir ve sonradan değiştirilemez'}>
          <Input autoFocus value={label} maxLength={60} onChange={(e) => setLabel(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && valid && save()} />
        </Field>
        {kind === 'categories' && (
          <Field label="Simge">
            <div className="grid grid-cols-6 gap-2 sm:grid-cols-8">
              {CATEGORY_ICONS.map(({ name, Icon }) => (
                <button
                  key={name}
                  type="button"
                  title={name}
                  onClick={() => setIcon(name)}
                  className={cn(
                    'flex aspect-square items-center justify-center rounded-lg ring-1 ring-inset transition',
                    icon === name ? 'bg-brand-600 text-white ring-brand-600' : 'bg-white text-gray-600 ring-gray-200 hover:bg-gray-50',
                  )}
                >
                  <Icon size={19} />
                </button>
              ))}
            </div>
          </Field>
        )}
        <Switch checked={active} onChange={setActive} label="Aktif" description="Pasif kayıtlar uygulamadaki seçicilerde gösterilmez" />
      </div>
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// Özellik anahtarları
// ---------------------------------------------------------------------------

function FlagsTab() {
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const q = useQuery({ queryKey: ['flags'], queryFn: repo.flags });
  const [editing, setEditing] = useState<Flag | 'new' | null>(null);
  const after = () => invalidate('flags', 'meta');

  const toggle = async (f: Flag, enabled: boolean) => {
    if (await runAction(() => repo.saveFlag(f.key, { label: f.label, description: f.description, enabled, audience: f.audience }), enabled ? `"${f.label}" açıldı` : `"${f.label}" kapatıldı`)) after();
  };

  const remove = async (f: Flag) => {
    const ok = await confirm({
      title: 'Özellik anahtarı silinsin mi?',
      message: `"${f.label}" (${f.key}) silinecek. Uygulama bu anahtarı tanımıyorsa özellik açık kabul edilir.`,
      confirmLabel: 'Sil',
      danger: true,
    });
    if (ok && (await runAction(() => repo.deleteFlag(f.key), 'Silindi'))) after();
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <p className="flex-1 text-[13px] text-gray-500">Uygulamadaki özellikleri yeni sürüm yayınlamadan açıp kapatın. Değişiklik uygulamaya birkaç dakika içinde yansır.</p>
        <Button variant="primary" icon={Plus} onClick={() => setEditing('new')}>
          Yeni anahtar
        </Button>
      </div>
      {q.isLoading ? (
        <Loading />
      ) : q.error ? (
        <ErrorState error={q.error} onRetry={() => q.refetch()} />
      ) : !q.data?.length ? (
        <Empty icon={ToggleLeft} title="Özellik anahtarı yok" />
      ) : (
        <div className="grid gap-3 md:grid-cols-2">
          {q.data.map((f) => (
            <div key={f.key} className={cn('flex gap-4 rounded-xl border bg-white p-4 shadow-card', f.enabled ? 'border-gray-200' : 'border-gray-200 bg-gray-50/70')}>
              <div className="min-w-0 flex-1">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="font-semibold text-gray-900">{f.label}</span>
                  <Badge tone={f.audience === 'all' ? 'gray' : f.audience === 'merchants' ? 'purple' : 'blue'}>{audienceLabel(f.audience)}</Badge>
                </div>
                <div className="mt-0.5 font-mono text-xs text-gray-500">{f.key}</div>
                {f.description && <p className="mt-2 text-[13px] text-gray-600">{f.description}</p>}
                <div className="mt-2 text-xs text-gray-400" title={formatDateTime(f.updatedAt)}>
                  {f.updatedByName ? `${f.updatedByName} · ` : ''}
                  {formatDateTime(f.updatedAt)}
                </div>
              </div>
              <div className="flex flex-col items-end gap-2">
                <Switch checked={f.enabled} onChange={(v) => toggle(f, v)} />
                <div className="flex">
                  <IconButton icon={Pencil} title="Düzenle" onClick={() => setEditing(f)} />
                  <IconButton icon={Trash2} title="Sil" tone="danger" onClick={() => remove(f)} />
                </div>
              </div>
            </div>
          ))}
        </div>
      )}
      {editing && <FlagModal flag={editing === 'new' ? null : editing} onClose={() => setEditing(null)} onSaved={after} />}
    </div>
  );
}

function FlagModal({ flag, onClose, onSaved }: { flag: Flag | null; onClose: () => void; onSaved: () => void }) {
  const [key, setKey] = useState(flag?.key ?? '');
  const [label, setLabel] = useState(flag?.label ?? '');
  const [description, setDescription] = useState(flag?.description ?? '');
  const [enabled, setEnabled] = useState(flag?.enabled ?? true);
  const [audience, setAudience] = useState<Audience>(flag?.audience ?? 'all');
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const keyValid = /^[a-z0-9_]{2,40}$/.test(key);

  useEffect(() => setErrors({}), [key, label]);

  const save = async () => {
    const errs: Record<string, string> = {};
    if (!keyValid) errs.key = 'Yalnızca küçük harf, rakam ve _ (2-40 karakter)';
    if (label.trim().length < 2) errs.label = 'Ad girin';
    if (Object.keys(errs).length) return setErrors(errs);
    setBusy(true);
    try {
      await repo.saveFlag(key, { label: label.trim(), description: description.trim() || null, enabled, audience });
      toast.success('Kaydedildi');
      onSaved();
      onClose();
    } catch (e) {
      if (e instanceof ApiError) setErrors(e.fields);
      toast.error(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open
      onClose={onClose}
      title={flag ? 'Özellik anahtarını düzenle' : 'Yeni özellik anahtarı'}
      size="sm"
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
      <div className="space-y-4">
        <Field label="Anahtar" error={errors.key} hint={flag ? 'Anahtar değiştirilemez' : 'Uygulama kodunda kullanılan ad, ör. new_checkout'}>
          <Input value={key} disabled={!!flag} className="font-mono" onChange={(e) => setKey(e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, '_'))} />
        </Field>
        <Field label="Ad" error={errors.label}>
          <Input value={label} maxLength={80} onChange={(e) => setLabel(e.target.value)} />
        </Field>
        <Field label="Açıklama" hint={`${description.length}/300`}>
          <Textarea value={description} maxLength={300} onChange={(e) => setDescription(e.target.value)} />
        </Field>
        <Field label="Hedef kitle">
          <Select value={audience} onChange={(e) => setAudience(e.target.value as Audience)}>
            <option value="all">Herkes</option>
            <option value="customers">Müşteriler</option>
            <option value="merchants">Esnaflar</option>
          </Select>
        </Field>
        <Switch checked={enabled} onChange={setEnabled} label="Açık" />
      </div>
    </Modal>
  );
}

