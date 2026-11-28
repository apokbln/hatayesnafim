import type { Session } from '@supabase/supabase-js';
import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from 'react';
import { ApiError } from '../lib/api';
import { repo } from '../lib/repo';
import { supabase } from '../lib/supabase';
import type { AppUser } from '../lib/types';

type Status = 'loading' | 'guest' | 'ready';

type AuthCtx = {
  status: Status;
  user: AppUser | null;
  login: (email: string, password: string) => Promise<void>;
  logout: () => Promise<void>;
  /** Mevcut şifre doğrulanır, yeni şifre atanır; diğer oturumlar kapanır */
  changePassword: (current: string, next: string) => Promise<void>;
  refresh: () => Promise<void>;
};

const Ctx = createContext<AuthCtx | null>(null);

function authMessage(e: { code?: string; message?: string; status?: number }): string {
  switch (e.code) {
    case 'invalid_credentials':
      return 'E-posta veya şifre hatalı';
    case 'user_banned':
      return 'Hesabınız devre dışı bırakılmış';
    case 'over_request_rate_limit':
      return 'Çok fazla deneme yapıldı, lütfen biraz sonra tekrar deneyin';
    case 'same_password':
      return 'Yeni şifre mevcut şifreden farklı olmalı';
    case 'weak_password':
      return 'Şifre çok zayıf, daha güçlü bir şifre seçin';
    default:
      return e.message || 'Giriş yapılamadı';
  }
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [status, setStatus] = useState<Status>('loading');
  const [user, setUser] = useState<AppUser | null>(null);
  const loaded = useRef<string | null>(null);

  const loadMe = useCallback(async (session: Session | null, login = false) => {
    if (!session) {
      loaded.current = null;
      setUser(null);
      setStatus('guest');
      return;
    }
    try {
      const me = await repo.me(login);
      if (me.user.role !== 'admin') {
        await supabase.auth.signOut();
        setUser(null);
        setStatus('guest');
        throw new ApiError('Bu panel yalnızca yöneticiler içindir', { code: 'FORBIDDEN' });
      }
      loaded.current = session.user.id;
      setUser(me.user);
      setStatus('ready');
    } catch (e) {
      if (e instanceof ApiError && (e.status === 401 || e.status === 403) && e.code !== 'FORBIDDEN') {
        await supabase.auth.signOut();
        setUser(null);
        setStatus('guest');
      }
      throw e;
    }
  }, []);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => loadMe(data.session).catch(() => setStatus('guest')));
    const { data } = supabase.auth.onAuthStateChange((event, session) => {
      if (event === 'SIGNED_OUT') {
        loaded.current = null;
        setUser(null);
        setStatus('guest');
      } else if (event === 'TOKEN_REFRESHED' && session && loaded.current !== session.user.id) {
        loadMe(session).catch(() => undefined);
      }
    });
    return () => data.subscription.unsubscribe();
  }, [loadMe]);

  const login = useCallback(
    async (email: string, password: string) => {
      const { data, error } = await supabase.auth.signInWithPassword({ email: email.trim().toLowerCase(), password });
      if (error) throw new ApiError(authMessage(error), { code: error.code });
      await loadMe(data.session, true);
    },
    [loadMe],
  );

  const logout = useCallback(async () => {
    await supabase.auth.signOut();
  }, []);

  const refresh = useCallback(async () => {
    const { data } = await supabase.auth.getSession();
    await loadMe(data.session);
  }, [loadMe]);

  const changePassword = useCallback(
    async (current: string, next: string) => {
      if (current === next) throw new ApiError('Yeni şifre mevcut şifreden farklı olmalı', { fields: { newPassword: 'Yeni şifre mevcut şifreden farklı olmalı' } });
      const email = (await supabase.auth.getUser()).data.user?.email;
      if (!email) throw new ApiError('Oturum açmanız gerekiyor');
      const check = await supabase.auth.signInWithPassword({ email, password: current });
      if (check.error) throw new ApiError(check.error.code === 'invalid_credentials' ? 'Mevcut şifre hatalı' : authMessage(check.error), { fields: { currentPassword: 'Mevcut şifre hatalı' } });
      const up = await supabase.auth.updateUser({ password: next });
      if (up.error) throw new ApiError(authMessage(up.error));
      await supabase.auth.signOut({ scope: 'others' });
      await refresh();
    },
    [refresh],
  );

  return <Ctx.Provider value={{ status, user, login, logout, changePassword, refresh }}>{children}</Ctx.Provider>;
}

export function useAuth() {
  const ctx = useContext(Ctx);
  if (!ctx) throw new Error('AuthProvider eksik');
  return ctx;
}
