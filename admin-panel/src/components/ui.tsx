import clsx from 'clsx';
import { AlertTriangle, ArrowRight, ChevronLeft, ChevronRight, Download, Inbox, Loader2, RefreshCw, Search, X, type LucideIcon } from 'lucide-react';
import {
  createContext,
  forwardRef,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
  type ButtonHTMLAttributes,
  type InputHTMLAttributes,
  type ReactNode,
  type SelectHTMLAttributes,
  type TextareaHTMLAttributes,
} from 'react';
import { createPortal } from 'react-dom';
import { toast } from 'sonner';
import { errorMessage } from '../lib/api';
import { downloadCsv } from '../lib/download';
import type { Tone } from '../lib/labels';
import { imageUrl } from '../lib/supabase';
import type { ExportTable } from '../lib/types';

export const cn = clsx;

type Icon = LucideIcon;

// ---------------------------------------------------------------------------
// Renk tonları
// ---------------------------------------------------------------------------

export const toneClasses: Record<Tone, { soft: string; text: string; solid: string; ring: string }> = {
  gray: { soft: 'bg-gray-100', text: 'text-gray-600', solid: 'bg-gray-600', ring: 'ring-gray-200' },
  green: { soft: 'bg-emerald-50', text: 'text-emerald-700', solid: 'bg-emerald-600', ring: 'ring-emerald-200' },
  red: { soft: 'bg-red-50', text: 'text-red-700', solid: 'bg-red-600', ring: 'ring-red-200' },
  amber: { soft: 'bg-amber-50', text: 'text-amber-700', solid: 'bg-amber-500', ring: 'ring-amber-200' },
  blue: { soft: 'bg-blue-50', text: 'text-blue-700', solid: 'bg-blue-600', ring: 'ring-blue-200' },
  purple: { soft: 'bg-violet-50', text: 'text-violet-700', solid: 'bg-violet-600', ring: 'ring-violet-200' },
  brand: { soft: 'bg-brand-50', text: 'text-brand-700', solid: 'bg-brand-600', ring: 'ring-brand-200' },
  teal: { soft: 'bg-teal-50', text: 'text-teal-700', solid: 'bg-teal-600', ring: 'ring-teal-200' },
};

// ---------------------------------------------------------------------------
// Butonlar
// ---------------------------------------------------------------------------

type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: 'primary' | 'secondary' | 'ghost' | 'danger' | 'success' | 'dark';
  size?: 'sm' | 'md';
  icon?: Icon;
  loading?: boolean;
};

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { variant = 'secondary', size = 'md', icon: I, loading, className, children, disabled, type = 'button', ...rest },
  ref,
) {
  return (
    <button
      ref={ref}
      type={type}
      disabled={disabled || loading}
      className={cn(
        'inline-flex items-center justify-center gap-2 rounded-lg font-semibold transition focus:outline-none focus-visible:ring-2 focus-visible:ring-brand-500/40 disabled:cursor-not-allowed disabled:opacity-50 whitespace-nowrap',
        size === 'sm' ? 'h-8 px-3 text-[13px]' : 'h-10 px-4 text-sm',
        variant === 'primary' && 'bg-brand-600 text-white hover:bg-brand-700 shadow-sm',
        variant === 'dark' && 'bg-gray-900 text-white hover:bg-gray-800 shadow-sm',
        variant === 'secondary' && 'bg-white text-gray-800 ring-1 ring-inset ring-gray-200 hover:bg-gray-50 shadow-sm',
        variant === 'ghost' && 'text-gray-700 hover:bg-gray-100',
        variant === 'danger' && 'bg-red-600 text-white hover:bg-red-700 shadow-sm',
        variant === 'success' && 'bg-emerald-600 text-white hover:bg-emerald-700 shadow-sm',
        className,
      )}
      {...rest}
    >
      {loading ? <Loader2 className="animate-spin" size={16} /> : I ? <I size={16} /> : null}
      {children}
    </button>
  );
});

