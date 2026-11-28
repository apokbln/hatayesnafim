import { KeyRound, LogOut } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { useNavigate } from 'react-router-dom';
import { toast } from 'sonner';
import { useAuth } from '../auth/AuthProvider';
import { Page } from '../components/Layout';
import { Alert, Button, Card, Field, Input } from '../components/ui';
import { ApiError, errorMessage } from '../lib/api';

export default function PasswordPage() {
  const { user, changePassword, logout } = useAuth();
  const navigate = useNavigate();
  const forced = !!user?.mustChangePassword;
  const [current, setCurrent] = useState('');
  const [next, setNext] = useState('');
  const [again, setAgain] = useState('');
  const [busy, setBusy] = useState(false);
  const [errors, setErrors] = useState<Record<string, string>>({});

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const err: Record<string, string> = {};
    if (!current) err.currentPassword = forced ? 'Size verilen geçici şifreyi girin' : 'Mevcut şifrenizi girin';
    if (next.length < 8) err.newPassword = 'Şifre en az 8 karakter olmalı';
    else if (!/[A-Za-zÇĞİÖŞÜçğıöşü]/.test(next) || !/\d/.test(next)) err.newPassword = 'Şifre harf ve rakam içermeli';
    if (again !== next) err.again = 'Şifreler eşleşmiyor';
    setErrors(err);
    if (Object.keys(err).length) return;
    setBusy(true);
    try {
      await changePassword(current, next);
      toast.success('Şifreniz değiştirildi');
      navigate('/', { replace: true });
    } catch (ex) {
      if (ex instanceof ApiError && Object.keys(ex.fields).length) setErrors(ex.fields);
      else toast.error(errorMessage(ex));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Page
      title="Şifre değiştir"
      subtitle={forced ? 'Devam etmek için kendi şifrenizi belirleyin' : 'Diğer cihazlardaki oturumlarınız kapatılır'}
      actions={
        forced ? (
          <Button icon={LogOut} variant="ghost" onClick={() => logout()}>
            Çıkış yap
          </Button>
        ) : undefined
      }
    >
      <div className="max-w-lg">
        {forced && (
          <div className="mb-4">
            <Alert tone="amber" icon={KeyRound}>
              Hesabınıza geçici bir şifre atandı. Güvenliğiniz için yeni bir şifre belirlemeden panele devam edemezsiniz.
            </Alert>
          </div>
        )}
        <Card>
          <form onSubmit={submit} className="space-y-4">
            <Field label={forced ? 'Geçici şifre' : 'Mevcut şifre'} error={errors.currentPassword}>
              <Input type="password" autoComplete="current-password" value={current} onChange={(e) => setCurrent(e.target.value)} />
            </Field>
            <Field label="Yeni şifre" error={errors.newPassword} hint="En az 8 karakter; harf ve rakam içermeli">
              <Input type="password" autoComplete="new-password" value={next} onChange={(e) => setNext(e.target.value)} />
            </Field>
            <Field label="Yeni şifre (tekrar)" error={errors.again}>
              <Input type="password" autoComplete="new-password" value={again} onChange={(e) => setAgain(e.target.value)} />
            </Field>
            <Button type="submit" variant="primary" loading={busy} icon={KeyRound}>
              Şifreyi değiştir
            </Button>
          </form>
        </Card>
      </div>
    </Page>
  );
}
