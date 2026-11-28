import { useQuery } from '@tanstack/react-query';
import { BarChart3, Gift, Receipt, RefreshCw, Wallet } from 'lucide-react';
import { useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { Page } from '../components/Layout';
import { Button, Empty, ErrorState, ExportButton, Loading, Pagination, cn } from '../components/ui';
import { formatDate, formatDateTime, formatPrice } from '../lib/format';
import { repo } from '../lib/repo';

export default function PaymentsPage() {
  const [page, setPage] = useState(1);
  const navigate = useNavigate();
  const { data, isLoading, error, refetch } = useQuery({ queryKey: ['payments', page], queryFn: () => repo.payments(page) });

  return (
    <Page
      title="Ödemeler ve Uzatmalar"
      subtitle="Abonelik tahsilatları, ücretsiz deneme ve elle yapılan uzatmalar"
      actions={
        <>
          <Button icon={BarChart3} onClick={() => navigate('/analytics?tab=revenue')}>
            Gelir raporu
          </Button>
          <ExportButton base="odemeler" load={() => repo.export('payments')} />
          <Button icon={RefreshCw} onClick={() => refetch()}>
            Yenile
          </Button>
        </>
      }
    >
      {isLoading ? (
        <Loading />
      ) : error ? (
        <ErrorState error={error} onRetry={() => refetch()} />
      ) : !data?.items.length ? (
        <Empty icon={Receipt} title="Henüz kayıt yok" subtitle='Esnaf detayındaki "Süre ekle" ile yapılan uzatmalar burada listelenir.' />
      ) : (
        <div className="space-y-2.5">
          {data.items.map((p) => {
            const paid = p.amount > 0;
            return (
              <div key={p.id} className="flex items-center gap-3 rounded-xl border border-gray-200 bg-white p-3.5 shadow-card">
                <span className={cn('flex h-10 w-10 shrink-0 items-center justify-center rounded-full', paid ? 'bg-teal-50 text-teal-700' : 'bg-gray-100 text-gray-500')}>
                  {paid ? <Wallet size={18} /> : <Gift size={18} />}
                </span>
                <div className="min-w-0 flex-1">
                  {p.shop?.id ? (
                    <Link to={`/shops/${p.shop.id}`} className="font-bold text-gray-900 hover:underline">
                      {p.shop.name ?? 'İşletme'}
                    </Link>
                  ) : (
                    <span className="font-bold text-gray-900">{p.shop?.name ?? 'İşletme'}</span>
                  )}
                  <div className="text-[13px] text-gray-500">
                    {[p.coveredFrom && p.coveredTo ? `${formatDate(p.coveredFrom)} → ${formatDate(p.coveredTo)}` : null, p.note].filter(Boolean).join(' · ')}
                  </div>
                </div>
                <div className="shrink-0 text-right">
                  <div className="text-[15px] font-extrabold text-gray-900">{paid ? formatPrice(p.amount) : 'Ücretsiz'}</div>
                  {p.paidAt && <div className="text-xs text-gray-500">{formatDateTime(p.paidAt)}</div>}
                </div>
              </div>
            );
          })}
          <Pagination page={data.page} total={data.total} hasMore={data.hasMore} onPage={setPage} />
        </div>
      )}
    </Page>
  );
}