export function IconButton({
  icon: I,
  title,
  onClick,
  tone,
  disabled,
  className,
}: {
  icon: Icon;
  title: string;
  onClick?: (e: React.MouseEvent) => void;
  tone?: 'danger' | 'success';
  disabled?: boolean;
  className?: string;
}) {
  return (
    <button
      type="button"
      title={title}
      aria-label={title}
      disabled={disabled}
      onClick={onClick}
      className={cn(
        'inline-flex h-8 w-8 items-center justify-center rounded-lg text-gray-500 transition hover:bg-gray-100 hover:text-gray-900 disabled:opacity-40',
        tone === 'danger' && 'hover:bg-red-50 hover:text-red-600',
        tone === 'success' && 'text-emerald-600 hover:bg-emerald-50',
        className,
      )}
    >
      <I size={17} />
    </button>
  );
}

// ---------------------------------------------------------------------------
// Kartlar ve rozetler
// ---------------------------------------------------------------------------

export function Card({
  title,
  subtitle,
  actions,
  children,
  className,
  padded = true,
}: {
  title?: ReactNode;
  subtitle?: ReactNode;
  actions?: ReactNode;
  children: ReactNode;
  className?: string;
  padded?: boolean;
}) {
  return (
    <section className={cn('rounded-xl border border-gray-200 bg-white shadow-card', className)}>
      {(title || actions) && (
        <header className="flex items-start gap-3 px-5 pt-4 pb-1">
          <div className="min-w-0 flex-1">
            {title && <h3 className="text-[15px] font-bold text-gray-900">{title}</h3>}
            {subtitle && <p className="mt-0.5 text-[12.5px] text-gray-500">{subtitle}</p>}
          </div>
          {actions && <div className="flex shrink-0 items-center gap-2">{actions}</div>}
        </header>
      )}
      <div className={cn(padded && 'p-5', padded && (title || actions) && 'pt-3')}>{children}</div>
    </section>
  );
}

export function Badge({ tone = 'gray', children, icon: I, solid }: { tone?: Tone; children: ReactNode; icon?: Icon; solid?: boolean }) {
  const t = toneClasses[tone];
  return (
    <span
      className={cn(
        'inline-flex items-center gap-1 whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold',
        solid ? `${t.solid} text-white` : `${t.soft} ${t.text}`,
      )}
    >
      {I && <I size={12} />}
      {children}
    </span>
  );
}

export function Kpi({
  label,
  value,
  icon: I,
  tone = 'brand',
  delta,
  hint,
  onClick,
  highlight,
}: {
  label: string;
  value: ReactNode;
  icon: Icon;
  tone?: Tone;
  /** önceki döneme göre değişim (0.12 = %12) */
  delta?: number | null;
  hint?: ReactNode;
  onClick?: () => void;
  highlight?: boolean;
}) {
  const t = toneClasses[tone];
  const Comp = onClick ? 'button' : 'div';
  return (
    <Comp
      onClick={onClick}
      className={cn(
        'group w-full rounded-xl border bg-white p-4 text-left shadow-card transition',
        highlight ? `border-transparent ring-2 ${t.ring} ${t.soft}` : 'border-gray-200',
        onClick && 'hover:-translate-y-0.5 hover:shadow-md',
      )}
    >
      <div className="flex items-center">
        <span className={cn('flex h-9 w-9 items-center justify-center rounded-lg', t.soft, t.text)}>
          <I size={19} />
        </span>
        <span className="ml-auto">
          {delta != null ? (
            <span className={cn('rounded-full px-2 py-0.5 text-[11.5px] font-bold', delta >= 0 ? 'bg-emerald-50 text-emerald-700' : 'bg-red-50 text-red-700')}>
              {delta >= 0 ? '▲' : '▼'} %{Math.abs(delta * 100).toFixed(Math.abs(delta) < 0.1 ? 1 : 0)}
            </span>
          ) : onClick ? (
            <ArrowRight size={15} className="text-gray-300 transition group-hover:text-gray-500" />
          ) : null}
        </span>
      </div>
      <div className="mt-3 truncate text-[26px] font-extrabold tracking-tight text-gray-900">{value}</div>
      <div className="text-[13px] text-gray-500">{label}</div>
      {hint && <div className={cn('mt-1 text-xs font-semibold', t.text)}>{hint}</div>}
    </Comp>
  );
}

