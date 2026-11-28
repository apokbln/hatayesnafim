import { useEffect, useState } from 'react';
import { Button, Field, Input, Modal, Segmented, Select, Textarea } from '../components/ui';
import { ApiError, errorMessage } from '../lib/api';
import { formatDate, parsePrice } from '../lib/format';
import { useMeta } from '../lib/hooks';
import type { ManagedShop, Subscription } from '../lib/types';
import { toast } from 'sonner';

const mobileRe = /^(\+90|0)?5\d{9}$/;
const anyPhoneRe = /^(\+90|0)?[2-5]\d{9}$/;
const strip = (v: string) => v.replace(/[\s()-]/g, '');

/**
 * Yeni esnaf (shop yok) veya işletme bilgilerini düzenleme.
 * onSubmit gövdesi: yeni → { owner, shop, trialDays }; düzenleme → { name, category, ... } (boş alan = sil)
 */
export function ShopFormModal({
  open,
  shop,
  onClose,
  onSubmit,
}: {
  open: boolean;
  shop?: ManagedShop | null;
  onClose: () => void;
  onSubmit: (body: Record<string, unknown>) => Promise<void>;
}) {
  const meta = useMeta();
  const isNew = !shop;
  const blank = () => ({
    ownerName: '',
    ownerEmail: '',
    ownerPhone: '',
    name: shop?.name ?? '',
    category: shop?.category ?? '',
    district: shop?.district ?? '',
    neighborhood: shop?.neighborhood ?? '',
    address: shop?.address ?? '',
    phone: shop?.phone ?? '',
    whatsapp: shop?.whatsapp ?? '',
    description: shop?.description ?? '',
    trialDays: String(meta.trialDays),
  });
  const [f, setF] = useState(blank);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (open) {
      setF(blank());
      setErrors({});
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, shop?.id]);

  const set = (k: keyof ReturnType<typeof blank>) => (e: { target: { value: string } }) => setF((x) => ({ ...x, [k]: e.target.value }));
  const opt = (v: string) => (v.trim() ? v.trim() : null);

  const submit = async () => {
    const err: Record<string, string> = {};
    if (isNew) {
      if (f.ownerName.trim().length < 2) err['owner.name'] = 'Ad soyad en az 2 karakter olmalı';
      if (!/^\S+@\S+\.\S+$/.test(f.ownerEmail.trim())) err['owner.email'] = 'Geçerli bir e-posta girin';
      if (f.ownerPhone.trim() && !mobileRe.test(strip(f.ownerPhone))) err['owner.phone'] = 'Geçerli bir cep telefonu girin (05XX XXX XX XX)';
    }
    if (f.name.trim().length < 2) err.name = 'İşletme adı en az 2 karakter olmalı';
    if (!f.category) err.category = 'Kategori seçin';
    if (!f.district) err.district = 'İlçe seçin';
    if (f.address.trim().length < 10) err.address = 'Açık adres en az 10 karakter olmalı';
    if (!anyPhoneRe.test(strip(f.phone))) err.phone = 'Geçerli bir telefon numarası girin';
    if (f.whatsapp.trim() && !anyPhoneRe.test(strip(f.whatsapp))) err.whatsapp = 'Geçerli bir telefon numarası girin';
    setErrors(err);
    if (Object.keys(err).length) return;

    const shopBody: Record<string, unknown> = {
      name: f.name.trim(),
      category: f.category,
      district: f.district,
      address: f.address.trim(),
      phone: f.phone.trim(),
    };
    let body: Record<string, unknown>;
    if (isNew) {
      for (const k of ['neighborhood', 'whatsapp', 'description'] as const) if (opt(f[k])) shopBody[k] = opt(f[k]);
      body = {
        owner: { name: f.ownerName.trim(), email: f.ownerEmail.trim(), ...(opt(f.ownerPhone) ? { phone: opt(f.ownerPhone) } : {}) },
        shop: shopBody,
        trialDays: Math.max(0, Math.min(90, Number(f.trialDays) || 0)),
      };
    } else {
      body = { ...shopBody, neighborhood: opt(f.neighborhood), whatsapp: opt(f.whatsapp), description: opt(f.description) };
    }
    setBusy(true);
    try {
      await onSubmit(body);
    } catch (e) {
      if (e instanceof ApiError && Object.keys(e.fields).length) {
        // Sunucu alanları "shop.name" biçiminde gelebilir
        const mapped: Record<string, string> = {};
        for (const [k, v] of Object.entries(e.fields)) mapped[k.replace(/^shop\./, '')] = v;
        setErrors(mapped);
      }
      toast.error(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title={isNew ? 'Yeni esnaf ekle' : 'İşletme bilgilerini düzenle'}
      size="lg"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" loading={busy} onClick={submit}>
            {isNew ? 'Esnafı oluştur' : 'Kaydet'}
          </Button>
        </>
      }
    >
      <div className="space-y-5">
        {isNew && (
          <section>
            <h3 className="mb-3 text-sm font-bold text-gray-900">Hesap sahibi</h3>
            <div className="grid gap-4 sm:grid-cols-2">
              <Field label="Ad Soyad" error={errors['owner.name']}>
                <Input value={f.ownerName} onChange={set('ownerName')} />
              </Field>
              <Field label="E-posta (giriş için)" error={errors['owner.email']}>
                <Input type="email" value={f.ownerEmail} onChange={set('ownerEmail')} />
              </Field>
              <Field label="Cep telefonu (isteğe bağlı)" error={errors['owner.phone']}>
                <Input value={f.ownerPhone} onChange={set('ownerPhone')} placeholder="05XX XXX XX XX" />
              </Field>
              <Field label="Ücretsiz deneme süresi (gün)" hint="0 = deneme yok">
                <Input type="number" min={0} max={90} value={f.trialDays} onChange={set('trialDays')} />
              </Field>
            </div>
          </section>
        )}
        <section>
          {isNew && <h3 className="mb-3 text-sm font-bold text-gray-900">İşletme</h3>}
          <div className="grid gap-4 sm:grid-cols-2">
            <Field label="İşletme adı" error={errors.name} className="sm:col-span-2">
              <Input value={f.name} onChange={set('name')} />
            </Field>
            <Field label="Kategori" error={errors.category}>
              <Select value={f.category} onChange={set('category')}>
                <option value="">Seçin…</option>
                {meta.activeCategories.map((c) => (
                  <option key={c.key} value={c.key}>
                    {c.label}
                  </option>
                ))}
              </Select>
            </Field>
            <Field label="İlçe" error={errors.district}>
              <Select value={f.district} onChange={set('district')}>
                <option value="">Seçin…</option>
                {meta.activeDistricts.map((d) => (
                  <option key={d.key} value={d.key}>
                    {d.label}
                  </option>
                ))}
              </Select>
            </Field>
            <Field label="Mahalle (isteğe bağlı)" error={errors.neighborhood}>
              <Input value={f.neighborhood} onChange={set('neighborhood')} />
            </Field>
            <Field label="İşletme telefonu" error={errors.phone}>
              <Input value={f.phone} onChange={set('phone')} />
            </Field>
            <Field label="Açık adres" error={errors.address} className="sm:col-span-2">
              <Textarea rows={2} value={f.address} onChange={set('address')} />
            </Field>
            <Field label="WhatsApp (isteğe bağlı)" error={errors.whatsapp}>
              <Input value={f.whatsapp} onChange={set('whatsapp')} />
            </Field>
            <Field label="Kısa tanıtım (isteğe bağlı)" error={errors.description} hint={`${f.description.length}/500`}>
              <Textarea rows={2} maxLength={500} value={f.description} onChange={set('description')} />
            </Field>
          </div>
        </section>
        {isNew && <p className="text-xs text-gray-500">İşletme onaylı olarak açılır. Sistem geçici bir şifre üretir; esnaf ilk girişte kendi şifresini belirler.</p>}
      </div>
    </Modal>
  );
}

