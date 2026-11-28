import { useQuery } from '@tanstack/react-query';
import { Download, EllipsisVertical, KeyRound, ShieldCheck, Trash2, UserCog, UserPlus, Users } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { toast } from 'sonner';
import { useAuth } from '../auth/AuthProvider';
import { Page, Toolbar } from '../components/Layout';
import { TempPasswordModal } from '../components/modals';
import {
  Avatar,
  Badge,
  Button,
  Card,
  Empty,
  ErrorState,
  ExportButton,
  Field,
  Input,
  Loading,
  Modal,
  Pagination,
  SearchInput,
  Segmented,
  Switch,
  cn,
  runAction,
  useDialogs,
} from '../components/ui';
import { ApiError, errorMessage } from '../lib/api';
import { downloadJson } from '../lib/download';
import { formatDate, formatDateTime, formatPhone, timeAgo } from '../lib/format';
import { useInvalidate } from '../lib/hooks';
import { ADMIN_ROLES, adminRoleDescription, adminRoleLabel, userRoleLabel } from '../lib/labels';
import { repo } from '../lib/repo';
import type { AdminRole, AppUser, UserRole } from '../lib/types';

type RoleFilter = UserRole | 'all';
type TempPwd = { name: string; email: string; password: string; phone?: string | null };

const roleTone = (r: UserRole) => (r === 'admin' ? 'red' : r === 'merchant' ? 'blue' : 'gray') as 'red' | 'blue' | 'gray';

export default function UsersPage() {
  const [params] = useSearchParams();
  const initialRole = params.get('role');
  const [role, setRole] = useState<RoleFilter>(initialRole === 'customer' || initialRole === 'merchant' || initialRole === 'admin' ? initialRole : 'all');
  const [q, setQ] = useState('');
  const [page, setPage] = useState(1);
  const [temp, setTemp] = useState<TempPwd | null>(null);
  const [roleUser, setRoleUser] = useState<AppUser | null>(null);
  const [creating, setCreating] = useState(false);
  const invalidate = useInvalidate();

  useEffect(() => setPage(1), [role, q]);

  const query = useQuery({
    queryKey: ['users', role, q, page],
    queryFn: () => repo.users(role === 'all' ? null : role, q, page),
    placeholderData: (prev) => prev,
  });

  return (
    <Page
      title="Kullanıcılar ve Yöneticiler"
      subtitle="Müşteri, esnaf ve yönetici hesapları; roller, geçici şifre ve KVKK işlemleri"
      actions={
        <>
          <ExportButton base="kullanicilar" load={() => repo.export('users')} />
          <Button variant="primary" icon={UserPlus} onClick={() => setCreating(true)}>
            Yönetici ekle
          </Button>
        </>
      }
    >
      <Toolbar>
        <Segmented<RoleFilter>
          value={role}
          onChange={setRole}
          options={[
            { value: 'all', label: 'Tümü' },
            { value: 'customer', label: 'Müşteri' },
            { value: 'merchant', label: 'Esnaf' },
            { value: 'admin', label: 'Admin' },
          ]}
        />
        <SearchInput value={q} onSearch={setQ} placeholder="Ad, e-posta veya telefon" className="w-full sm:w-80" />
      </Toolbar>

      <Card padded={false}>
        {query.isLoading ? (
          <Loading />
        ) : query.error ? (
          <ErrorState error={query.error} onRetry={() => query.refetch()} />
        ) : !query.data?.items.length ? (
          <Empty icon={Users} title="Kullanıcı bulunamadı" />
        ) : (
          <>
            <ul className="divide-y divide-gray-100">
              {query.data.items.map((u) => (
                <UserRow
                  key={u.id}
                  user={u}
                  onTemp={setTemp}
                  onRole={setRoleUser}
                  onChanged={() => invalidate('users', 'dashboard')}
                />
              ))}
            </ul>
            <div className="px-4 pb-3">
              <Pagination page={query.data.page} total={query.data.total} hasMore={query.data.hasMore} onPage={setPage} />
            </div>
          </>
        )}
      </Card>

      {roleUser && <RoleModal user={roleUser} onClose={() => setRoleUser(null)} onSaved={() => invalidate('users')} />}
      {creating && (
        <CreateAdminModal
          onClose={() => setCreating(false)}
          onCreated={(t) => {
            setCreating(false);
            setTemp(t);
            invalidate('users');
          }}
        />
      )}
      <TempPasswordModal data={temp} onClose={() => setTemp(null)} />
    </Page>
  );
}

