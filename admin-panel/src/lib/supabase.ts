import { createClient } from '@supabase/supabase-js';

/**
 * Supabase bağlantısı. Publishable key tarayıcıda bulunmak üzere tasarlanmıştır;
 * tüm yetkiler veritabanı fonksiyonlarında (RLS + SECURITY DEFINER RPC) kontrol edilir.
 * SECRET KEY ASLA bu projeye konmaz.
 */
export const SUPABASE_URL: string = import.meta.env.VITE_SUPABASE_URL || 'https://tzxvbftxepcrqqejhwnq.supabase.co';
const PUBLISHABLE_KEY: string = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || 'sb_publishable_bcr1TyZWqAsTVy2RoewMKg_-qS9mTeG';

export const IMAGE_BUCKET = 'images';

export const supabase = createClient(SUPABASE_URL, PUBLISHABLE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, storageKey: 'hatay-admin-auth' },
});

/** Göreli eski yollar için güvenli tam adres */
export function imageUrl(url?: string | null): string | null {
  if (!url) return null;
  if (/^https?:\/\//.test(url)) return url;
  return `${SUPABASE_URL}/storage/v1/object/public/${IMAGE_BUCKET}/${url.replace(/^\//, '')}`;
}
