import { useQuery } from '@tanstack/react-query';
import { ArrowDown, ArrowUp, ChevronDown, FileText, Gavel, HelpCircle, Pencil, Plus, Trash2 } from 'lucide-react';
import { useState } from 'react';
import { Page } from '../components/Layout';
import { MarkdownLite } from '../components/MarkdownLite';
import {
  Alert,
  Badge,
  Button,
  Card,
  Checkbox,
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
import { formatDateTime } from '../lib/format';
import { useInvalidate, useTabParam } from '../lib/hooks';
import { audienceLabel } from '../lib/labels';
import { repo } from '../lib/repo';
import type { Audience, Faq, LegalDoc } from '../lib/types';

const TABS = ['legal', 'faq'] as const;
type TabKey = (typeof TABS)[number];

const CORE_KEYS = ['kvkk', 'gizlilik', 'kosullar', 'hesap-silme'];

export default function ContentPage() {
  const [tab, setTab] = useTabParam<TabKey>('legal', TABS);
  return (
    <Page title="Yasal Metinler ve SSS" subtitle="Mobil uygulamada gösterilen KVKK, gizlilik, kullanım koşulları ve sık sorulan sorular">
      <div className="mb-5">
        <Tabs
          value={tab}
          onChange={setTab}
          tabs={[
            { key: 'legal', label: 'Yasal metinler', icon: Gavel },
            { key: 'faq', label: 'Sık sorulan sorular', icon: HelpCircle },
          ]}
        />
      </div>
      {tab === 'legal' ? <LegalTab /> : <FaqTab />}
    </Page>
  );
}

// ---------------------------------------------------------------------------
// Yasal metinler
// ---------------------------------------------------------------------------

function LegalTab() {
  const q = useQuery({ queryKey: ['legal'], queryFn: repo.legal });
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const [editing, setEditing] = useState<LegalDoc | 'new' | null>(null);

  if (q.isLoading) return <Loading />;
  if (q.error) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;
  const data = q.data!;
  const pct = data.totalUsers ? Math.round((data.acceptedCurrent / data.totalUsers) * 100) : 0;

  return (
    <div className="space-y-5">
      <Card>
        <div className="flex flex-wrap items-center gap-6">
          <div>
            <div className="text-[12.5px] text-gray-500">Geçerli Kullanım Koşulları sürümü</div>
            <div className="mt-0.5 font-mono text-lg font-bold text-gray-900">{data.legalVersion || '—'}</div>
          </div>
          <div className="min-w-[220px] flex-1">
            <div className="flex items-center justify-between text-[13px]">
              <span className="text-gray-500">Güncel sürümü onaylayan kullanıcı</span>
              <span className="font-bold">
                {data.acceptedCurrent.toLocaleString('tr-TR')} / {data.totalUsers.toLocaleString('tr-TR')} (%{pct})
              </span>
            </div>
            <div className="mt-2 h-2.5 overflow-hidden rounded-full bg-gray-100">
              <div className="h-full rounded-full bg-emerald-500" style={{ width: `${pct}%` }} />
            </div>
          </div>
          <Button variant="primary" icon={Plus} onClick={() => setEditing('new')}>
            Yeni metin
          </Button>
        </div>
        <p className="mt-3 text-[12.5px] text-gray-500">
          Onaylamamış kullanıcılardan bir sonraki girişlerinde güncel koşulları onaylamaları istenir. Metni olan belgeler uygulama içinde, metni boş olanlar web sayfasında açılır.
        </p>
      </Card>

      {data.docs.length === 0 ? (
        <Card>
          <Empty icon={FileText} title="Yasal metin yok" />
        </Card>
      ) : (
        <Card padded={false}>
          <div className="divide-y divide-gray-100">
            {data.docs.map((d) => (
              <div key={d.key} className="flex flex-wrap items-center gap-4 px-5 py-4">
                <span className="flex h-10 w-10 items-center justify-center rounded-lg bg-gray-100 text-gray-500">
                  <FileText size={19} />
                </span>
                <div className="min-w-0 flex-1">
                  <div className="font-semibold text-gray-900">{d.title}</div>
                  <div className="text-[12.5px] text-gray-500">
                    <span className="font-mono">{d.key}</span> · Sürüm {d.version ?? '—'} · {formatDateTime(d.updatedAt)}
                    {d.updatedByName ? ` · ${d.updatedByName}` : ''}
                  </div>
                </div>
                {d.body?.trim() ? <Badge tone="green">Uygulama içinde</Badge> : <Badge tone="amber">Web sayfası</Badge>}
                {CORE_KEYS.includes(d.key) && <Badge>Zorunlu</Badge>}
                <div className="flex gap-1">
                  <Button size="sm" icon={Pencil} onClick={() => setEditing(d)}>
                    Düzenle
                  </Button>
                  {!CORE_KEYS.includes(d.key) && (
                    <IconButton
                      icon={Trash2}
                      tone="danger"
                      title="Sil"
                      onClick={async () => {
                        if (await confirm({ title: 'Metin silinsin mi?', message: `"${d.title}" kalıcı olarak silinecek.`, confirmLabel: 'Sil', danger: true })) {
                          if (await runAction(() => repo.deleteLegal(d.key), 'Metin silindi')) invalidate('legal');
                        }
                      }}
                    />
                  )}
                </div>
              </div>
            ))}
          </div>
        </Card>
      )}

      {editing && (
        <LegalEditor
          doc={editing === 'new' ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            invalidate('legal', 'dashboard');
          }}
        />
      )}
    </div>
  );
}

