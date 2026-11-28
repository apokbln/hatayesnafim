// Ortak HTTP yardımcıları: CORS, JSON yanıt, hata biçimi.
// Hata biçimi eski Express API ile aynıdır: { error: { code, message, details?: [{ field, message }] } }
import { z } from 'npm:zod@3.25.76';

export const corsHeaders: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    message: string,
    public details?: { field: string; message: string }[],
  ) {
    super(message);
  }

  static badRequest(message: string, code = 'BAD_REQUEST', field?: string) {
    return new ApiError(400, code, message, field ? [{ field, message }] : undefined);
  }
  static unauthorized(message = 'Oturum açmanız gerekiyor', code = 'AUTH_REQUIRED') {
    return new ApiError(401, code, message);
  }
  static forbidden(message = 'Bu işlem için yetkiniz yok', code = 'FORBIDDEN') {
    return new ApiError(403, code, message);
  }
}

export function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json; charset=utf-8' },
  });
}

/** PostgREST hatası (RPC içindeki RAISE ... ERRCODE 'PT4xx') → ApiError */
export function fromPostgrest(
  err: { code?: string; message?: string; details?: string | null; hint?: string | null },
  fieldPrefix = '',
): ApiError {
  const status = err.code?.startsWith('PT') ? Number(err.code.slice(2)) || 400 : 500;
  if (status >= 500) {
    console.error('[db]', err);
    return new ApiError(500, 'INTERNAL_ERROR', 'Beklenmeyen bir hata oluştu, lütfen tekrar deneyin');
  }
  const field = err.hint ? `${fieldPrefix}${err.hint}` : undefined;
  const message = err.message ?? 'Gönderilen bilgiler geçersiz';
  return new ApiError(status, err.details ?? 'BAD_REQUEST', message, field ? [{ field, message }] : undefined);
}

/** zod doğrulaması: ilk alan mesajı kullanıcıya gösterilir */
export function parse<T extends z.ZodTypeAny>(schema: T, data: unknown): z.infer<T> {
  const r = schema.safeParse(data ?? {});
  if (!r.success) {
    const details = r.error.issues.map((i) => ({ field: i.path.join('.'), message: i.message }));
    throw new ApiError(400, 'VALIDATION_ERROR', details[0]?.message ?? 'Gönderilen bilgiler geçersiz', details);
  }
  return r.data;
}

type Handler = (req: Request, body: Record<string, unknown>) => Promise<Response>;

/** Tek giriş noktası: OPTIONS, JSON gövdesi, hata yakalama */
export function serve(handler: Handler) {
  Deno.serve(async (req) => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
    if (req.method !== 'POST') return json({ error: { code: 'METHOD_NOT_ALLOWED', message: 'Yalnızca POST' } }, 405);
    try {
      let body: Record<string, unknown> = {};
      try {
        const text = await req.text();
        body = text ? JSON.parse(text) : {};
      } catch {
        throw ApiError.badRequest('İstek gövdesi geçerli bir JSON değil', 'INVALID_JSON');
      }
      return await handler(req, body);
    } catch (err) {
      if (err instanceof ApiError) {
        return json({ error: { code: err.code, message: err.message, ...(err.details ? { details: err.details } : {}) } }, err.status);
      }
      console.error('[error]', err);
      return json({ error: { code: 'INTERNAL_ERROR', message: 'Beklenmeyen bir hata oluştu, lütfen tekrar deneyin' } }, 500);
    }
  });
}

/** İsteği yapanın IP'si (hız sınırı anahtarı için; saklanmaz, veritabanında özetlenir) */
export function clientIp(req: Request): string {
  return (
    req.headers.get('cf-connecting-ip') ??
    req.headers.get('x-forwarded-for')?.split(',')[0]?.trim() ??
    'unknown'
  );
}
