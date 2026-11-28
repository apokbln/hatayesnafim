import { FunctionsHttpError } from '@supabase/supabase-js';
import { IMAGE_BUCKET, supabase } from './supabase';
import type { ImageRef, Paginated } from './types';

/**
 * Tüm hatalar ApiError'a çevrilir. Veritabanı fonksiyonları hataları şu biçimde fırlatır
 * (bkz. supabase/migrations): SQLSTATE 'PT' + HTTP kodu, DETAIL = makine kodu, HINT = form alanı.
 * Edge Function'lar: { error: { code, message, details: [{ field, message }] } }
 */
export class ApiError extends Error {
  code?: string;
  status?: number;
  fields: Record<string, string>;

  constructor(message: string, opts: { code?: string; status?: number; fields?: Record<string, string> } = {}) {
    super(message);
    this.code = opts.code;
    this.status = opts.status;
    this.fields = opts.fields ?? {};
  }
}

const NETWORK = 'Sunucuya bağlanılamadı. İnternet bağlantınızı kontrol edin.';
const UNEXPECTED = 'Beklenmeyen bir hata oluştu, lütfen tekrar deneyin';

export function errorMessage(e: unknown): string {
  return e instanceof ApiError ? e.message : e instanceof Error ? e.message : UNEXPECTED;
}

type PgError = { code?: string; message?: string; details?: string | null; hint?: string | null };

function fromPostgrest(e: PgError): ApiError {
  const c = e.code ?? '';
  if (c.startsWith('PT')) {
    const field = e.hint || undefined;
    return new ApiError(e.message ?? UNEXPECTED, {
      code: e.details ?? undefined,
      status: Number(c.slice(2)) || 400,
      fields: field ? { [field]: e.message ?? '' } : {},
    });
  }
  if (c === 'PGRST301' || c === 'PGRST302' || c === 'PGRST303') {
    return new ApiError('Oturumunuz sona erdi, lütfen tekrar giriş yapın', { code: 'INVALID_TOKEN', status: 401 });
  }
  if (c === '42501') return new ApiError('Bu işlem için yetkiniz yok', { code: 'FORBIDDEN', status: 403 });
  if (c === '23505') return new ApiError('Bu kayıt zaten mevcut', { code: 'DUPLICATE', status: 409 });
  if (/fetch|network/i.test(e.message ?? '')) return new ApiError(NETWORK);
  console.error('[api]', e);
  return new ApiError(UNEXPECTED, { code: 'INTERNAL_ERROR', status: 500 });
}

/** Veritabanı fonksiyonu (RPC) */
export async function rpc<T = unknown>(fn: string, params?: Record<string, unknown>): Promise<T> {
  let res;
  try {
    res = await supabase.rpc(fn, params ?? {});
  } catch {
    throw new ApiError(NETWORK);
  }
  if (res.error) throw fromPostgrest(res.error);
  return res.data as T;
}

/** { data, meta } döndüren sayfalı RPC */
export async function page<T>(fn: string, params: Record<string, unknown>): Promise<Paginated<T>> {
  const r = await rpc<{ data: T[]; meta: { page: number; limit: number; total: number; hasMore: boolean } }>(fn, params);
  return { items: r?.data ?? [], page: r?.meta?.page ?? 1, total: r?.meta?.total ?? 0, hasMore: !!r?.meta?.hasMore };
}

/** Edge Function (admin, push) */
export async function fn<T = unknown>(name: string, body: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.functions.invoke(name, { body });
  if (!error) return data as T;
  if (error instanceof FunctionsHttpError) {
    const resp = error.context as Response;
    let payload: { error?: { code?: string; message?: string; details?: { field: string; message: string }[] } } | null = null;
    try {
      payload = await resp.json();
    } catch {
      /* gövde yok */
    }
    const err = payload?.error;
    if (err) {
      const fields: Record<string, string> = {};
      for (const d of err.details ?? []) if (d?.field) fields[d.field] = d.message;
      const msg = err.code === 'VALIDATION_ERROR' && Object.values(fields)[0] ? Object.values(fields)[0] : err.message ?? 'Bir hata oluştu';
      throw new ApiError(msg, { code: err.code, status: resp.status, fields });
    }
    if (resp.status === 401) throw new ApiError('Oturumunuz sona erdi, lütfen tekrar giriş yapın', { code: 'INVALID_TOKEN', status: 401 });
    throw new ApiError(`Sunucu hatası (${resp.status})`, { status: resp.status });
  }
  throw new ApiError(NETWORK);
}

const rand = () => Array.from(crypto.getRandomValues(new Uint8Array(6)), (b) => b.toString(16).padStart(2, '0')).join('');

/** Yönetim paneli içerik görseli: content/<kind>/<zaman>-<rastgele>.<uzantı> */
export async function uploadContentImage(file: File, kind = 'banners'): Promise<ImageRef> {
  if (file.size > 5 * 1024 * 1024) throw new ApiError('Dosya boyutu en fazla 5 MB olabilir');
  const type = ['image/png', 'image/webp', 'image/jpeg'].includes(file.type) ? file.type : null;
  if (!type) throw new ApiError('Sadece JPG, PNG veya WEBP görsel yükleyebilirsiniz');
  const ext = type === 'image/png' ? 'png' : type === 'image/webp' ? 'webp' : 'jpg';
  const path = `content/${kind}/${Date.now()}-${rand()}.${ext}`;
  const bucket = supabase.storage.from(IMAGE_BUCKET);
  const { error } = await bucket.upload(path, file, { contentType: type, cacheControl: '31536000', upsert: false });
  if (error) {
    if (/row-level security|403/i.test(error.message)) throw new ApiError('Görsel yükleme yetkiniz yok');
    throw new ApiError('Görsel yüklenemedi, lütfen tekrar deneyin');
  }
  return { url: bucket.getPublicUrl(path).data.publicUrl, publicId: path };
}

/** Artık kullanılmayan görselleri siler (en iyi çaba) */
export async function removeImages(paths: (string | null | undefined)[]): Promise<void> {
  const list = paths.filter((p): p is string => !!p && (p.startsWith('shops/') || p.startsWith('content/')));
  if (!list.length) return;
  try {
    await supabase.storage.from(IMAGE_BUCKET).remove(list);
  } catch {
    /* önemsiz */
  }
}
