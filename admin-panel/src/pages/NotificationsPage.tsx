import { useQuery } from '@tanstack/react-query';
import { AtSign, Bell, CalendarClock, FileText, History, MessageSquare, Pencil, Plus, Save, Send, Trash2, XCircle } from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';
import { Page } from '../components/Layout';
import appIcon from '../app_icon.png';
import {
  Alert,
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
  Pagination,
  Segmented,
  Select,
  Switch,
  Tabs,
  Textarea,
  cn,
  runAction,
  useDialogs,
} from '../components/ui';
import { formatDateTime, formatInt } from '../lib/format';
import { useInvalidate, useMeta, useTabParam } from '../lib/hooks';
import { APP_ROUTES, SEGMENTS, channelLabel, routeLabel, segmentLabel, type Tone } from '../lib/labels';
import { repo } from '../lib/repo';
import type { Channel, MessageLog, Segment, Template } from '../lib/types';

const TABS = ['compose', 'scheduled', 'history', 'templates'] as const;
type TabKey = (typeof TABS)[number];

const CHANNEL_ICON = { push: Bell, email: AtSign, sms: MessageSquare } as const;
const TITLE_MAX: Record<Channel, number> = { push: 65, email: 120, sms: 120 };
const BODY_MAX: Record<Channel, number> = { push: 240, email: 4000, sms: 600 };

export default function NotificationsPage() {
  const [tab, setTab] = useTabParam<TabKey>('compose', TABS);
  return (
    <Page title="Bildirim ve İletişim" subtitle="Push bildirimi, e-posta ve SMS: hedefli, anlık veya zamanlanmış gönderim">
      <div className="mb-5">
        <Tabs
          value={tab}
          onChange={setTab}
          tabs={[
            { key: 'compose', label: 'Yeni mesaj', icon: Send },
            { key: 'scheduled', label: 'Zamanlanmış', icon: CalendarClock },
            { key: 'history', label: 'Geçmiş', icon: History },
            { key: 'templates', label: 'Şablonlar', icon: FileText },
          ]}
        />
      </div>
      {tab === 'compose' && <ComposeTab onSent={(scheduled) => setTab(scheduled ? 'scheduled' : 'history')} />}
      {tab === 'scheduled' && <MessageList status="scheduled" />}
      {tab === 'history' && <MessageList />}
      {tab === 'templates' && <TemplatesTab />}
    </Page>
  );
}

// ---------------------------------------------------------------------------
// Yeni mesaj
// ---------------------------------------------------------------------------

const smsParts = (len: number) => (len === 0 ? 0 : Math.ceil(len / 155));
const segmentAudience = (s: Segment): 'customers' | 'merchants' | 'all' => (s === 'customers' ? 'customers' : s === 'all' ? 'all' : 'merchants');