export function Alert({ tone = 'blue', icon: I = AlertTriangle, children, action }: { tone?: Tone; icon?: Icon; children: ReactNode; action?: ReactNode }) {
  const t = toneClasses[tone];
  return (
    <div className={cn('flex items-center gap-3 rounded-xl px-4 py-3 ring-1 ring-inset', t.soft, t.ring)}>
      <I size={18} className={cn('shrink-0', t.text)} />
      <div className="flex-1 text-[13.5px] text-gray-800">{children}</div>
      {action}
    </div>
  );
}

export function KeyValue({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex gap-3 py-1.5 text-[13.5px]">
      <div className="w-32 shrink-0 text-gray-500">{label}</div>
      <div className="min-w-0 flex-1 break-words font-medium text-gray-900">{children}</div>
    </div>
  );
}

export function Avatar({ url, name, size = 36, rounded = 'full' }: { url?: string | null; name?: string; size?: number; rounded?: 'full' | 'lg' }) {
  const src = imageUrl(url);
  const r = rounded === 'full' ? 'rounded-full' : 'rounded-lg';
  if (src) return <img src={src} alt="" className={cn('shrink-0 object-cover bg-gray-100', r)} style={{ width: size, height: size }} />;
  return (
    <span className={cn('flex shrink-0 items-center justify-center bg-gray-100 font-bold text-gray-500', r)} style={{ width: size, height: size, fontSize: size * 0.4 }}>
      {(name ?? '?').trim().charAt(0).toUpperCase() || '?'}
    </span>
  );
}

export function Thumb({ url, className }: { url?: string | null; className?: string }) {
  const src = imageUrl(url);
  return src ? (
    <img src={src} alt="" className={cn('object-cover bg-gray-100', className)} loading="lazy" />
  ) : (
    <div className={cn('flex items-center justify-center bg-gradient-to-br from-gray-100 to-gray-50 text-gray-300', className)}>
      <Inbox size={22} />
    </div>
  );
}

// ---------------------------------------------------------------------------
// Form öğeleri
// ---------------------------------------------------------------------------

const inputBase =
  'block w-full rounded-lg border-0 bg-white px-3 py-2 text-sm text-gray-900 shadow-sm ring-1 ring-inset ring-gray-200 placeholder:text-gray-400 focus:ring-2 focus:ring-inset focus:ring-brand-500 disabled:bg-gray-50 disabled:text-gray-500';

export function Field({ label, hint, error, children, className }: { label?: ReactNode; hint?: ReactNode; error?: string | null; children: ReactNode; className?: string }) {
  return (
    <label className={cn('block', className)}>
      {label && <span className="mb-1.5 block text-[13px] font-semibold text-gray-700">{label}</span>}
      {children}
      {error ? <span className="mt-1 block text-xs font-medium text-red-600">{error}</span> : hint ? <span className="mt-1 block text-xs text-gray-500">{hint}</span> : null}
    </label>
  );
}

export const Input = forwardRef<HTMLInputElement, InputHTMLAttributes<HTMLInputElement> & { invalid?: boolean }>(function Input({ className, invalid, ...rest }, ref) {
  return <input ref={ref} className={cn(inputBase, invalid && 'ring-red-400', className)} {...rest} />;
});

export const Textarea = forwardRef<HTMLTextAreaElement, TextareaHTMLAttributes<HTMLTextAreaElement> & { invalid?: boolean }>(function Textarea(
  { className, invalid, rows = 3, ...rest },
  ref,
) {
  return <textarea ref={ref} rows={rows} className={cn(inputBase, invalid && 'ring-red-400', className)} {...rest} />;
});

