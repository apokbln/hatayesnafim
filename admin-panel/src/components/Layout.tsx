import {
  BarChart3,
  Bug,
  ChevronsUpDown,
  ClipboardCheck,
  Construction,
  Flag,
  Gavel,
  History,
  KeyRound,
  LayoutDashboard,
  LayoutTemplate,
  LogOut,
  Megaphone,
  Menu,
  Receipt,
  ShieldCheck,
  SlidersHorizontal,
  Store,
  Tag,
  Users,
  X,
  type LucideIcon,
  HardDrive,
} from 'lucide-react';
import { useEffect, useRef, useState, type ReactNode } from 'react';
import { Link, NavLink, Outlet, useLocation } from 'react-router-dom';
import appIcon from '../app_icon.png';
import { useAuth } from '../auth/AuthProvider';
import { useCan, useDashboard } from '../lib/hooks';
import { adminRoleLabel, can } from '../lib/labels';
import type { AdminRole, Dashboard, Perm } from '../lib/types';
import { cn } from './ui';

type NavItem = { path: string; label: string; icon: LucideIcon; perm: Perm; badge?: (d: Dashboard) => number };

export const NAV: { group: string; items: NavItem[] }[] = [
  {
    group: 'Genel',
    items: [
      { path: '/', label: 'Genel Bakış', icon: LayoutDashboard, perm: 'any' },
      { path: '/analytics', label: 'Analiz ve Raporlar', icon: BarChart3, perm: 'any' },
    ],
  },
  {
    group: 'İşletmeler',
    items: [
      { path: '/shops', label: 'Esnaflar', icon: Store, perm: 'any', badge: (d) => d.pendingShops },
      { path: '/campaigns', label: 'Kampanyalar', icon: Tag, perm: 'moderation' },
      { path: '/moderation', label: 'Onay Kuyruğu', icon: ClipboardCheck, perm: 'moderation', badge: (d) => d.pendingCampaigns },
      { path: '/reports', label: 'Şikayetler', icon: Flag, perm: 'moderation', badge: (d) => d.openReports },
    ],
  },
  {
    group: 'İçerik ve İletişim',
    items: [
      { path: '/showcase', label: 'Vitrin', icon: LayoutTemplate, perm: 'super' },
      { path: '/content', label: 'Yasal Metinler ve SSS', icon: Gavel, perm: 'super' },
      { path: '/notifications', label: 'Bildirim ve İletişim', icon: Megaphone, perm: 'super', badge: (d) => d.scheduledMessages },
    ],
  },
  { group: 'Finans', items: [{ path: '/payments', label: 'Ödemeler', icon: Receipt, perm: 'finance' }] },
  {
    group: 'Sistem',
    items: [
      { path: '/users', label: 'Kullanıcılar ve Yöneticiler', icon: Users, perm: 'super' },
      { path: '/settings', label: 'Uygulama Ayarları', icon: SlidersHorizontal, perm: 'super' },
      { path: '/storage', label: 'Görsel Depolama', icon: HardDrive, perm: 'super' },
      { path: '/privacy', label: 'KVKK Başvuruları', icon: ShieldCheck, perm: 'super', badge: (d) => d.openPrivacyRequests },
      { path: '/audit', label: 'İşlem Kaydı', icon: History, perm: 'super' },
      { path: '/errors', label: 'Uygulama Hataları', icon: Bug, perm: 'super', badge: (d) => d.openErrors },
    ],
  },
];

/** Bu adres bu role açık mı? */
export function routeAllowed(path: string, role: AdminRole | null | undefined): boolean {
  if (path === '/' || path.startsWith('/password')) return true;
  for (const g of NAV) for (const i of g.items) if (i.path !== '/' && path.startsWith(i.path)) return can(role, i.perm);
  return true;
}

