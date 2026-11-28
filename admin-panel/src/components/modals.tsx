import { Copy, KeyRound, MessageCircle, Star } from 'lucide-react';
import { useState } from 'react';
import { toast } from 'sonner';
import type { Campaign } from '../lib/types';
import { Button, DateTimeInput, Field, Input, Modal, Segmented } from './ui';

/** Geçici şifreyi bir kez gösterir; kopyalama ve WhatsApp ile gönderme seçenekli */
export function TempPasswordModal({
  data,
  onClose,
}: {
  data: { name: string; email: string; password: string; phone?: string | null } | null;
  onClose: () => void;
}) {
  if (!data) return null;
  const message =
    `Merhaba ${data.name}, Hatay Mobil Esnafım hesabınız hazır.\n` +
    `E-posta: ${data.email}\n` +
    `Geçici şifre: ${data.password}\n` +
    'İlk girişte kendi şifrenizi belirlemeniz istenecek.';
  const wa = (() => {
    let d = (data.phone ?? '').replace(/\D/g, '');
    if (!d) return null;
    if (d.startsWith('0')) d = `9${d}`;
    else if (d.startsWith('5')) d = `90${d}`;
    return `https://wa.me/${d}?text=${encodeURIComponent(message)}`;
  })();
  return (
    <Modal
      open
      onClose={() => undefined}
      title="Geçici şifre oluşturuldu"
      size="sm"
      footer={
        <>
          <Button
            icon={Copy}
            onClick={async () => {
              await navigator.clipboard.writeText(message);
              toast.success('Bilgiler kopyalandı');
            }}
          >
            Bilgileri kopyala
          </Button>
          {wa && (
            <Button icon={MessageCircle} variant="success" onClick={() => window.open(wa, '_blank', 'noopener')}>
              WhatsApp ile gönder
            </Button>
          )}
          <Button variant="primary" onClick={onClose}>
            Tamam
          </Button>
        </>
      }
    >
      <div className="flex flex-col items-center text-center">
        <span className="flex h-12 w-12 items-center justify-center rounded-full bg-brand-50 text-brand-600">
          <KeyRound size={22} />
        </span>
        <p className="mt-3 text-sm text-gray-600">
          {data.name} · {data.email}
        </p>
        <div className="mt-3 w-full select-all rounded-xl bg-gray-100 px-4 py-3 font-mono text-2xl font-extrabold tracking-[0.2em]">{data.password}</div>
        <p className="mt-3 text-xs text-gray-500">Bu şifre bir daha gösterilmeyecek. Kişiye iletmeden bu pencereyi kapatmayın.</p>
      </div>
    </Modal>
  );
}

export type FeatureResult = { kind: 'featured' | 'sponsored' | null; until: string | null; rank: number };

/** Öne çıkar / sponsorlu yap / vitrinden kaldır */
export function FeatureModal({ campaign, onClose, onSave }: { campaign: Campaign | null; onClose: () => void; onSave: (r: FeatureResult) => void | Promise<void> }) {
  const [kind, setKind] = useState<'featured' | 'sponsored'>(campaign?.featured?.kind ?? 'featured');
  const [until, setUntil] = useState<string | null>(campaign?.featured?.until ?? campaign?.endsAt ?? null);
  const [rank, setRank] = useState(String(campaign?.featured?.rank ?? 0));
  const [busy, setBusy] = useState(false);
  if (!campaign) return null;
  const save = async (r: FeatureResult) => {
    setBusy(true);
    try {
      await onSave(r);
    } finally {
      setBusy(false);
    }
  };
  return (
    <Modal
      open
      onClose={onClose}
      title={`Vitrin: ${campaign.title}`}
      size="sm"
      footer={
        <>
          {campaign.featured && (
            <Button variant="ghost" className="mr-auto text-red-600" disabled={busy} onClick={() => save({ kind: null, until: null, rank: 0 })}>
              Vitrinden kaldır
            </Button>
          )}
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" icon={Star} loading={busy} onClick={() => save({ kind, until, rank: Math.min(999, Math.max(0, Number(rank) || 0)) })}>
            Kaydet
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <Segmented
          value={kind}
          onChange={setKind}
          options={[
            { value: 'featured', label: 'Öne çıkan' },
            { value: 'sponsored', label: 'Sponsorlu' },
          ]}
        />
        <p className="text-[12.5px] text-gray-500">Sponsorlu kampanyalar "Öne çıkanlar" şeridinde her zaman önce gösterilir ve "Sponsorlu" etiketi taşır.</p>
        <Field label="Vitrinde kalma bitişi" hint="Boş bırakılırsa kampanya bitene kadar">
          <DateTimeInput value={until} onChange={setUntil} />
        </Field>
        <Field label="Sıra" hint="Küçük olan önce (0-999)">
          <Input type="number" min={0} max={999} value={rank} onChange={(e) => setRank(e.target.value)} />
        </Field>
      </div>
    </Modal>
  );
}
