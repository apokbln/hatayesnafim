import { useQuery } from '@tanstack/react-query';
import {
  ArrowLeft,
  BadgeCheck,
  Ban,
  CalendarPlus,
  Check,
  Eye,
  Gift,
  KeyRound,
  MapPin,
  MessageCircle,
  Pencil,
  Phone,
  Play,
  ShieldOff,
  Tag,
  Wallet,
  X,
} from 'lucide-react';
import { useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { Page } from '../components/Layout';
import { TempPasswordModal } from '../components/modals';
import { Avatar, Badge, Button, Card, ErrorState, IconButton, KeyValue, Kpi, Loading, runAction, useDialogs } from '../components/ui';
import { formatDate, formatDateTime, formatInt, formatPhone, formatPrice } from '../lib/format';
import { useCan, useInvalidate, useMeta } from '../lib/hooks';
import { auditLabel, shopStatusLabel, shopStatusTone } from '../lib/labels';
import { repo } from '../lib/repo';
import { ShopFormModal, SubscriptionModal } from './shopForms';
import { subscriptionText, subscriptionTone } from './ShopsPage';

export default function ShopDetailPage() {
  const { id = '' } = useParams();
  const navigate = useNavigate();
  const meta = useMeta();
  const can = useCan();
  const invalidate = useInvalidate();
  const { confirm, prompt } = useDialogs();
  const q = useQuery({ queryKey: ['shop', id], queryFn: () => repo.shop(id) });
  const [editing, setEditing] = useState(false);
  const [subOpen, setSubOpen] = useState(false);
  const [temp, setTemp] = useState<{ name: string; email: string; password: string; phone?: string | null } | null>(null);

  const back = <IconButton icon={ArrowLeft} title="Esnaflar" onClick={() => navigate('/shops')} className="h-10 w-10 bg-white ring-1 ring-gray-200" />;
  const refresh = () => invalidate('shop', 'shops', 'dashboard', 'payments');

  if (q.isLoading) return <Page title="Esnaf Detayı" back={back}><Loading /></Page>;
  if (q.error || !q.data) return <Page title="Esnaf Detayı" back={back}><ErrorState error={q.error} onRetry={() => q.refetch()} /></Page>;

  const { shop: s, payments, stats, history } = q.data;
  const isSuper = can('super');
  const finance = can('finance');
  const act = async (fn: () => Promise<unknown>, msg: string) => {
    if (await runAction(fn, msg)) refresh();
  };

  const approve = async () => {
    const days = await prompt({ title: 'İşletmeyi onayla', label: 'Ücretsiz deneme süresi (gün, 0 = yok)', initial: String(meta.trialDays), type: 'number', confirmLabel: 'Onayla' });
    if (days != null) await act(() => repo.approveShop(id, Math.max(0, Math.min(90, Number(days) || 0))), 'İşletme onaylandı');
  };
  const reject = async () => {
    const r = await prompt({ title: 'Başvuruyu reddet', label: 'Red sebebi (esnafa gösterilir)', minLength: 3, multiline: true, confirmLabel: 'Reddet' });
    if (r) await act(() => repo.rejectShop(id, r), 'Başvuru reddedildi');
  };
  const suspend = async () => {
    const r = await prompt({ title: 'İşletmeyi askıya al', label: 'Sebep (esnafa gösterilir)', minLength: 3, multiline: true, confirmLabel: 'Askıya al' });
    if (r) await act(() => repo.suspendShop(id, r), 'İşletme askıya alındı, kampanyaları gizlendi');
  };
  const reactivate = async () => {
    if (await confirm({ title: 'Yeniden aktifleştir', message: `${s.name} tekrar yayına alınsın mı?` })) await act(() => repo.reactivateShop(id), 'İşletme yeniden aktif');
  };
  const toggleVerified = async () => {
    const ok = await confirm({
      title: s.isVerified ? 'Doğrulama rozetini kaldır' : 'Doğrulanmış işletme rozeti ver',
      message: s.isVerified
        ? `${s.name} artık uygulamada doğrulanmış olarak görünmeyecek.`
        : `${s.name} uygulamada mavi tikli "Doğrulanmış işletme" olarak görünecek. Belgelerini kontrol ettiğinizden emin olun.`,
      confirmLabel: s.isVerified ? 'Kaldır' : 'Rozet ver',
    });
    if (ok) await act(() => repo.setShopVerified(id, !s.isVerified), s.isVerified ? 'Rozet kaldırıldı' : 'İşletme doğrulandı');
  };
  const resetPassword = async () => {
    if (!s.owner) return;
    const ok = await confirm({
      title: 'Geçici şifre ata',
      message: `${s.owner.name} için yeni bir geçici şifre üretilecek. Mevcut şifresi ve tüm oturumları geçersiz olacak.`,
      confirmLabel: 'Şifre üret',
    });
    if (!ok) return;
    let pwd = '';
    if (await runAction(async () => (pwd = await repo.resetPassword(s.owner!.id)))) {
      setTemp({ name: s.owner.name, email: s.owner.email, password: pwd, phone: s.owner.phone ?? s.whatsapp ?? s.phone });
    }
  };

  return (
    <Page title="Esnaf Detayı" back={back}>
      <div className="space-y-5">
        <Card>
          <div className="flex flex-col gap-5 lg:flex-row lg:items-center">
            <div className="flex min-w-0 flex-1 items-center gap-4">
              <Avatar url={s.logoUrl} name={s.name} size={64} />
              <div className="min-w-0">
                <h2 className="flex items-center gap-2 text-xl font-extrabold text-gray-900">
                  <span className="truncate">{s.name}</span>
                  {s.isVerified && <BadgeCheck size={20} className="shrink-0 text-blue-600" />}
                </h2>
                <div className="mt-2 flex flex-wrap gap-1.5">
                  <Badge tone={shopStatusTone[s.status]}>{shopStatusLabel[s.status]}</Badge>
                  <Badge>{meta.categoryLabel(s.category)}</Badge>
                  <Badge icon={MapPin}>{meta.districtLabel(s.district)}</Badge>
                  <Badge tone={subscriptionTone(s.subscription)}>{subscriptionText(s.subscription)}</Badge>
                </div>
              </div>
            </div>
            {isSuper && (
              <div className="flex flex-wrap gap-2">
                {(s.status === 'pending' || s.status === 'rejected') && (
                  <Button variant="success" icon={Check} onClick={approve}>
                    Onayla
                  </Button>
                )}
                {s.status === 'pending' && (
                  <Button icon={X} onClick={reject}>
                    Reddet
                  </Button>
                )}
                {s.status === 'approved' && (
                  <Button icon={Ban} onClick={suspend}>
                    Askıya al
                  </Button>
                )}
                {s.status === 'suspended' && (
                  <Button variant="primary" icon={Play} onClick={reactivate}>
                    Yeniden aktifleştir
                  </Button>
                )}
                <Button icon={s.isVerified ? ShieldOff : BadgeCheck} onClick={toggleVerified}>
                  {s.isVerified ? 'Rozeti kaldır' : 'Doğrula'}
                </Button>
                <Button icon={Pencil} onClick={() => setEditing(true)}>
                  Düzenle
                </Button>
              </div>
            )}
          </div>
          {s.statusReason && <p className="mt-4 rounded-lg bg-red-50 px-3 py-2 text-sm text-red-700">Durum notu: {s.statusReason}</p>}
        </Card>

        <div className="grid grid-cols-2 gap-3 xl:grid-cols-4">
          <Kpi
            label="Yayındaki kampanya"
            value={stats.activeCampaigns}
            icon={Tag}
            tone="green"
            hint={`${stats.totalCampaigns} toplam`}
            onClick={can('moderation') ? () => navigate(`/campaigns?shopId=${s.id}`) : undefined}
          />
          <Kpi label="Görüntülenme (30 gün)" value={formatInt(stats.last30?.views)} icon={Eye} tone="brand" />
          <Kpi label="Arama (30 gün)" value={formatInt(stats.last30?.calls)} icon={Phone} tone="blue" />
          <Kpi label="WhatsApp (30 gün)" value={formatInt(stats.last30?.whatsapps)} icon={MessageCircle} tone="green" />
        </div>

        <div className="grid gap-5 lg:grid-cols-3">
          <Card title="İşletme bilgileri">
            {s.neighborhood && <KeyValue label="Mahalle">{s.neighborhood}</KeyValue>}
            <KeyValue label="Adres">{s.address}</KeyValue>
            <KeyValue label="Telefon">{formatPhone(s.phone)}</KeyValue>
            {s.whatsapp && <KeyValue label="WhatsApp">{formatPhone(s.whatsapp)}</KeyValue>}
            {s.description && <KeyValue label="Tanıtım">{s.description}</KeyValue>}
            <KeyValue label="Kayıt">{formatDateTime(s.createdAt)}</KeyValue>
            {s.isVerified && s.verifiedAt && <KeyValue label="Doğrulama">{formatDate(s.verifiedAt)}</KeyValue>}
          </Card>
          {s.owner && (
            <Card title="Hesap sahibi">
              <KeyValue label="Ad Soyad">{s.owner.name}</KeyValue>
              <KeyValue label="E-posta">{s.owner.email}</KeyValue>
              {s.owner.phone && <KeyValue label="Cep">{formatPhone(s.owner.phone)}</KeyValue>}
              <KeyValue label="Hesap">{s.owner.isActive ? <Badge tone="green">Aktif</Badge> : <Badge tone="red">Devre dışı</Badge>}</KeyValue>
              {isSuper && (
                <Button icon={KeyRound} size="sm" className="mt-3" onClick={resetPassword}>
                  Geçici şifre ata
                </Button>
              )}
            </Card>
          )}
          <Card title="Abonelik">
            <KeyValue label="Durum">{s.subscription.isActive ? 'Aktif' : s.subscription.endsAt ? 'Süresi doldu' : 'Başlamadı'}</KeyValue>
            {s.subscription.endsAt && <KeyValue label="Bitiş">{formatDate(s.subscription.endsAt)}</KeyValue>}
            {s.subscription.isActive && <KeyValue label="Kalan">{s.subscription.daysLeft} gün</KeyValue>}
            {finance && (
              <Button icon={CalendarPlus} size="sm" variant="primary" className="mt-3" onClick={() => setSubOpen(true)}>
                Süre ekle / ayarla
              </Button>
            )}
          </Card>
        </div>

        {finance && (
          <Card title="Ödeme / uzatma geçmişi">
            {payments.length === 0 ? (
              <p className="text-sm text-gray-500">Kayıt yok</p>
            ) : (
              <ul className="divide-y divide-gray-100">
                {payments.map((p) => (
                  <li key={p.id} className="flex items-center gap-3 py-2.5 text-sm">
                    {p.amount > 0 ? <Wallet size={18} className="text-teal-600" /> : <Gift size={18} className="text-gray-400" />}
                    <div className="min-w-0 flex-1">
                      <div className="font-semibold">{p.amount > 0 ? formatPrice(p.amount) : 'Ücretsiz'}</div>
                      <div className="truncate text-xs text-gray-500">
                        {p.coveredFrom && p.coveredTo && `${formatDate(p.coveredFrom)} → ${formatDate(p.coveredTo)}`}
                        {p.note && ` · ${p.note}`}
                      </div>
                    </div>
                    <span className="text-xs text-gray-500">{formatDateTime(p.paidAt)}</span>
                  </li>
                ))}
              </ul>
            )}
          </Card>
        )}

        {history.length > 0 && (
          <Card title="İşlem geçmişi" subtitle="Bu işletmede yöneticilerin yaptığı işlemler" actions={<Link to="/audit" className="text-sm font-semibold text-brand-600 hover:underline">İşlem kaydı</Link>}>
            <ul className="divide-y divide-gray-100">
              {history.map((h, i) => (
                <li key={i} className="flex gap-3 py-2.5 text-sm">
                  <div className="min-w-0 flex-1">
                    <div className="font-semibold text-gray-900">{auditLabel(h.action)}</div>
                    <div className="text-xs text-gray-500">
                      {h.actorName ?? 'Sistem'}
                      {h.details?.reason ? ` · Sebep: ${String(h.details.reason)}` : ''}
                      {h.details?.note ? ` · Not: ${String(h.details.note)}` : ''}
                    </div>
                  </div>
                  <span className="shrink-0 text-xs text-gray-500">{formatDateTime(h.createdAt)}</span>
                </li>
              ))}
            </ul>
          </Card>
        )}
      </div>

      <ShopFormModal
        open={editing}
        shop={s}
        onClose={() => setEditing(false)}
        onSubmit={async (body) => {
          await repo.updateShop(id, body);
          setEditing(false);
          refresh();
        }}
      />
      <SubscriptionModal
        open={subOpen}
        current={s.subscription}
        defaultAmount={meta.priceTry}
        onClose={() => setSubOpen(false)}
        onSubmit={async (o) => {
          if (await runAction(() => repo.updateSubscription(id, o), 'Abonelik güncellendi')) {
            setSubOpen(false);
            refresh();
          }
        }}
      />
      <TempPasswordModal data={temp} onClose={() => setTemp(null)} />
    </Page>
  );
}
