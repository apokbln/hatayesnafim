import { Area, AreaChart, Bar, BarChart, CartesianGrid, Legend, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { formatInt } from '../lib/format';

export const CHART_COLORS = { brand: '#c9481c', blue: '#2563eb', green: '#059669', purple: '#7c3aed', teal: '#0d9488', red: '#dc2626', amber: '#d97706' };

type Series = { key: string; label: string; color: string };

const compact = (v: number) => (v >= 1_000_000 ? `${(v / 1_000_000).toFixed(1)}M` : v >= 1000 ? `${(v / 1000).toFixed(v % 1000 ? 1 : 0)}B` : String(v));

/** Zaman serisi: çizgi/alan veya sütun */
export function TrendChart({
  data,
  xKey,
  series,
  bars,
  height = 260,
  format = formatInt,
  stacked,
}: {
  data: Record<string, unknown>[];
  xKey: string;
  series: Series[];
  bars?: boolean;
  height?: number;
  format?: (v: number) => string;
  stacked?: boolean;
}) {
  const common = (
    <>
      <CartesianGrid stroke="#eef0f3" vertical={false} />
      <XAxis dataKey={xKey} tickLine={false} axisLine={false} tick={{ fontSize: 11.5, fill: '#6b7280' }} minTickGap={18} />
      <YAxis tickLine={false} axisLine={false} tick={{ fontSize: 11.5, fill: '#6b7280' }} tickFormatter={compact} width={42} allowDecimals={false} />
      <Tooltip
        formatter={(v: number, name: string) => [format(Number(v)), name]}
        contentStyle={{ borderRadius: 10, border: '1px solid #e5e7eb', fontSize: 12.5, boxShadow: '0 4px 12px rgba(0,0,0,.06)' }}
        cursor={{ fill: 'rgba(0,0,0,.03)' }}
      />
      <Legend iconType="circle" iconSize={8} wrapperStyle={{ fontSize: 12.5 }} />
    </>
  );
  return (
    <div style={{ height }}>
      <ResponsiveContainer width="100%" height="100%">
        {bars ? (
          <BarChart data={data} margin={{ top: 8, right: 8, left: 0, bottom: 0 }}>
            {common}
            {series.map((s) => (
              <Bar key={s.key} dataKey={s.key} name={s.label} fill={s.color} radius={stacked ? 0 : [4, 4, 0, 0]} stackId={stacked ? 'a' : undefined} maxBarSize={36} />
            ))}
          </BarChart>
        ) : (
          <AreaChart data={data} margin={{ top: 8, right: 8, left: 0, bottom: 0 }}>
            <defs>
              {series.map((s) => (
                <linearGradient key={s.key} id={`g-${s.key}`} x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor={s.color} stopOpacity={0.22} />
                  <stop offset="100%" stopColor={s.color} stopOpacity={0} />
                </linearGradient>
              ))}
            </defs>
            {common}
            {series.map((s) => (
              <Area key={s.key} type="monotone" dataKey={s.key} name={s.label} stroke={s.color} strokeWidth={2.2} fill={`url(#g-${s.key})`} dot={false} activeDot={{ r: 4 }} />
            ))}
          </AreaChart>
        )}
      </ResponsiveContainer>
    </div>
  );
}

/** Yatay çubuklar (ilçe / kategori karşılaştırması) */
export function HBars({ items, color = CHART_COLORS.brand, max = 10, format = formatInt }: { items: { label: string; value: number }[]; color?: string; max?: number; format?: (v: number) => string }) {
  const list = items.slice(0, max);
  const top = Math.max(1, ...list.map((i) => i.value));
  if (!list.length) return <p className="text-sm text-gray-500">Veri yok</p>;
  return (
    <div className="space-y-2.5">
      {list.map((i) => (
        <div key={i.label} className="flex items-center gap-3 text-[13px]">
          <div className="w-32 shrink-0 truncate font-medium text-gray-700">{i.label}</div>
          <div className="h-2.5 flex-1 overflow-hidden rounded-full bg-gray-100">
            <div className="h-full rounded-full" style={{ width: `${(i.value / top) * 100}%`, background: color }} />
          </div>
          <div className="w-16 shrink-0 text-right font-bold tabular-nums">{format(i.value)}</div>
        </div>
      ))}
    </div>
  );
}
