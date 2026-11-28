import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useMemo } from 'react';
import { useSearchParams } from 'react-router-dom';
import { useAuth } from '../auth/AuthProvider';
import { can } from './labels';
import { repo } from './repo';
import type { Meta, Option, Perm } from './types';

/** İlçe / kategori / şikayet sebebi listeleri (pasifler dahil; seçicilerde `active` olanlar gösterilir) */
export function useMeta() {
  const q = useQuery({ queryKey: ['meta'], queryFn: repo.meta, staleTime: 5 * 60_000 });
  const meta: Meta | undefined = q.data;
  return useMemo(() => {
    const districts: Option[] = meta?.districts ?? [];
    const categories: Option[] = meta?.categories ?? [];
    const label = (list: Option[], key?: string | null) => (key ? list.find((o) => o.key === key)?.label ?? key : '—');
    return {
      meta,
      districts,
      categories,
      activeDistricts: districts.filter((d) => d.active),
      activeCategories: categories.filter((c) => c.active),
      districtLabel: (k?: string | null) => label(districts, k),
      categoryLabel: (k?: string | null) => label(categories, k),
      trialDays: meta?.subscription?.trialDays ?? 14,
      priceTry: meta?.subscription?.priceTry ?? 0,
    };
  }, [meta]);
}

/** Genel bakış verisi (menü rozetleri, bakım modu uyarısı da buradan) */
export function useDashboard() {
  return useQuery({ queryKey: ['dashboard'], queryFn: repo.dashboard, refetchInterval: 60_000 });
}

/** Giriş yapan yöneticinin yetkisi */
export function useCan() {
  const { user } = useAuth();
  return useCallback((perm: Perm) => can(user?.adminRole, perm), [user?.adminRole]);
}

/** Değişiklik sonrası ilgili sorguları tazeler: invalidate('shops', 'dashboard') */
export function useInvalidate() {
  const qc = useQueryClient();
  return useCallback((...keys: string[]) => keys.forEach((k) => qc.invalidateQueries({ queryKey: [k] })), [qc]);
}

/** URL parametresiyle eşleşen sekme (?tab=...) */
export function useTabParam<T extends string>(fallback: T, allowed: readonly T[]): [T, (t: T) => void] {
  const [params, setParams] = useSearchParams();
  const raw = params.get('tab') as T | null;
  const tab = raw && allowed.includes(raw) ? raw : fallback;
  const setTab = useCallback(
    (t: T) =>
      setParams(
        (p) => {
          const n = new URLSearchParams(p);
          n.set('tab', t);
          return n;
        },
        { replace: true },
      ),
    [setParams],
  );
  return [tab, setTab];
}
