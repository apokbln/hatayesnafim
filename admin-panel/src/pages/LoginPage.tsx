import { Eye, EyeOff, LogIn } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { Navigate, useLocation } from 'react-router-dom';
import appIcon from '../app_icon.png';
import { useAuth } from '../auth/AuthProvider';
import { Alert, Button, Field, Input, Loading } from '../components/ui';
import { errorMessage } from '../lib/api';

export default function LoginPage() {
  const { status, login } = useAuth();
  const location = useLocation();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [show, setShow] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (status === 'loading') return <Loading className="min-h-screen" />;
  if (status === 'ready') {
    const from = (location.state as { from?: string } | null)?.from;
    return <Navigate to={from && from !== '/login' ? from : '/'} replace />;
  }

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) return setError('Geçerli bir e-posta girin');
    if (!password) return setError('Şifrenizi girin');
    setBusy(true);
    try {
      await login(email, password);
    } catch (err) {
      setError(errorMessage(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="grid min-h-screen lg:grid-cols-2">
      <div className="relative hidden overflow-hidden bg-sidebar lg:flex lg:flex-col lg:justify-between lg:p-12">
        <div className="absolute -right-24 -top-24 h-96 w-96 rounded-full bg-brand-600/20 blur-3xl" />
        <div className="absolute -bottom-32 -left-16 h-96 w-96 rounded-full bg-brand-500/10 blur-3xl" />
        <div className="relative flex items-center gap-3">
          <img src={appIcon} alt="" className="h-11 w-11 rounded-xl" />
          <span className="text-lg font-extrabold text-white">Hatay Mobil Esnafım</span>
        </div>
        <div className="relative">
          <h1 className="text-4xl font-extrabold leading-tight tracking-tight text-white">
            Mahallenin fırsatlarını
            <br />
            <span className="text-brand-500">tek yerden yönetin.</span>
          </h1>
          <p className="mt-4 max-w-md text-gray-400">
            Esnaf başvuruları, kampanya onayları, vitrin, bildirimler, abonelikler ve raporlar — hepsi bu panelde.
          </p>
        </div>
        <p className="relative text-xs text-gray-500">© {new Date().getFullYear()} Hatay Mobil Esnafım · Yalnızca yetkili yöneticiler</p>
      </div>

      <div className="flex items-center justify-center bg-white px-6 py-12">
        <form onSubmit={submit} className="w-full max-w-sm">
          <img src={appIcon} alt="" className="mb-6 h-12 w-12 rounded-xl lg:hidden" />
          <h2 className="text-2xl font-extrabold tracking-tight text-gray-900">Yönetim Paneli</h2>
          <p className="mt-1 text-sm text-gray-500">Devam etmek için yönetici hesabınızla giriş yapın.</p>

          <div className="mt-8 space-y-4">
            {error && <Alert tone="red">{error}</Alert>}
            <Field label="E-posta">
              <Input type="email" autoComplete="username" autoFocus value={email} onChange={(e) => setEmail(e.target.value)} placeholder="ornek@hatayesnafim.com" />
            </Field>
            <Field label="Şifre">
              <div className="relative">
                <Input type={show ? 'text' : 'password'} autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} className="pr-10" />
                <button type="button" onClick={() => setShow((s) => !s)} className="absolute right-2 top-1/2 -translate-y-1/2 p-1 text-gray-400 hover:text-gray-700" aria-label="Şifreyi göster">
                  {show ? <EyeOff size={17} /> : <Eye size={17} />}
                </button>
              </div>
            </Field>
            <Button type="submit" variant="primary" icon={LogIn} loading={busy} className="w-full">
              Giriş yap
            </Button>
          </div>
          <p className="mt-6 text-xs text-gray-500">Şifrenizi unuttuysanız başka bir süper admin size geçici şifre atayabilir.</p>
        </form>
      </div>
    </div>
  );
}