function Sidebar({ onNavigate }: { onNavigate?: () => void }) {
  const { user, logout } = useAuth();
  const { data: dash } = useDashboard();
  const role = user?.adminRole;
  const [menu, setMenu] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!menu) return;
    const close = (e: MouseEvent) => !menuRef.current?.contains(e.target as Node) && setMenu(false);
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, [menu]);

  return (
    <div className="flex h-full w-[264px] flex-col bg-sidebar text-sidebar-text">
      <Link to="/" onClick={onNavigate} className="flex items-center gap-3 px-5 pb-3 pt-5">
        <img src={appIcon} alt="" className="h-9 w-9 rounded-lg" />
        <div>
          <div className="text-[15px] font-extrabold text-white">Hatay Esnafım</div>
          <div className="text-xs">Yönetim Paneli</div>
        </div>
      </Link>
      <nav className="flex-1 overflow-y-auto px-3 pb-4">
        {NAV.map((g) => {
          const items = g.items.filter((i) => can(role, i.perm));
          if (!items.length) return null;
          return (
            <div key={g.group}>
              <div className="px-3 pb-1.5 pt-5 text-[11px] font-bold uppercase tracking-wider text-gray-500">{g.group}</div>
              {items.map((i) => {
                const count = dash && i.badge ? i.badge(dash) : 0;
                const I = i.icon;
                return (
                  <NavLink
                    key={i.path}
                    to={i.path}
                    end={i.path === '/'}
                    onClick={onNavigate}
                    className={({ isActive }) =>
                      cn(
                        'group mb-0.5 flex h-10 items-center gap-3 rounded-lg px-3 text-sm font-medium transition',
                        isActive ? 'bg-sidebar-active text-white' : 'hover:bg-sidebar-hover hover:text-gray-200',
                      )
                    }
                  >
                    {({ isActive }) => (
                      <>
                        <I size={18} className={isActive ? 'text-brand-500' : ''} />
                        <span className="flex-1 truncate">{i.label}</span>
                        {count > 0 && <span className="rounded-full bg-brand-600 px-1.5 py-px text-[11px] font-bold text-white">{count > 99 ? '99+' : count}</span>}
                      </>
                    )}
                  </NavLink>
                );
              })}
            </div>
          );
        })}
      </nav>
      <div ref={menuRef} className="relative border-t border-white/5 p-3">
        {menu && (
          <div className="absolute bottom-full left-3 right-3 mb-2 overflow-hidden rounded-xl bg-white py-1 text-sm text-gray-800 shadow-xl ring-1 ring-black/5">
            <Link to="/password" onClick={() => { setMenu(false); onNavigate?.(); }} className="flex items-center gap-2.5 px-4 py-2.5 hover:bg-gray-50">
              <KeyRound size={16} /> Şifre değiştir
            </Link>
            <button type="button" onClick={() => logout()} className="flex w-full items-center gap-2.5 px-4 py-2.5 text-left text-red-600 hover:bg-red-50">
              <LogOut size={16} /> Çıkış yap
            </button>
          </div>
        )}
        <button type="button" onClick={() => setMenu((m) => !m)} className="flex w-full items-center gap-3 rounded-lg px-2 py-2 text-left hover:bg-sidebar-hover">
          <span className="flex h-9 w-9 items-center justify-center rounded-full bg-brand-600 font-bold text-white">{user?.name?.charAt(0).toUpperCase() ?? '?'}</span>
          <span className="min-w-0 flex-1">
            <span className="block truncate text-[13.5px] font-semibold text-white">{user?.name}</span>
            <span className="block text-xs">{adminRoleLabel(user?.adminRole)}</span>
          </span>
          <ChevronsUpDown size={16} />
        </button>
      </div>
    </div>
  );
}

export function Layout() {
  const [open, setOpen] = useState(false);
  const location = useLocation();
  const { data: dash } = useDashboard();
  const canDo = useCan();

  useEffect(() => setOpen(false), [location.pathname]);

  return (
    <div className="flex min-h-screen">
      <aside className="sticky top-0 hidden h-screen shrink-0 lg:block">
        <Sidebar />
      </aside>
      {open && (
        <div className="fixed inset-0 z-40 lg:hidden">
          <div className="absolute inset-0 bg-gray-900/50" onClick={() => setOpen(false)} />
          <div className="absolute inset-y-0 left-0 shadow-2xl">
            <Sidebar onNavigate={() => setOpen(false)} />
          </div>
          <button type="button" onClick={() => setOpen(false)} className="absolute left-[276px] top-4 rounded-full bg-white p-2 shadow" aria-label="Menüyü kapat">
            <X size={18} />
          </button>
        </div>
      )}
      <div className="flex min-w-0 flex-1 flex-col">
        <div className="sticky top-0 z-30 flex h-14 items-center gap-3 border-b border-gray-200 bg-white/90 px-4 backdrop-blur lg:hidden">
          <button type="button" onClick={() => setOpen(true)} className="rounded-lg p-2 hover:bg-gray-100" aria-label="Menü">
            <Menu size={20} />
          </button>
          <img src={appIcon} alt="" className="h-7 w-7 rounded-md" />
          <span className="font-bold">Hatay Esnafım · Yönetim</span>
        </div>
        {dash?.maintenance && (
          <Link
            to={canDo('super') ? '/settings?tab=maintenance' : '#'}
            className="flex items-center gap-2 bg-red-600 px-5 py-2 text-[13px] font-semibold text-white"
          >
            <Construction size={16} /> Bakım modu açık — mobil uygulama kullanıcılara kapalı
          </Link>
        )}
        <main className="flex-1">
          <Outlet />
        </main>
      </div>
    </div>
  );
}

/** Sayfa düzeni: başlık, alt başlık, sağda işlemler; altında içerik */
export function Page({ title, subtitle, actions, children, back }: { title: ReactNode; subtitle?: ReactNode; actions?: ReactNode; children: ReactNode; back?: ReactNode }) {
  return (
    <div className="mx-auto w-full max-w-[1500px] px-4 py-6 sm:px-6 lg:px-8">
      <div className="mb-5 flex flex-wrap items-center gap-x-4 gap-y-3">
        {back}
        <div className="min-w-0 flex-1">
          <h1 className="truncate text-2xl font-extrabold tracking-tight text-gray-900">{title}</h1>
          {subtitle && <p className="mt-0.5 text-sm text-gray-500">{subtitle}</p>}
        </div>
        {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
      </div>
      {children}
    </div>
  );
}

/** Filtre çubuğu */
export function Toolbar({ children }: { children: ReactNode }) {
  return <div className="mb-4 flex flex-wrap items-end gap-3">{children}</div>;
}