/** Abonelik: gün ekle veya bitiş tarihi belirle + alınan ödeme */
export function SubscriptionModal({
  open,
  current,
  defaultAmount,
  onClose,
  onSubmit,
}: {
  open: boolean;
  current: Subscription;
  defaultAmount: number;
  onClose: () => void;
  onSubmit: (o: { extendDays?: number; endsAt?: string; amount: number | null; note: string }) => Promise<void>;
}) {
  const [mode, setMode] = useState<'extend' | 'date'>('extend');
  const [days, setDays] = useState('30');
  const [date, setDate] = useState('');
  const [amount, setAmount] = useState(defaultAmount ? String(defaultAmount) : '');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (open) {
      setMode('extend');
      setDays('30');
      setDate('');
      setAmount(defaultAmount ? String(defaultAmount) : '');
      setNote('');
    }
  }, [open, defaultAmount]);

  const base = current.endsAt && new Date(current.endsAt) > new Date() ? new Date(current.endsAt) : new Date();
  const n = Number(days) || 0;
  const valid = mode === 'extend' ? n >= 1 && n <= 366 : !!date;

  const submit = async () => {
    setBusy(true);
    try {
      await onSubmit({
        ...(mode === 'extend' ? { extendDays: n } : { endsAt: new Date(`${date}T23:59`).toISOString() }),
        amount: parsePrice(amount),
        note: note.trim(),
      });
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title="Abonelik süresi"
      size="sm"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" disabled={!valid} loading={busy} onClick={submit}>
            Kaydet
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <p className="text-sm text-gray-500">
          Mevcut: {current.endsAt ? (current.isActive ? `${formatDate(current.endsAt)} · ${current.daysLeft} gün kaldı` : `Bitti: ${formatDate(current.endsAt)}`) : 'Abonelik yok'}
        </p>
        <Segmented
          value={mode}
          onChange={setMode}
          options={[
            { value: 'extend', label: 'Gün ekle' },
            { value: 'date', label: 'Tarih belirle' },
          ]}
        />
        {mode === 'extend' ? (
          <div>
            <Field label="Eklenecek gün">
              <Input type="number" min={1} max={366} value={days} onChange={(e) => setDays(e.target.value)} />
            </Field>
            <div className="mt-2 flex flex-wrap gap-2">
              {[30, 90, 180, 365].map((d) => (
                <button key={d} type="button" onClick={() => setDays(String(d))} className="rounded-full bg-gray-100 px-3 py-1 text-xs font-semibold hover:bg-gray-200">
                  {d} gün
                </button>
              ))}
            </div>
            {n > 0 && <p className="mt-2 text-sm font-semibold">Yeni bitiş: {formatDate(new Date(base.getTime() + n * 86400000))}</p>}
          </div>
        ) : (
          <Field label="Bitiş tarihi">
            <Input type="date" value={date} onChange={(e) => setDate(e.target.value)} />
          </Field>
        )}
        <Field label="Alınan ödeme (₺)" hint="Ücretsizse boş bırakın">
          <Input inputMode="decimal" value={amount} onChange={(e) => setAmount(e.target.value)} />
        </Field>
        <Field label="Not" hint="ör. Havale, Elden">
          <Input value={note} onChange={(e) => setNote(e.target.value)} maxLength={300} />
        </Field>
      </div>
    </Modal>
  );
}
