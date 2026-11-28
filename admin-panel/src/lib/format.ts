// Türkçe biçimlendirme

const tl0 = new Intl.NumberFormat('tr-TR', { style: 'currency', currency: 'TRY', maximumFractionDigits: 0 });
const tl2 = new Intl.NumberFormat('tr-TR', { style: 'currency', currency: 'TRY', minimumFractionDigits: 2, maximumFractionDigits: 2 });
const int = new Intl.NumberFormat('tr-TR');
const dLong = new Intl.DateTimeFormat('tr-TR', { day: 'numeric', month: 'long', year: 'numeric' });
const dShort = new Intl.DateTimeFormat('tr-TR', { day: 'numeric', month: 'short' });
const dTime = new Intl.DateTimeFormat('tr-TR', { day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit' });
const dWeekday = new Intl.DateTimeFormat('tr-TR', { day: 'numeric', month: 'long', weekday: 'long' });

const d = (v: string | Date) => (v instanceof Date ? v : new Date(v));

export const formatPrice = (v: number | null | undefined) => (v == null ? '—' : (v % 1 === 0 ? tl0 : tl2).format(v));
export const formatInt = (v: number | null | undefined) => int.format(Number(v ?? 0));
export const formatDate = (v?: string | Date | null) => (v ? dLong.format(d(v)) : '—');
export const formatShortDate = (v?: string | Date | null) => (v ? dShort.format(d(v)) : '—');
export const formatDateTime = (v?: string | Date | null) => (v ? dTime.format(d(v)) : '—');
export const formatWeekday = (v: string | Date) => dWeekday.format(d(v));

/** "0532 123 45 67" */
export function formatPhone(p?: string | null): string {
  if (!p) return '—';
  let s = p.replace(/\D/g, '');
  if (s.startsWith('90') && s.length === 12) s = `0${s.slice(2)}`;
  if (s.length === 10) s = `0${s}`;
  return s.length === 11 ? `${s.slice(0, 4)} ${s.slice(4, 7)} ${s.slice(7, 9)} ${s.slice(9)}` : p;
}

/** "3 dk önce" */
export function timeAgo(v: string | Date): string {
  const diff = (Date.now() - d(v).getTime()) / 1000;
  if (diff < 60) return 'az önce';
  if (diff < 3600) return `${Math.floor(diff / 60)} dk önce`;
  if (diff < 86400) return `${Math.floor(diff / 3600)} saat önce`;
  const days = Math.floor(diff / 86400);
  if (days === 1) return 'dün';
  if (days < 7) return `${days} gün önce`;
  return formatDate(v);
}

/** Kalan gün (negatif: geçti) */
export const daysUntil = (v: string | Date) => Math.ceil((d(v).getTime() - Date.now()) / 86400000);

/** YYYY-MM-DD (yerel) */
export function isoDate(v: Date): string {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${v.getFullYear()}-${p(v.getMonth() + 1)}-${p(v.getDate())}`;
}

/** <input type="datetime-local"> değeri ↔ ISO */
export function toLocalInput(v?: string | null): string {
  if (!v) return '';
  const x = new Date(v);
  const p = (n: number) => String(n).padStart(2, '0');
  return `${x.getFullYear()}-${p(x.getMonth() + 1)}-${p(x.getDate())}T${p(x.getHours())}:${p(x.getMinutes())}`;
}
export const fromLocalInput = (v: string) => (v ? new Date(v).toISOString() : null);

/** "12,50" → 12.5 */
export function parsePrice(s: string): number | null {
  const t = s.trim().replace(/\s/g, '').replace(',', '.');
  if (!t) return null;
  const n = Number(t);
  return Number.isFinite(n) ? n : null;
}