export function Select({ className, children, ...rest }: SelectHTMLAttributes<HTMLSelectElement>) {
  return (
    <select className={cn(inputBase, 'pr-9', className)} {...rest}>
      {children}
    </select>
  );
}

export function Switch({ checked, onChange, disabled, label, description }: { checked: boolean; onChange: (v: boolean) => void; disabled?: boolean; label?: ReactNode; description?: ReactNode }) {
  const sw = (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      disabled={disabled}
      onClick={(e) => {
        e.preventDefault();
        onChange(!checked);
      }}
      className={cn(
        'relative inline-flex h-6 w-11 shrink-0 items-center rounded-full transition disabled:opacity-50',
        checked ? 'bg-brand-600' : 'bg-gray-300',
      )}
    >
      <span className={cn('inline-block h-5 w-5 rounded-full bg-white shadow transition', checked ? 'translate-x-5' : 'translate-x-0.5')} />
    </button>
  );
  if (!label) return sw;
  return (
    <div className="flex items-start justify-between gap-4">
      <div>
        <div className="text-sm font-semibold text-gray-900">{label}</div>
        {description && <div className="mt-0.5 text-[12.5px] text-gray-500">{description}</div>}
      </div>
      {sw}
    </div>
  );
}

export function Checkbox({ checked, onChange, label, indeterminate }: { checked: boolean; onChange: (v: boolean) => void; label?: ReactNode; indeterminate?: boolean }) {
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (ref.current) ref.current.indeterminate = !!indeterminate;
  }, [indeterminate]);
  return (
    <label className="inline-flex cursor-pointer items-center gap-2 text-sm text-gray-700">
      <input ref={ref} type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} className="h-4 w-4 rounded border-gray-300 text-brand-600 focus:ring-brand-500" />
      {label}
    </label>
  );
}

/** Seçenek grubu (segment) */
export function Segmented<T extends string | number | null>({
  value,
  onChange,
  options,
  size = 'md',
}: {
  value: T;
  onChange: (v: T) => void;
  options: { value: T; label: ReactNode; icon?: Icon }[];
  size?: 'sm' | 'md';
}) {
  return (
    <div className="inline-flex max-w-full overflow-x-auto rounded-lg bg-gray-100 p-1">
      {options.map((o) => {
        const I = o.icon;
        const active = o.value === value;
        return (
          <button
            key={String(o.value)}
            type="button"
            onClick={() => onChange(o.value)}
            className={cn(
              'inline-flex items-center gap-1.5 whitespace-nowrap rounded-md font-semibold transition',
              size === 'sm' ? 'px-2.5 py-1 text-xs' : 'px-3 py-1.5 text-[13px]',
              active ? 'bg-white text-gray-900 shadow-sm' : 'text-gray-500 hover:text-gray-800',
            )}
          >
            {I && <I size={15} />}
            {o.label}
          </button>
        );
      })}
    </div>
  );
}