function ComposeTab({ onSent }: { onSent: (scheduled: boolean) => void }) {
  const { activeDistricts, activeCategories, districtLabel } = useMeta();
  const invalidate = useInvalidate();
  const { confirm, prompt } = useDialogs();
  const [channel, setChannel] = useState<Channel>('push');
  const [segment, setSegment] = useState<Segment>('customers');
  const [district, setDistrict] = useState<string | null>(null);
  const [category, setCategory] = useState<string | null>(null);
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [route, setRoute] = useState<string | null>(null);
  const [schedule, setSchedule] = useState(false);
  const [scheduledAt, setScheduledAt] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const aud = useQuery({ queryKey: ['audience', district, category], queryFn: () => repo.audience(district, category) });
  const templates = useQuery({ queryKey: ['templates'], queryFn: repo.templates });

  const counts = aud.data;
  const configured = counts?.channels?.[channel] ?? false;
  const recipients = counts?.counts?.[segment]?.[channel] ?? 0;
  const unit = channel === 'push' ? 'cihaz' : 'kişi';
  const routes = useMemo(() => {
    const a = segmentAudience(segment);
    return APP_ROUTES.filter((r) => a === 'all' || r.audience === a);
  }, [segment]);

  useEffect(() => {
    if (route && !routes.some((r) => r.value === route)) setRoute(null);
  }, [routes, route]);

  const titleMax = TITLE_MAX[channel];
  const bodyMax = BODY_MAX[channel];
  const minSchedule = new Date(Date.now() + 2 * 60_000);

  const validate = () => {
    const e: Record<string, string> = {};
    if (title.trim().length < 2) e.title = 'Başlık girin';
    else if (title.trim().length > titleMax) e.title = `En fazla ${titleMax} karakter`;
    if (body.trim().length < 2) e.body = 'Mesaj girin';
    else if (body.trim().length > bodyMax) e.body = `En fazla ${bodyMax} karakter`;
    if (schedule) {
      if (!scheduledAt) e.scheduledAt = 'Gönderim zamanını seçin';
      else if (new Date(scheduledAt) < minSchedule) e.scheduledAt = 'En az 2 dakika sonrası olmalı';
    }
    setErrors(e);
    return Object.keys(e).length === 0;
  };

  const send = async () => {
    if (!validate()) return;
    const where = [district ? districtLabel(district) : null, category ? activeCategories.find((c) => c.key === category)?.label : null].filter(Boolean).join(', ');
    const ok = await confirm({
      title: schedule ? 'Mesaj zamanlansın mı?' : 'Mesaj gönderilsin mi?',
      message: (
        <>
          <b>{channelLabel(channel)}</b> · "{title.trim()}" mesajı <b>{segmentLabel(segment)}</b>
          {where ? ` (${where})` : ''} grubuna {schedule && scheduledAt ? <b>{formatDateTime(scheduledAt)}</b> : 'hemen'} gönderilecek.
          {!schedule && (
            <>
              {' '}
              Şu an <b>{formatInt(recipients)}</b> {unit} var. Bu işlem geri alınamaz.
            </>
          )}
        </>
      ),
      confirmLabel: schedule ? 'Zamanla' : 'Gönder',
    });
    if (!ok) return;
    setBusy(true);
    try {
      const r = await repo.sendMessage({
        channel,
        title: title.trim(),
        body: body.trim(),
        audience: segment,
        district,
        category,
        route: channel === 'push' ? route : null,
        scheduledAt: schedule ? scheduledAt : null,
      });
      await runAction(
        async () => undefined,
        r.scheduled ? `Mesaj zamanlandı: ${formatDateTime(r.scheduledAt)}` : `Gönderildi: ${formatInt(r.successCount ?? 0)} / ${formatInt(r.targetCount ?? 0)} alıcı${r.failureCount ? ` · ulaşılamayan: ${r.failureCount}` : ''}`,
      );
      setTitle('');
      setBody('');
      setSchedule(false);
      setScheduledAt(null);
      invalidate('messages', 'dashboard', 'audience');
      onSent(!!r.scheduled);
    } catch (e) {
      setErrors((e as { fields?: Record<string, string> }).fields ?? {});
      await runAction(() => Promise.reject(e));
    } finally {
      setBusy(false);
    }
  };

  const saveTemplate = async () => {
    if (title.trim().length < 2 || body.trim().length < 2) {
      validate();
      return;
    }
    const name = await prompt({ title: 'Şablon olarak kaydet', label: 'Şablon adı', minLength: 2, confirmLabel: 'Kaydet' });
    if (!name) return;
    if (await runAction(() => repo.saveTemplate(null, { name, channel, title: title.trim(), body: body.trim(), route: channel === 'push' ? route : null }), 'Şablon kaydedildi')) {
      invalidate('templates');
    }
  };

  const channelTemplates = (templates.data ?? []).filter((t) => t.channel === channel);

  return (
    <div className="grid gap-5 xl:grid-cols-[1fr_380px]">
      <div className="space-y-5">
        <Card title="Kanal">
          <Segmented
            value={channel}
            onChange={(c) => {
              setChannel(c);
              setErrors({});
            }}
            options={(['push', 'email', 'sms'] as Channel[]).map((c) => ({ value: c, label: channelLabel(c), icon: CHANNEL_ICON[c] }))}
          />
          {counts && !configured && (
            <div className="mt-3">
              <Alert tone="amber">
                <b>{channelLabel(channel)} gönderimi ayarlı değil.</b> {counts.problems?.[channel] ?? ''}
              </Alert>
            </div>
          )}
          {channel !== 'push' && (
            <div className="mt-3">
              <Alert tone="blue">
                Ticari elektronik ileti (reklam, kampanya duyurusu) için alıcıların İYS onayı gerekir. E-posta ve SMS kanallarını bilgilendirme amaçlı (abonelik hatırlatma vb.) kullanın.
              </Alert>
            </div>
          )}
        </Card>

        <Card title="Kime gönderilsin?" subtitle={channel === 'push' ? 'Sayılar kayıtlı müşteri değil, uygulamanın kurulu olduğu cihaz sayısıdır. Misafirler ve bildirim iznini kapatanlar da dahildir; izni kapalı telefonda bildirim görünmez' : 'Sayılar bu kanaldan ulaşılabilen kayıtlı hesap sayısıdır'}>
          <div className="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
            {SEGMENTS.map((s) => {
              const n = counts?.counts?.[s.key]?.[channel];
              const active = s.key === segment;
              return (
                <button
                  key={s.key}
                  type="button"
                  onClick={() => setSegment(s.key)}
                  className={cn(
                    'rounded-xl border px-3.5 py-3 text-left transition',
                    active ? 'border-brand-500 bg-brand-50 ring-1 ring-brand-500' : 'border-gray-200 hover:border-gray-300 hover:bg-gray-50',
                  )}
                >
                  <div className="text-[13px] font-semibold text-gray-800">{s.label}</div>
                  <div className="mt-0.5 text-lg font-extrabold text-gray-900">{aud.isLoading ? '…' : `${formatInt(n ?? 0)} ${unit}`}</div>
                </button>
              );
            })}
          </div>
          <div className="mt-4 grid gap-4 sm:grid-cols-2">
            <Field label="İlçe" hint={channel === 'push' ? 'Müşteride uygulamada seçtiği ilçe, esnafta işletmesinin ilçesi' : "E-posta/SMS'te ilçe filtresi yalnız esnaflar için geçerli"}>
              <Select value={district ?? ''} onChange={(e) => setDistrict(e.target.value || null)}>
                <option value="">Tüm ilçeler</option>
                {activeDistricts.map((d) => (
                  <option key={d.key} value={d.key}>
                    {d.label}
                  </option>
                ))}
              </Select>
            </Field>
            <Field label="Kategori" hint={channel === 'push' ? 'Müşteride seçtiği kategori, esnafta işletme kategorisi' : "E-posta/SMS'te kategori filtresi yalnız esnaflar için geçerli"}>
              <Select value={category ?? ''} onChange={(e) => setCategory(e.target.value || null)}>
                <option value="">Tüm kategoriler</option>
                {activeCategories.map((c) => (
                  <option key={c.key} value={c.key}>
                    {c.label}
                  </option>
                ))}
              </Select>
            </Field>
          </div>
          {aud.error && (
            <div className="mt-3">
              <Alert tone="red">Hedef kitle sayıları alınamadı. Bildirim fonksiyonu yüklü mü?</Alert>
            </div>
          )}
        </Card>

        <Card
          title="İçerik"
          actions={
            channelTemplates.length > 0 ? (
              <Select
                value=""
                className="w-52"
                onChange={(e) => {
                  const t = channelTemplates.find((x) => x.id === e.target.value);
                  if (t) {
                    setTitle(t.title);
                    setBody(t.body);
                    setRoute(t.route);
                  }
                }}
              >
                <option value="">Şablondan doldur…</option>
                {channelTemplates.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.name}
                  </option>
                ))}
              </Select>
            ) : undefined
          }
        >
          <div className="space-y-4">
            <Field label={`${channel === 'email' ? 'Konu' : 'Başlık'} (${title.length}/${titleMax})`} error={errors.title} hint={channel === 'sms' ? 'SMS metnine eklenmez; geçmişte mesajı tanımak için kullanılır' : undefined}>
              <Input value={title} maxLength={titleMax} onChange={(e) => setTitle(e.target.value)} placeholder="ör. Hafta sonu indirimleri başladı!" />
            </Field>
            <Field
              label={`Mesaj (${body.length}/${bodyMax})${channel === 'sms' && body.length ? ` · ${smsParts(body.length)} SMS` : ''}`}
              error={errors.body}
            >
              <Textarea value={body} maxLength={bodyMax} rows={channel === 'email' ? 8 : 4} onChange={(e) => setBody(e.target.value)} />
            </Field>
            {channel === 'push' && (
              <Field label="Dokununca açılacak sayfa" error={errors.route}>
                <Select value={route ?? ''} onChange={(e) => setRoute(e.target.value || null)}>
                  <option value="">Uygulama ana sayfası</option>
                  {routes
                    .filter((r) => r.value !== '/')
                    .map((r) => (
                      <option key={r.value} value={r.value}>
                        {r.label}
                      </option>
                    ))}
                </Select>
              </Field>
            )}
            <div className="rounded-xl bg-gray-50 p-4">
              <Switch checked={schedule} onChange={setSchedule} label="İleri bir tarihe zamanla" description="Mesaj seçilen zamanda otomatik gönderilir (dakikalık kontrol)" />
              {schedule && (
                <div className="mt-3 max-w-sm">
                  <Field label="Gönderim zamanı" error={errors.scheduledAt}>
                    <DateTimeInput value={scheduledAt} onChange={setScheduledAt} />
                  </Field>
                </div>
              )}
            </div>
            <div className="flex flex-wrap gap-2">
              <Button
                variant="primary"
                icon={schedule ? CalendarClock : Send}
                loading={busy}
                disabled={!configured || (!schedule && recipients === 0)}
                onClick={send}
              >
                {schedule ? 'Zamanla' : `Gönder · ${formatInt(recipients)} ${unit}`}
              </Button>
              <Button icon={Save} onClick={saveTemplate}>
                Şablon olarak kaydet
              </Button>
            </div>
            {configured && !schedule && recipients === 0 && !aud.isLoading && (
              <p className="text-[13px] text-gray-500">Bu hedef kitlede bu kanaldan ulaşılabilecek alıcı yok.</p>
            )}
          </div>
        </Card>
      </div>

      <div className="xl:sticky xl:top-6 xl:self-start">
        <Card title="Önizleme">
          <Preview channel={channel} title={title} body={body} />
        </Card>
      </div>
    </div>
  );
}