function LegalEditor({ doc, onClose, onSaved }: { doc: LegalDoc | null; onClose: () => void; onSaved: () => void }) {
  const { confirm } = useDialogs();
  const [key, setKey] = useState(doc?.key ?? '');
  const [title, setTitle] = useState(doc?.title ?? '');
  const [body, setBody] = useState(doc?.body ?? '');
  const [reaccept, setReaccept] = useState(false);
  const [view, setView] = useState<'edit' | 'preview'>('edit');
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const save = async () => {
    const e: Record<string, string> = {};
    if (!doc && !/^[a-z0-9-]{2,40}$/.test(key)) e.key = 'Yalnızca küçük harf, rakam ve tire (2-40 karakter)';
    if (title.trim().length < 2) e.title = 'Başlık girin';
    if (Object.keys(e).length) return setErrors(e);
    if (reaccept) {
      const ok = await confirm({
        title: 'Yeni sürüm yayınlansın mı?',
        message: 'Kullanım Koşulları sürümü yükseltilecek ve tüm kullanıcılardan bir sonraki girişlerinde koşulları yeniden onaylamaları istenecek.',
        confirmLabel: 'Yayınla',
      });
      if (!ok) return;
    }
    setBusy(true);
    setErrors({});
    const ok = await runAction(
      () => repo.saveLegal(doc?.key ?? key, title.trim(), body, reaccept),
      reaccept ? 'Yeni sürüm yayınlandı' : 'Metin kaydedildi',
    );
    setBusy(false);
    if (ok) onSaved();
  };

  const editor = (
    <Textarea
      value={body}
      onChange={(e) => setBody(e.target.value)}
      className="h-full min-h-[360px] resize-none font-mono text-[13px] leading-relaxed"
      placeholder={'## Başlık\n\nParagraf metni...\n\n- madde\n- madde'}
    />
  );
  const preview = (
    <div className="h-full min-h-[360px] overflow-y-auto rounded-lg bg-white p-5 ring-1 ring-inset ring-gray-200">
      {body.trim() ? <MarkdownLite text={body} /> : <p className="text-sm text-gray-400">Önizleme burada görünecek. Metin boş kalırsa uygulama web sayfasını açar.</p>}
    </div>
  );

  return (
    <Modal
      open
      onClose={onClose}
      title={doc ? `Düzenle: ${doc.title}` : 'Yeni yasal metin'}
      size="full"
      footer={
        <>
          <div className="mr-auto">
            <Checkbox checked={reaccept} onChange={setReaccept} label={<span className="font-semibold">Kullanıcılardan yeniden onay iste (yeni sürüm)</span>} />
          </div>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" loading={busy} onClick={save}>
            {reaccept ? 'Yeni sürüm olarak yayınla' : 'Kaydet'}
          </Button>
        </>
      }
    >
      <div className="flex h-full flex-col gap-4">
        <div className="grid gap-4 sm:grid-cols-[220px_1fr]">
          <Field label="Anahtar" error={errors.key} hint={doc ? undefined : 'ör. cerez-politikasi'}>
            <Input value={key} disabled={!!doc} onChange={(e) => setKey(e.target.value.toLowerCase())} className="font-mono" />
          </Field>
          <Field label="Başlık" error={errors.title}>
            <Input value={title} maxLength={80} onChange={(e) => setTitle(e.target.value)} />
          </Field>
        </div>
        <p className="text-xs text-gray-500">
          Biçim: <code>## Başlık</code> · <code>### Alt başlık</code> · <code>- madde</code> · <code>1. numaralı</code> · <code>&gt; kutu</code> ·{' '}
          <code>| a | b |</code> tablo (ilk satır başlık) · <code>**kalın**</code> · boş satır = yeni paragraf
        </p>
        <div className="lg:hidden">
          <Segmented
            value={view}
            onChange={setView}
            options={[
              { value: 'edit', label: 'Düzenle' },
              { value: 'preview', label: 'Önizleme' },
            ]}
          />
        </div>
        <div className="grid flex-1 gap-4 lg:grid-cols-2">
          <div className={cn(view === 'preview' && 'hidden lg:block')}>{editor}</div>
          <div className={cn(view === 'edit' && 'hidden lg:block')}>{preview}</div>
        </div>
        {reaccept && <Alert tone="amber">Kaydettiğinizde tüm kullanıcılardan güncel koşulları yeniden onaylamaları istenecek.</Alert>}
      </div>
    </Modal>
  );
}

// ---------------------------------------------------------------------------
// SSS
// ---------------------------------------------------------------------------