function UserRow({ user: u, onTemp, onRole, onChanged }: { user: AppUser; onTemp: (t: TempPwd) => void; onRole: (u: AppUser) => void; onChanged: () => void }) {
  const { user: me } = useAuth();
  const { confirm, prompt } = useDialogs();
  const isSelf = me?.id === u.id;
  const [menu, setMenu] = useState(false);
  const [busy, setBusy] = useState(false);
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!menu) return;
    const close = (e: MouseEvent) => !ref.current?.contains(e.target as Node) && setMenu(false);
    document.addEventListener('mousedown', close);
    return () => document.removeEventListener('mousedown', close);
  }, [menu]);

  const toggleActive = async (v: boolean) => {
    if (!v) {
      const ok = await confirm({
        title: 'Hesap devre dışı bırakılsın mı?',
        message: `${u.name} artık giriş yapamayacak ve tüm oturumları kapanacak.${u.role === 'merchant' ? ' İşletmesi ve kampanyaları yayından kalkar.' : ''}`,
        confirmLabel: 'Devre dışı bırak',
        danger: true,
      });
      if (!ok) return;
    }
    setBusy(true);
    if (await runAction(() => repo.setUserActive(u.id, v), v ? 'Hesap aktifleştirildi' : 'Hesap devre dışı bırakıldı')) onChanged();
    setBusy(false);
  };

  const resetPassword = async () => {
    setMenu(false);
    const ok = await confirm({
      title: 'Geçici şifre ata',
      message: `${u.name} için yeni bir geçici şifre üretilecek. Mevcut şifresi ve tüm oturumları geçersiz olacak; ilk girişte kendi şifresini belirleyecek.`,
      confirmLabel: 'Şifre üret',
    });
    if (!ok) return;
    try {
      const password = await repo.resetPassword(u.id);
      onTemp({ name: u.name, email: u.email, password, phone: u.phone });
      onChanged();
    } catch (e) {
      toast.error(errorMessage(e));
    }
  };

  const exportData = async () => {
    setMenu(false);
    try {
      const data = await repo.exportUserData(u.id);
      downloadJson('kullanici-verisi', data);
      toast.success('Kişisel veriler indirildi (JSON)');
    } catch (e) {
      toast.error(errorMessage(e));
    }
  };

  const deleteUser = async () => {
    setMenu(false);
    const typed = await prompt({
      title: 'Hesabı kalıcı olarak sil (KVKK)',
      label: `Onaylamak için kullanıcının e-posta adresini yazın: ${u.email}`,
      hint: `${u.role === 'merchant' ? 'İşletme, tüm kampanyalar ve görseller de silinir. ' : ''}Ödeme kayıtları yasal süre boyunca saklanır. Bu işlem geri alınamaz.`,
      confirmLabel: 'Kalıcı olarak sil',
      minLength: 3,
    });
    if (typed == null) return;
    if (typed.trim().toLowerCase() !== u.email.toLowerCase()) {
      toast.error('E-posta adresi eşleşmedi; hesap silinmedi');
      return;
    }
    if (await runAction(() => repo.deleteUser(u.id), 'Hesap ve ilişkili veriler silindi')) onChanged();
  };

  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-2 px-4 py-3 sm:flex-nowrap">
      <Avatar name={u.name} size={40} />
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-2">
          <span className={cn('truncate font-semibold', u.isActive ? 'text-gray-900' : 'text-gray-400')}>{u.name}</span>
          <Badge tone={roleTone(u.role)}>{userRoleLabel(u.role)}</Badge>
          {u.role === 'admin' && (
            <Badge tone="purple" icon={ShieldCheck}>
              {adminRoleLabel(u.adminRole)}
            </Badge>
          )}
          {isSelf && <Badge tone="brand">Siz</Badge>}
          {u.mustChangePassword && <Badge tone="amber">Geçici şifre</Badge>}
          {!u.isActive && <Badge tone="red">Devre dışı</Badge>}
        </div>
        <div className="mt-0.5 truncate text-[13px] text-gray-500">
          {u.email}
          {u.phone ? ` · ${formatPhone(u.phone)}` : ''}
        </div>
      </div>
      <div className="hidden text-right text-xs text-gray-500 md:block">
        <div>Kayıt: {formatDate(u.createdAt)}</div>
        <div title={u.lastLoginAt ? formatDateTime(u.lastLoginAt) : undefined}>Son giriş: {u.lastLoginAt ? timeAgo(u.lastLoginAt) : '—'}</div>
      </div>
      <div className="ml-auto flex items-center gap-2" title={isSelf ? 'Kendi hesabınızı devre dışı bırakamazsınız' : u.isActive ? 'Aktif' : 'Devre dışı'}>
        <Switch checked={u.isActive} disabled={isSelf || busy} onChange={toggleActive} />
        <div ref={ref} className="relative">
          <button type="button" onClick={() => setMenu((m) => !m)} className="rounded-lg p-1.5 text-gray-500 hover:bg-gray-100" aria-label="İşlemler">
            <EllipsisVertical size={18} />
          </button>
          {menu && (
            <div className="absolute right-0 top-full z-20 mt-1 w-60 overflow-hidden rounded-xl bg-white py-1 text-sm shadow-xl ring-1 ring-black/5">
              {!isSelf && <MenuItem icon={KeyRound} label="Geçici şifre ata" onClick={resetPassword} />}
              {u.role === 'admin' && !isSelf && (
                <MenuItem
                  icon={UserCog}
                  label="Rolü değiştir"
                  onClick={() => {
                    setMenu(false);
                    onRole(u);
                  }}
                />
              )}
              <MenuItem icon={Download} label="Verilerini indir (KVKK)" onClick={exportData} />
              {u.role !== 'admin' && <MenuItem icon={Trash2} label="Hesabı sil (KVKK)" danger onClick={deleteUser} />}
            </div>
          )}
        </div>
      </div>
    </li>
  );
}