function Preview({ channel, title, body }: { channel: Channel; title: string; body: string }) {
  if (channel === 'push') {
    return (
      <div className="rounded-[28px] bg-gradient-to-b from-gray-800 to-gray-900 p-4">
        <div className="mb-3 text-center text-xs font-semibold text-white/70">{new Date().toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit' })}</div>
        <div className="flex gap-3 rounded-2xl bg-white/90 p-3 backdrop-blur">
          <img src={appIcon} alt="" className="h-9 w-9 rounded-lg" />
          <div className="min-w-0 flex-1">
            <div className="flex text-[11px] text-gray-500">
              <span className="flex-1">Hatay Esnafım</span>
              <span>şimdi</span>
            </div>
            <div className={cn('text-[13.5px] font-bold', !title && 'text-gray-400')}>{title || 'Bildirim başlığı'}</div>
            <div className={cn('line-clamp-4 text-[13px]', !body && 'text-gray-400')}>{body || 'Bildirim mesajı burada görünecek'}</div>
          </div>
        </div>
      </div>
    );
  }
  if (channel === 'email') {
    return (
      <div className="rounded-xl bg-gray-100 p-3">
        <div className="mb-2 text-xs text-gray-500">
          <b>Konu:</b> {title || '—'}
        </div>
        <div className="rounded-xl border border-gray-200 bg-white p-5">
          <div className="text-[11px] font-bold tracking-wide text-brand-600">HATAY ESNAFIM</div>
          <div className="mt-2 text-lg font-extrabold">{title || 'E-posta başlığı'}</div>
          <p className="mt-3 text-sm">Merhaba Ad Soyad,</p>
          <p className="mt-2 whitespace-pre-line text-sm leading-relaxed text-gray-700">{body || 'E-posta metni burada görünecek.'}</p>
        </div>
        <p className="mt-2 text-center text-[11px] text-gray-400">Her alıcıya adıyla ayrı e-posta gönderilir</p>
      </div>
    );
  }
  return (
    <div className="rounded-xl bg-gray-100 p-4">
      <div className="mb-2 text-center text-xs font-semibold text-gray-500">Kayıtlı SMS başlığı</div>
      <div className="max-w-[85%] whitespace-pre-line rounded-2xl rounded-bl-sm bg-white px-4 py-2.5 text-sm shadow-sm">{body || 'SMS metni burada görünecek.'}</div>
      <p className="mt-2 text-[11px] text-gray-500">{body.length} karakter · yaklaşık {smsParts(body.length)} SMS</p>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Zamanlanmış / geçmiş
// ---------------------------------------------------------------------------

const STATUS: Record<MessageLog['status'], { label: string; tone: Tone }> = {
  scheduled: { label: 'Zamanlandı', tone: 'blue' },
  sending: { label: 'Gönderiliyor', tone: 'amber' },
  sent: { label: 'Gönderildi', tone: 'green' },
  failed: { label: 'Başarısız', tone: 'red' },
  cancelled: { label: 'İptal edildi', tone: 'gray' },
};

function MessageList({ status }: { status?: 'scheduled' }) {
  const [filter, setFilter] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const effective = status ?? filter;
  const q = useQuery({ queryKey: ['messages', effective, page], queryFn: () => repo.messages(effective, page) });
  const { districtLabel, categoryLabel } = useMeta();
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();

  return (
    <div className="space-y-4">
      {!status && (
        <Segmented
          value={filter}
          onChange={(v) => {
            setFilter(v);
            setPage(1);
          }}
          options={[
            { value: null, label: 'Tümü' },
            { value: 'sent', label: 'Gönderildi' },
            { value: 'failed', label: 'Başarısız' },
            { value: 'sending', label: 'Gönderiliyor' },
            { value: 'cancelled', label: 'İptal' },
          ]}
        />
      )}
      <Card padded={false}>
        {q.isLoading ? (
          <Loading />
        ) : q.error ? (
          <ErrorState error={q.error} onRetry={() => q.refetch()} />
        ) : !q.data?.items.length ? (
          <Empty
            icon={status ? CalendarClock : History}
            title={status ? 'Zamanlanmış mesaj yok' : 'Henüz mesaj gönderilmedi'}
            subtitle={status ? '"Yeni mesaj" sekmesinde "İleri bir tarihe zamanla" seçeneğini kullanın.' : 'Gönderdiğiniz mesajlar burada listelenir.'}
          />
        ) : (
          <div className="divide-y divide-gray-100">
            {q.data.items.map((m) => {
              const I = CHANNEL_ICON[m.channel] ?? Bell;
              const st = STATUS[m.status] ?? { label: m.status, tone: 'gray' as Tone };
              return (
                <div key={m.id} className="flex flex-wrap items-start gap-4 px-5 py-4">
                  <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-gray-100 text-gray-500">
                    <I size={18} />
                  </span>
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-semibold text-gray-900">{m.title}</span>
                      <Badge tone={st.tone}>{st.label}</Badge>
                    </div>
                    <p className="mt-0.5 line-clamp-2 text-[13px] text-gray-600">{m.body}</p>
                    <div className="mt-1.5 flex flex-wrap gap-x-3 gap-y-1 text-xs text-gray-500">
                      <span>{channelLabel(m.channel)}</span>
                      <span>{segmentLabel(m.audience)}</span>
                      <span>{m.district ? districtLabel(m.district) : 'Tüm ilçeler'}</span>
                      {m.category && <span>{categoryLabel(m.category)}</span>}
                      {m.route && <span>→ {routeLabel(m.route)}</span>}
                      {m.sentByName && <span>{m.sentByName}</span>}
                    </div>
                    {m.error && <p className="mt-1 text-xs font-medium text-red-600">{m.error}</p>}
                  </div>
                  <div className="flex flex-col items-end gap-1 text-right">
                    {m.status === 'scheduled' ? (
                      <>
                        <span className="text-sm font-bold">{formatDateTime(m.scheduledAt)}</span>
                        <Button
                          size="sm"
                          variant="ghost"
                          icon={XCircle}
                          className="text-red-600"
                          onClick={async () => {
                            if (await confirm({ title: 'Zamanlanmış mesaj iptal edilsin mi?', message: `"${m.title}" gönderilmeyecek.`, confirmLabel: 'İptal et', danger: true })) {
                              if (await runAction(() => repo.cancelScheduled(m.id), 'Mesaj iptal edildi')) invalidate('messages', 'dashboard');
                            }
                          }}
                        >
                          İptal et
                        </Button>
                      </>
                    ) : (
                      <>
                        {(m.status === 'sent' || m.status === 'failed') && (
                          <Badge tone={m.failureCount === 0 && m.successCount > 0 ? 'green' : m.successCount > 0 ? 'amber' : 'red'}>
                            {formatInt(m.successCount)}/{formatInt(m.targetCount)} ulaştı
                          </Badge>
                        )}
                        <span className="text-xs text-gray-500">{formatDateTime(m.sentAt ?? m.createdAt)}</span>
                        {m.scheduledAt && <span className="text-[11px] text-gray-400">Planlanan: {formatDateTime(m.scheduledAt)}</span>}
                      </>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}
        {q.data && q.data.items.length > 0 && (
          <div className="px-5 pb-3">
            <Pagination page={q.data.page} total={q.data.total} hasMore={q.data.hasMore} onPage={setPage} />
          </div>
        )}
      </Card>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Şablonlar
// ---------------------------------------------------------------------------

function TemplatesTab() {
  const q = useQuery({ queryKey: ['templates'], queryFn: repo.templates });
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const [editing, setEditing] = useState<Template | 'new' | null>(null);

  if (q.isLoading) return <Loading />;
  if (q.error) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;
  const list = q.data ?? [];

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <p className="flex-1 text-sm text-gray-500">Sık gönderilen mesajlar için hazır metinler. "Yeni mesaj" sekmesinde şablondan doldurabilirsiniz.</p>
        <Button variant="primary" icon={Plus} onClick={() => setEditing('new')}>
          Şablon ekle
        </Button>
      </div>
      {list.length === 0 ? (
        <Card>
          <Empty icon={FileText} title="Şablon yok" />
        </Card>
      ) : (
        <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
          {list.map((t) => {
            const I = CHANNEL_ICON[t.channel] ?? Bell;
            return (
              <div key={t.id} className="flex flex-col rounded-xl border border-gray-200 bg-white p-4 shadow-card">
                <div className="flex items-center gap-2">
                  <I size={16} className="text-gray-400" />
                  <span className="flex-1 truncate font-semibold text-gray-900">{t.name}</span>
                  <Badge>{channelLabel(t.channel)}</Badge>
                </div>
                <div className="mt-3 text-sm font-semibold text-gray-800">{t.title}</div>
                <p className="mt-1 line-clamp-3 flex-1 text-[13px] text-gray-600">{t.body}</p>
                {t.route && <div className="mt-2 text-xs text-gray-500">→ {routeLabel(t.route)}</div>}
                <div className="mt-3 flex justify-end gap-1 border-t border-gray-100 pt-2">
                  <IconButton icon={Pencil} title="Düzenle" onClick={() => setEditing(t)} />
                  <IconButton
                    icon={Trash2}
                    tone="danger"
                    title="Sil"
                    onClick={async () => {
                      if (await confirm({ title: 'Şablon silinsin mi?', message: t.name, confirmLabel: 'Sil', danger: true })) {
                        if (await runAction(() => repo.deleteTemplate(t.id), 'Şablon silindi')) invalidate('templates');
                      }
                    }}
                  />
                </div>
              </div>
            );
          })}
        </div>
      )}
      {editing && (
        <TemplateModal
          item={editing === 'new' ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            invalidate('templates');
          }}
        />
      )}
    </>
  );
}

function TemplateModal({ item, onClose, onSaved }: { item: Template | null; onClose: () => void; onSaved: () => void }) {
  const [name, setName] = useState(item?.name ?? '');
  const [channel, setChannel] = useState<Channel>(item?.channel ?? 'push');
  const [title, setTitle] = useState(item?.title ?? '');
  const [body, setBody] = useState(item?.body ?? '');
  const [route, setRoute] = useState<string | null>(item?.route ?? null);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const save = async () => {
    const e: Record<string, string> = {};
    if (name.trim().length < 2) e.name = 'Şablon adı girin';
    if (title.trim().length < 2) e.title = 'Başlık girin';
    if (body.trim().length < 2) e.body = 'Mesaj girin';
    if (Object.keys(e).length) return setErrors(e);
    setBusy(true);
    try {
      await repo.saveTemplate(item?.id ?? null, { name: name.trim(), channel, title: title.trim(), body: body.trim(), route: channel === 'push' ? route : null });
      await runAction(async () => undefined, 'Şablon kaydedildi');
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
      title={item ? 'Şablonu düzenle' : 'Yeni şablon'}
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
        <Field label="Şablon adı" error={errors.name}>
          <Input value={name} maxLength={60} onChange={(e) => setName(e.target.value)} />
        </Field>
        <Field label="Kanal">
          <Segmented value={channel} onChange={setChannel} options={(['push', 'email', 'sms'] as Channel[]).map((c) => ({ value: c, label: channelLabel(c), icon: CHANNEL_ICON[c] }))} />
        </Field>
        <Field label={`Başlık (${title.length}/${TITLE_MAX[channel]})`} error={errors.title}>
          <Input value={title} maxLength={TITLE_MAX[channel]} onChange={(e) => setTitle(e.target.value)} />
        </Field>
        <Field label={`Mesaj (${body.length}/${BODY_MAX[channel]})`} error={errors.body}>
          <Textarea value={body} maxLength={BODY_MAX[channel]} rows={5} onChange={(e) => setBody(e.target.value)} />
        </Field>
        {channel === 'push' && (
          <Field label="Dokununca açılacak sayfa">
            <Select value={route ?? ''} onChange={(e) => setRoute(e.target.value || null)}>
              <option value="">Uygulama ana sayfası</option>
              {APP_ROUTES.filter((r) => r.value !== '/').map((r) => (
                <option key={r.value} value={r.value}>
                  {r.label}
                </option>
              ))}
            </Select>
          </Field>
        )}
      </div>
    </Modal>
  );
}
