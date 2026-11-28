import {
  AlertCircle,
  BadgeCheck,
  Bug,
  CalendarClock,
  CheckCircle2,
  ChevronRight,
  ClipboardCheck,
  Construction,
  Flag,
  Hourglass,
  LayoutTemplate,
  Megaphone,
  RefreshCw,
  ShieldAlert,
  ShieldCheck,
  SlidersHorizontal,
  Store,
  PlusCircle,
  Tag,
  Users,
  Wallet,
  type LucideIcon,
} from 'lucide-react';
import { Link, useNavigate } from 'react-router-dom';
import { useAuth } from '../auth/AuthProvider';
import { CHART_COLORS, TrendChart } from '../components/charts';
import { Page } from '../components/Layout';
import { Badge, Button, Card, cn, ErrorState, IconButton, Kpi, Loading, toneClasses } from '../components/ui';
import { formatInt, formatPrice, formatShortDate, formatWeekday, timeAgo } from '../lib/format';
import { useCan, useDashboard } from '../lib/hooks';
import { adminRoleLabel, auditLabel, type Tone } from '../lib/labels';

type Task = { icon: LucideIcon; tone: Tone; text: string; to: string };

export default function DashboardPage() {
  const { user } = useAuth();
  const { data: d, error, isLoading, refetch, isFetching } = useDashboard();
  const can = useCan();
  const navigate = useNavigate();
  const hour = new Date().getHours();
  const greet = hour < 12 ? 'Günaydın' : hour < 18 ? 'İyi günler' : 'İyi akşamlar';

  const header = (children: React.ReactNode) => (
    <Page
      title={`${greet}${user ? `, ${user.name.split(' ')[0]}` : ''}`}
      subtitle={`${formatWeekday(new Date())} · ${adminRoleLabel(user?.adminRole)}`}
      actions={<IconButton icon={RefreshCw} title="Yenile" onClick={() => refetch()} className={isFetching ? 'animate-spin' : ''} />}
    >
      {children}
    </Page>
  );

  if (isLoading) return header(<Loading />);
  if (error || !d) return header(<ErrorState error={error} onRetry={() => refetch()} />);

  const tasks: Task[] = [];
  if (can('super') && d.pendingShops) tasks.push({ icon: Hourglass, tone: 'amber', text: `${d.pendingShops} esnaf başvurusu onay bekliyor`, to: '/shops?status=pending' });
  if (can('moderation') && d.pendingCampaigns) tasks.push({ icon: ClipboardCheck, tone: 'purple', text: `${d.pendingCampaigns} kampanya onay kuyruğunda`, to: '/moderation' });
  if (can('moderation') && d.openReports) tasks.push({ icon: Flag, tone: 'red', text: `${d.openReports} açık şikayet`, to: '/reports' });
  if (can('super') && d.overduePrivacyRequests) tasks.push({ icon: ShieldAlert, tone: 'red', text: `${d.overduePrivacyRequests} KVKK başvurusunun süresi geçti`, to: '/privacy' });
  else if (can('super') && d.openPrivacyRequests) tasks.push({ icon: ShieldCheck, tone: 'blue', text: `${d.openPrivacyRequests} KVKK başvurusu yanıt bekliyor`, to: '/privacy' });
  if (can('finance') && d.expiringSoonShops) tasks.push({ icon: CalendarClock, tone: 'amber', text: `${d.expiringSoonShops} esnafın aboneliği 7 gün içinde bitiyor`, to: '/shops?subscription=expiring' });
  if (can('super') && d.openErrors) tasks.push({ icon: Bug, tone: 'amber', text: `${d.openErrors} çözülmemiş uygulama hatası`, to: '/errors' });

  const daily = d.daily.map((p) => ({ ...p, label: formatShortDate(p.day) }));

  return header(
    <div className="space-y-5">
      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-6">
        <Kpi label="Aktif abone esnaf" value={formatInt(d.activeShops)} icon={Store} tone="green" hint={d.newShops7d ? `+${d.newShops7d} yeni (7 gün)` : undefined} onClick={() => navigate('/shops?subscription=active')} />
        <Kpi
          label="Yayındaki kampanya"
          value={formatInt(d.activeCampaigns)}
          icon={Tag}
          tone="blue"
          hint={d.featuredCampaigns ? `${d.featuredCampaigns} vitrinde` : undefined}
          onClick={can('moderation') ? () => navigate('/campaigns') : undefined}
        />
        <Kpi
          label="Kayıtlı müşteri"
          value={formatInt(d.customers)}
          icon={Users}
          tone="purple"
          hint={d.newCustomers7d ? `+${d.newCustomers7d} yeni (7 gün)` : undefined}
          onClick={can('super') ? () => navigate('/users?role=customer') : undefined}
        />
        {d.monthRevenueTry != null && <Kpi label="Bu ay tahsilat" value={formatPrice(d.monthRevenueTry)} icon={Wallet} tone="teal" onClick={() => navigate('/analytics?tab=revenue')} />}
        <Kpi label="Aboneliği biten" value={formatInt(d.expiredShops)} icon={AlertCircle} tone="red" onClick={() => navigate('/shops?subscription=expired')} />
        <Kpi label="Doğrulanmış işletme" value={formatInt(d.verifiedShops)} icon={BadgeCheck} tone="blue" onClick={() => navigate('/shops?subscription=verified')} />
      </div>

      <div className="grid gap-5 xl:grid-cols-5">
        <div className="space-y-5 xl:col-span-3">
          <Card
            title="Son 14 gün etkileşim"
            subtitle="Kampanya + işletme görüntülenmeleri ve arama / WhatsApp tıklamaları"
            actions={
              <Link to="/analytics" className="text-sm font-semibold text-brand-600 hover:underline">
                Ayrıntılı analiz
              </Link>
            }
          >
            <TrendChart
              data={daily}
              xKey="label"
              series={[
                { key: 'views', label: 'Görüntülenme', color: CHART_COLORS.brand },
                { key: 'contacts', label: 'İletişim', color: CHART_COLORS.blue },
              ]}
            />
          </Card>

          {d.recentActivity && (
            <Card
              title="Son işlemler"
              actions={
                <Link to="/audit" className="text-sm font-semibold text-brand-600 hover:underline">
                  Tümü
                </Link>
              }
            >
              {d.recentActivity.length === 0 ? (
                <p className="text-sm text-gray-500">Henüz kayıtlı işlem yok</p>
              ) : (
                <ul className="divide-y divide-gray-100">
                  {d.recentActivity.map((a) => (
                    <li key={a.id} className="flex items-start gap-3 py-2.5 text-[13.5px]">
                      <span className="mt-0.5 h-2 w-2 shrink-0 rounded-full bg-brand-500" />
                      <p className="flex-1 text-gray-700">
                        <b className="text-gray-900">{a.actorName ?? 'Sistem'}</b> {auditLabel(a.action).toLocaleLowerCase('tr')}
                        {a.targetLabel && <span className="font-medium text-gray-900">: {a.targetLabel}</span>}
                      </p>
                      <span className="shrink-0 text-xs text-gray-400" title={a.createdAt}>
                        {timeAgo(a.createdAt)}
                      </span>
                    </li>
                  ))}
                </ul>
              )}
            </Card>
          )}
        </div>

        <div className="space-y-5 xl:col-span-2">
          <Card title="Yapılacaklar" subtitle={tasks.length ? `${tasks.length} konu ilginizi bekliyor` : 'Bekleyen iş yok'}>
            {tasks.length === 0 ? (
              <div className="flex items-center gap-3 rounded-lg bg-emerald-50 px-4 py-4 text-sm text-emerald-800">
                <CheckCircle2 size={20} /> Her şey yolunda. Onay bekleyen başvuru veya şikayet yok.
              </div>
            ) : (
              <div className="space-y-2">
                {tasks.map((t) => {
                  const I = t.icon;
                  const tc = toneClasses[t.tone];
                  return (
                    <Link key={t.to} to={t.to} className={cn('flex items-center gap-3 rounded-lg px-3.5 py-3 text-[13.5px] font-semibold transition hover:brightness-95', tc.soft)}>
                      <I size={18} className={tc.text} />
                      <span className="flex-1 text-gray-900">{t.text}</span>
                      <ChevronRight size={16} className="text-gray-400" />
                    </Link>
                  );
                })}
              </div>
            )}
          </Card>

          <Card title="Sistem durumu">
            <div className="divide-y divide-gray-100 text-sm">
              {[
                { icon: Construction, label: 'Bakım modu', value: <Badge tone={d.maintenance ? 'red' : 'green'}>{d.maintenance ? 'AÇIK' : 'Kapalı'}</Badge>, to: '/settings?tab=maintenance' },
                { icon: ClipboardCheck, label: 'Kampanya onayı', value: <Badge tone={d.campaignApproval ? 'purple' : 'gray'}>{d.campaignApproval ? 'Açık' : 'Kapalı'}</Badge>, to: '/settings?tab=moderation' },
                { icon: CalendarClock, label: 'Zamanlanmış mesaj', value: <Badge tone="blue">{d.scheduledMessages}</Badge>, to: '/notifications?tab=scheduled' },
              ].map((r) => {
                const I = r.icon;
                const body = (
                  <>
                    <I size={17} className="text-gray-400" />
                    <span className="flex-1">{r.label}</span>
                    {r.value}
                  </>
                );
                return can('super') ? (
                  <Link key={r.label} to={r.to} className="flex items-center gap-3 py-2.5 hover:text-brand-700">
                    {body}
                  </Link>
                ) : (
                  <div key={r.label} className="flex items-center gap-3 py-2.5">
                    {body}
                  </div>
                );
              })}
            </div>
          </Card>

          {can('super') && (
            <Card title="Hızlı işlemler">
              <div className="grid grid-cols-2 gap-2">
                <Button icon={Megaphone} onClick={() => navigate('/notifications')}>
                  Bildirim gönder
                </Button>
                <Button icon={LayoutTemplate} onClick={() => navigate('/showcase')}>
                  Banner ekle
                </Button>
                <Button icon={PlusCircle} onClick={() => navigate('/shops?new=1')}>
                  Esnaf ekle
                </Button>
                <Button icon={SlidersHorizontal} onClick={() => navigate('/settings')}>
                  Ayarlar
                </Button>
              </div>
            </Card>
          )}
        </div>
      </div>
    </div>,
  );
}