/** Enter ile arama (veya yazarken gecikmeli) */
export function SearchInput({ value, onSearch, placeholder = 'Ara…', className }: { value: string; onSearch: (v: string) => void; placeholder?: string; className?: string }) {
  const [text, setText] = useState(value);
  useEffect(() => setText(value), [value]);
  useEffect(() => {
    if (text === value) return;
    const t = setTimeout(() => onSearch(text.trim()), 450);
    return () => clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [text]);
  return (
    <div className={cn('relative', className)}>
      <Search size={16} className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-gray-400" />
      <Input value={text} onChange={(e) => setText(e.target.value)} placeholder={placeholder} className="pl-9" onKeyDown={(e) => e.key === 'Enter' && onSearch(text.trim())} />
      {text && (
        <button type="button" onClick={() => { setText(''); onSearch(''); }} className="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-gray-400 hover:text-gray-700" aria-label="Temizle">
          <X size={14} />
        </button>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Sekmeler, sayfalama, durumlar
// ---------------------------------------------------------------------------

export function Tabs<T extends string>({ tabs, value, onChange }: { tabs: { key: T; label: string; icon?: Icon; count?: number }[]; value: T; onChange: (v: T) => void }) {
  return (
    <div className="flex gap-1 overflow-x-auto border-b border-gray-200">
      {tabs.map((t) => {
        const I = t.icon;
        const active = t.key === value;
        return (
          <button
            key={t.key}
            type="button"
            onClick={() => onChange(t.key)}
            className={cn(
              '-mb-px inline-flex items-center gap-2 whitespace-nowrap border-b-2 px-3 py-2.5 text-sm font-semibold transition',
              active ? 'border-brand-600 text-gray-900' : 'border-transparent text-gray-500 hover:text-gray-800',
            )}
          >
            {I && <I size={16} />}
            {t.label}
            {t.count ? <span className="rounded-full bg-brand-600 px-1.5 text-[11px] font-bold text-white">{t.count}</span> : null}
          </button>
        );
      })}
    </div>
  );
}

export function Pagination({ page, total, hasMore, onPage }: { page: number; total: number; hasMore: boolean; onPage: (p: number) => void }) {
  return (
    <div className="flex items-center gap-2 border-t border-gray-100 px-1 pt-3 text-sm">
      <span className="text-gray-500">Toplam {total.toLocaleString('tr-TR')} kayıt</span>
      <div className="ml-auto flex items-center gap-1">
        <IconButton icon={ChevronLeft} title="Önceki sayfa" disabled={page <= 1} onClick={() => onPage(page - 1)} />
        <span className="min-w-16 text-center font-semibold">Sayfa {page}</span>
        <IconButton icon={ChevronRight} title="Sonraki sayfa" disabled={!hasMore} onClick={() => onPage(page + 1)} />
      </div>
    </div>
  );
}

export function Spinner({ className }: { className?: string }) {
  return <Loader2 className={cn('animate-spin text-brand-600', className)} size={22} />;
}

export function Loading({ className }: { className?: string }) {
  return (
    <div className={cn('flex items-center justify-center py-20', className)}>
      <Spinner />
    </div>
  );
}

export function ErrorState({ error, onRetry }: { error: unknown; onRetry?: () => void }) {
  return (
    <div className="flex flex-col items-center justify-center gap-3 py-16 text-center">
      <span className="flex h-14 w-14 items-center justify-center rounded-full bg-red-50 text-red-600">
        <AlertTriangle size={26} />
      </span>
      <p className="max-w-md text-sm text-gray-700">{errorMessage(error)}</p>
      {onRetry && (
        <Button icon={RefreshCw} onClick={onRetry}>
          Tekrar dene
        </Button>
      )}
    </div>
  );
}

export function Empty({ icon: I = Inbox, title, subtitle, action }: { icon?: Icon; title: string; subtitle?: ReactNode; action?: ReactNode }) {
  return (
    <div className="flex flex-col items-center justify-center gap-2 py-16 text-center">
      <span className="flex h-14 w-14 items-center justify-center rounded-full bg-gray-100 text-gray-400">
        <I size={26} />
      </span>
      <p className="mt-1 font-semibold text-gray-900">{title}</p>
      {subtitle && <p className="max-w-md text-sm text-gray-500">{subtitle}</p>}
      {action && <div className="mt-2">{action}</div>}
    </div>
  );
}

/** Basit tablo */
export function Table({ columns, rows, numeric = [], empty = 'Kayıt yok' }: { columns: ReactNode[]; rows: ReactNode[][]; numeric?: number[]; empty?: string }) {
  if (!rows.length) return <p className="py-6 text-center text-sm text-gray-500">{empty}</p>;
  return (
    <div className="-mx-5 overflow-x-auto">
      <table className="min-w-full text-sm">
        <thead>
          <tr className="border-b border-gray-100 text-left text-[12px] uppercase tracking-wide text-gray-500">
            {columns.map((c, i) => (
              <th key={i} className={cn('px-5 py-2 font-semibold', numeric.includes(i) && 'text-right')}>
                {c}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-gray-100">
          {rows.map((r, i) => (
            <tr key={i} className="hover:bg-gray-50/60">
              {r.map((c, j) => (
                <td key={j} className={cn('whitespace-nowrap px-5 py-2.5', numeric.includes(j) && 'text-right tabular-nums')}>
                  {c}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Modal + onay / metin isteme diyalogları
// ---------------------------------------------------------------------------

export function Modal({
  open,
  onClose,
  title,
  children,
  footer,
  size = 'md',
}: {
  open: boolean;
  onClose: () => void;
  title: ReactNode;
  children: ReactNode;
  footer?: ReactNode;
  size?: 'sm' | 'md' | 'lg' | 'xl' | 'full';
}) {
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', onKey);
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    return () => {
      window.removeEventListener('keydown', onKey);
      document.body.style.overflow = prev;
    };
  }, [open, onClose]);
  if (!open) return null;
  return createPortal(
    <div className="fixed inset-0 z-50 flex items-end justify-center bg-gray-900/40 p-0 backdrop-blur-[2px] sm:items-center sm:p-6" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div
        className={cn(
          'flex max-h-[94vh] w-full flex-col overflow-hidden rounded-t-2xl bg-white shadow-2xl sm:rounded-2xl',
          size === 'sm' && 'sm:max-w-md',
          size === 'md' && 'sm:max-w-xl',
          size === 'lg' && 'sm:max-w-3xl',
          size === 'xl' && 'sm:max-w-5xl',
          size === 'full' && 'sm:h-[92vh] sm:max-w-7xl',
        )}
        role="dialog"
        aria-modal="true"
      >
        <div className="flex items-center gap-3 border-b border-gray-100 px-5 py-4">
          <h2 className="flex-1 text-base font-bold text-gray-900">{title}</h2>
          <IconButton icon={X} title="Kapat" onClick={onClose} />
        </div>
        <div className="flex-1 overflow-y-auto px-5 py-4">{children}</div>
        {footer && <div className="flex flex-wrap items-center justify-end gap-2 border-t border-gray-100 bg-gray-50/60 px-5 py-3">{footer}</div>}
      </div>
    </div>,
    document.body,
  );
}

type ConfirmOpts = { title: string; message: ReactNode; confirmLabel?: string; cancelLabel?: string; danger?: boolean };
type PromptOpts = { title: string; label: string; initial?: string; confirmLabel?: string; minLength?: number; multiline?: boolean; type?: string; hint?: string };

const DialogCtx = createContext<{ confirm: (o: ConfirmOpts) => Promise<boolean>; prompt: (o: PromptOpts) => Promise<string | null> } | null>(null);

export function DialogProvider({ children }: { children: ReactNode }) {
  const [confirmState, setConfirm] = useState<(ConfirmOpts & { resolve: (v: boolean) => void }) | null>(null);
  const [promptState, setPrompt] = useState<(PromptOpts & { resolve: (v: string | null) => void }) | null>(null);
  const [text, setText] = useState('');

  const confirm = useCallback((o: ConfirmOpts) => new Promise<boolean>((resolve) => setConfirm({ ...o, resolve })), []);
  const prompt = useCallback(
    (o: PromptOpts) =>
      new Promise<string | null>((resolve) => {
        setText(o.initial ?? '');
        setPrompt({ ...o, resolve });
      }),
    [],
  );

  const closeConfirm = (v: boolean) => {
    confirmState?.resolve(v);
    setConfirm(null);
  };
  const closePrompt = (v: string | null) => {
    promptState?.resolve(v);
    setPrompt(null);
  };
  const minLen = promptState?.minLength ?? 1;
  const valid = text.trim().length >= minLen;

  return (
    <DialogCtx.Provider value={{ confirm, prompt }}>
      {children}
      <Modal
        open={!!confirmState}
        onClose={() => closeConfirm(false)}
        title={confirmState?.title}
        size="sm"
        footer={
          <>
            <Button variant="ghost" onClick={() => closeConfirm(false)}>
              {confirmState?.cancelLabel ?? 'Vazgeç'}
            </Button>
            <Button variant={confirmState?.danger ? 'danger' : 'primary'} onClick={() => closeConfirm(true)} autoFocus>
              {confirmState?.confirmLabel ?? 'Onayla'}
            </Button>
          </>
        }
      >
        <div className="text-sm leading-relaxed text-gray-700">{confirmState?.message}</div>
      </Modal>
      <Modal
        open={!!promptState}
        onClose={() => closePrompt(null)}
        title={promptState?.title}
        size="sm"
        footer={
          <>
            <Button variant="ghost" onClick={() => closePrompt(null)}>
              Vazgeç
            </Button>
            <Button variant="primary" disabled={!valid} onClick={() => closePrompt(text.trim())}>
              {promptState?.confirmLabel ?? 'Kaydet'}
            </Button>
          </>
        }
      >
        <Field label={promptState?.label} hint={promptState?.hint ?? (minLen > 1 ? `En az ${minLen} karakter` : undefined)}>
          {promptState?.multiline ? (
            <Textarea autoFocus value={text} onChange={(e) => setText(e.target.value)} rows={4} />
          ) : (
            <Input autoFocus type={promptState?.type} value={text} onChange={(e) => setText(e.target.value)} onKeyDown={(e) => e.key === 'Enter' && valid && closePrompt(text.trim())} />
          )}
        </Field>
      </Modal>
    </DialogCtx.Provider>
  );
}

export function useDialogs() {
  const ctx = useContext(DialogCtx);
  if (!ctx) throw new Error('DialogProvider eksik');
  return ctx;
}

// ---------------------------------------------------------------------------
// İşlem yardımcıları
// ---------------------------------------------------------------------------

/** İşlemi çalıştırır; başarıda bildirim, hatada Türkçe hata mesajı gösterir. Başarılıysa true. */
export async function runAction(action: () => Promise<unknown>, success?: string): Promise<boolean> {
  try {
    await action();
    if (success) toast.success(success);
    return true;
  } catch (e) {
    toast.error(errorMessage(e));
    return false;
  }
}

/** Sunucudan tabloyu alıp CSV (Excel) olarak indirir */
export function ExportButton({ base, load, label = 'Dışa aktar', compact }: { base: string; load: () => Promise<ExportTable>; label?: string; compact?: boolean }) {
  const [busy, setBusy] = useState(false);
  const run = async () => {
    setBusy(true);
    try {
      const t = await load();
      downloadCsv(base, t.columns, t.rows);
      toast.success(`${t.rows.length} satır indirildi (Excel ile açılabilir)`);
    } catch (e) {
      toast.error(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };
  if (compact) return <IconButton icon={busy ? Loader2 : Download} title={`${label} (CSV)`} onClick={run} disabled={busy} />;
  return (
    <Button icon={Download} loading={busy} onClick={run}>
      {label}
    </Button>
  );
}

/** <input type="datetime-local"> / date sarmalayıcı; değer ISO */
export function DateTimeInput({ value, onChange, dateOnly, min }: { value: string | null; onChange: (iso: string | null) => void; dateOnly?: boolean; min?: string }) {
  const local = (() => {
    if (!value) return '';
    const x = new Date(value);
    const p = (n: number) => String(n).padStart(2, '0');
    const d = `${x.getFullYear()}-${p(x.getMonth() + 1)}-${p(x.getDate())}`;
    return dateOnly ? d : `${d}T${p(x.getHours())}:${p(x.getMinutes())}`;
  })();
  return (
    <div className="flex gap-2">
      <Input
        type={dateOnly ? 'date' : 'datetime-local'}
        value={local}
        min={min}
        onChange={(e) => onChange(e.target.value ? new Date(dateOnly ? `${e.target.value}T23:59` : e.target.value).toISOString() : null)}
      />
      {value && <IconButton icon={X} title="Temizle" onClick={() => onChange(null)} className="mt-1" />}
    </div>
  );
}