function MenuItem({ icon: I, label, onClick, danger }: { icon: typeof KeyRound; label: string; onClick: () => void; danger?: boolean }) {
  return (
    <button type="button" onClick={onClick} className={cn('flex w-full items-center gap-2.5 px-4 py-2.5 text-left', danger ? 'text-red-600 hover:bg-red-50' : 'text-gray-700 hover:bg-gray-50')}>
      <I size={16} /> {label}
    </button>
  );
}

function RoleCards({ value, onChange }: { value: AdminRole; onChange: (r: AdminRole) => void }) {
  return (
    <div className="space-y-2">
      {ADMIN_ROLES.map((r) => (
        <label
          key={r}
          className={cn(
            'flex cursor-pointer items-start gap-3 rounded-xl p-3 ring-1 ring-inset transition',
            value === r ? 'bg-brand-50 ring-brand-500' : 'ring-gray-200 hover:bg-gray-50',
          )}
        >
          <input type="radio" name="admin-role" checked={value === r} onChange={() => onChange(r)} className="mt-0.5 h-4 w-4 border-gray-300 text-brand-600 focus:ring-brand-500" />
          <span>
            <span className="block text-sm font-semibold text-gray-900">{adminRoleLabel(r)}</span>
            <span className="block text-[12.5px] text-gray-500">{adminRoleDescription(r)}</span>
          </span>
        </label>
      ))}
    </div>
  );
}

function RoleModal({ user, onClose, onSaved }: { user: AppUser; onClose: () => void; onSaved: () => void }) {
  const [role, setRole] = useState<AdminRole>(user.adminRole ?? 'super');
  const [busy, setBusy] = useState(false);
  const save = async () => {
    setBusy(true);
    const ok = await runAction(() => repo.setAdminRole(user.id, role), 'Rol güncellendi');
    setBusy(false);
    if (ok) {
      onSaved();
      onClose();
    }
  };
  return (
    <Modal
      open
      onClose={onClose}
      title={`Yönetici rolü: ${user.name}`}
      size="sm"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" loading={busy} disabled={role === user.adminRole} onClick={save}>
            Kaydet
          </Button>
        </>
      }
    >
      <RoleCards value={role} onChange={setRole} />
      <p className="mt-3 text-xs text-gray-500">Yeni rol, yöneticinin paneli bir sonraki yenilemesinde geçerli olur.</p>
    </Modal>
  );
}

function CreateAdminModal({ onClose, onCreated }: { onClose: () => void; onCreated: (t: TempPwd) => void }) {
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [role, setRole] = useState<AdminRole>('moderator');
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const save = async () => {
    const errs: Record<string, string> = {};
    if (name.trim().length < 2) errs.name = 'Ad soyad en az 2 karakter olmalı';
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email.trim())) errs.email = 'Geçerli bir e-posta girin';
    setErrors(errs);
    if (Object.keys(errs).length) return;
    setBusy(true);
    try {
      const password = await repo.createAdmin(name.trim(), email.trim().toLowerCase(), role);
      toast.success('Yönetici hesabı oluşturuldu');
      onCreated({ name: name.trim(), email: email.trim().toLowerCase(), password });
    } catch (e) {
      if (e instanceof ApiError) setErrors(e.fields);
      toast.error(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal
      open
      onClose={onClose}
      title="Yönetici ekle"
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Vazgeç
          </Button>
          <Button variant="primary" icon={UserPlus} loading={busy} onClick={save}>
            Yöneticiyi oluştur
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Ad Soyad" error={errors.name}>
            <Input autoFocus value={name} maxLength={80} onChange={(e) => setName(e.target.value)} />
          </Field>
          <Field label="E-posta (giriş için)" error={errors.email}>
            <Input type="email" value={email} onChange={(e) => setEmail(e.target.value)} />
          </Field>
        </div>
        <Field label="Rol">
          <RoleCards value={role} onChange={setRole} />
        </Field>
        <p className="text-xs text-gray-500">Sistem geçici bir şifre üretir; yönetici ilk girişte kendi şifresini belirler.</p>
      </div>
    </Modal>
  );
}
