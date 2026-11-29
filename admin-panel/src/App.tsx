import { lazy, Suspense, type ReactNode } from 'react';
import { BrowserRouter, Navigate, Route, Routes, useLocation } from 'react-router-dom';
import { useAuth } from './auth/AuthProvider';
import { Layout, routeAllowed } from './components/Layout';
import { Loading } from './components/ui';
import LoginPage from './pages/LoginPage';
import PasswordPage from './pages/PasswordPage';

const DashboardPage = lazy(() => import('./pages/DashboardPage'));
const AnalyticsPage = lazy(() => import('./pages/AnalyticsPage'));
const ShopsPage = lazy(() => import('./pages/ShopsPage'));
const ShopDetailPage = lazy(() => import('./pages/ShopDetailPage'));
const CampaignsPage = lazy(() => import('./pages/CampaignsPage'));
const ModerationPage = lazy(() => import('./pages/ModerationPage'));
const ReportsPage = lazy(() => import('./pages/ReportsPage'));
const ShowcasePage = lazy(() => import('./pages/ShowcasePage'));
const ContentPage = lazy(() => import('./pages/ContentPage'));
const NotificationsPage = lazy(() => import('./pages/NotificationsPage'));
const PaymentsPage = lazy(() => import('./pages/PaymentsPage'));
const UsersPage = lazy(() => import('./pages/UsersPage'));
const SettingsPage = lazy(() => import('./pages/SettingsPage'));
const PrivacyPage = lazy(() => import('./pages/PrivacyPage'));
const AuditPage = lazy(() => import('./pages/AuditPage'));
const ErrorsPage = lazy(() => import('./pages/ErrorsPage'));
const StoragePage = lazy(() => import('./pages/StoragePage'));

function Guard({ children }: { children: ReactNode }) {
  const { status, user } = useAuth();
  const loc = useLocation();
  if (status === 'loading') return <Loading className="min-h-screen" />;
  if (status !== 'ready' || !user) return <Navigate to="/login" replace state={{ from: loc.pathname + loc.search }} />;
  if (user.mustChangePassword && loc.pathname !== '/password') return <Navigate to="/password" replace />;
  if (!routeAllowed(loc.pathname, user.adminRole)) return <Navigate to="/" replace />;
  return <>{children}</>;
}

export default function App() {
  return (
    <BrowserRouter basename="/panel">
      <Routes>
        <Route path="/login" element={<LoginPage />} />
        <Route
          element={
            <Guard>
              <Layout />
            </Guard>
          }
        >
          {(
            [
              ['/', <DashboardPage />],
              ['/analytics', <AnalyticsPage />],
              ['/shops', <ShopsPage />],
              ['/shops/:id', <ShopDetailPage />],
              ['/campaigns', <CampaignsPage />],
              ['/moderation', <ModerationPage />],
              ['/reports', <ReportsPage />],
              ['/showcase', <ShowcasePage />],
              ['/content', <ContentPage />],
              ['/notifications', <NotificationsPage />],
              ['/payments', <PaymentsPage />],
              ['/users', <UsersPage />],
              ['/settings', <SettingsPage />],
              ['/privacy', <PrivacyPage />],
              ['/audit', <AuditPage />],
              ['/errors', <ErrorsPage />],
              ['/storage', <StoragePage />],
              ['/password', <PasswordPage />],
            ] as [string, ReactNode][]
          ).map(([path, el]) => (
            <Route key={path} path={path} element={<Suspense fallback={<Loading />}>{el}</Suspense>} />
          ))}
        </Route>
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </BrowserRouter>
  );
}