function FaqTab() {
  const q = useQuery({ queryKey: ['faqs'], queryFn: repo.faqs });
  const invalidate = useInvalidate();
  const { confirm } = useDialogs();
  const [editing, setEditing] = useState<Faq | 'new' | null>(null);
  const [open, setOpen] = useState<string | null>(null);

  if (q.isLoading) return <Loading />;
  if (q.error) return <ErrorState error={q.error} onRetry={() => q.refetch()} />;
  const list = q.data ?? [];

  const reorder = (i: number, dir: -1 | 1) => {
    const ids = list.map((f) => f.id);
    const j = i + dir;
    if (j < 0 || j >= ids.length) return;
    [ids[i], ids[j]] = [ids[j], ids[i]];
    void runAction(() => repo.reorder('faqs', ids)).then((ok) => ok && invalidate('faqs'));
  };

  return (
    <>
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <p className="flex-1 text-sm text-gray-500">Hesabım ve esnaf panelindeki "Sık sorulan sorular" sayfası.</p>
        <Button variant="primary" icon={Plus} onClick={() => setEditing('new')}>
          Soru ekle
        </Button>
      </div>
      {list.length === 0 ? (
        <Card>
          <Empty icon={HelpCircle} title="Henüz soru yok" />
        </Card>
      ) : (
        <Card padded={false}>
          <div className="divide-y divide-gray-100">
            {list.map((f, i) => (
              <div key={f.id} className="px-5 py-3.5">
                <div className="flex flex-wrap items-center gap-3">
                  <button type="button" onClick={() => setOpen(open === f.id ? null : f.id)} className="flex min-w-0 flex-1 items-center gap-2 text-left">
                    <ChevronDown size={17} className={cn('shrink-0 text-gray-400 transition', open === f.id && 'rotate-180')} />
                    <span className={cn('truncate font-semibold', f.isActive ? 'text-gray-900' : 'text-gray-400')}>{f.question}</span>
                  </button>
                  <Badge>{audienceLabel(f.audience)}</Badge>
                  {!f.isActive && <Badge tone="gray">Pasif</Badge>}
                  <div className="flex gap-0.5">
                    <IconButton icon={ArrowUp} title="Yukarı" disabled={i === 0} onClick={() => reorder(i, -1)} />
                    <IconButton icon={ArrowDown} title="Aşağı" disabled={i === list.length - 1} onClick={() => reorder(i, 1)} />
                    <IconButton icon={Pencil} title="Düzenle" onClick={() => setEditing(f)} />
                    <IconButton
                      icon={Trash2}
                      tone="danger"
                      title="Sil"
                      onClick={async () => {
                        if (await confirm({ title: 'Soru silinsin mi?', message: f.question, confirmLabel: 'Sil', danger: true })) {
                          if (await runAction(() => repo.deleteFaq(f.id), 'Soru silindi')) invalidate('faqs');
                        }
                      }}
                    />
                  </div>
                </div>
                {open === f.id && <p className="mt-2 whitespace-pre-line pl-7 text-sm text-gray-600">{f.answer}</p>}
              </div>
            ))}
          </div>
        </Card>
      )}
      {editing && (
        <FaqModal
          item={editing === 'new' ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            invalidate('faqs');
          }}
        />
      )}
    </>
  );
}

function FaqModal({ item, onClose, onSaved }: { item: Faq | null; onClose: () => void; onSaved: () => void }) {
  const [question, setQuestion] = useState(item?.question ?? '');
  const [answer, setAnswer] = useState(item?.answer ?? '');
  const [audience, setAudience] = useState<Audience>(item?.audience ?? 'all');
  const [isActive, setIsActive] = useState(item?.isActive ?? true);
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const save = async () => {
    const e: Record<string, string> = {};
    if (question.trim().length < 5) e.question = 'Soru en az 5 karakter olmalı';
    if (answer.trim().length < 2) e.answer = 'Cevap girin';
    if (Object.keys(e).length) return setErrors(e);
    setBusy(true);
    const ok = await runAction(
      () => repo.saveFaq(item?.id ?? null, { question: question.trim(), answer: answer.trim(), audience, isActive }),
      'Soru kaydedildi',
    );
    setBusy(false);
    if (ok) onSaved();
  };

  return (
    <Modal
      open
      onClose={onClose}
      title={item ? 'Soruyu düzenle' : 'Yeni soru'}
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
        <Field label="Soru" error={errors.question}>
          <Input value={question} maxLength={200} onChange={(e) => setQuestion(e.target.value)} />
        </Field>
        <Field label={`Cevap (${answer.length}/3000)`} error={errors.answer}>
          <Textarea value={answer} maxLength={3000} rows={6} onChange={(e) => setAnswer(e.target.value)} />
        </Field>
        <Field label="Kime gösterilsin?">
          <Select value={audience} onChange={(e) => setAudience(e.target.value as Audience)}>
            <option value="all">Herkes</option>
            <option value="customers">Müşteriler</option>
            <option value="merchants">Esnaflar</option>
          </Select>
        </Field>
        <Switch checked={isActive} onChange={setIsActive} label="Aktif" />
      </div>
    </Modal>
  );
}
