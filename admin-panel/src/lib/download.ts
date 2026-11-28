// CSV / JSON indirme (Excel'de Türkçe karakterlerle doğru açılır: UTF-8 BOM + noktalı virgül)

function download(filename: string, content: string, mime: string) {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  a.style.display = 'none';
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
}

/** "hatay-esnaflar-2026-11-29" */
export function exportName(base: string): string {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, '0');
  return `hatay-${base}-${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

export function downloadCsv(base: string, columns: string[], rows: unknown[][]) {
  const cell = (v: unknown) => {
    if (v == null) return '';
    let s = typeof v === 'number' ? String(v).replace('.', ',') : typeof v === 'object' ? JSON.stringify(v) : String(v);
    if (/[;"\n\r]/.test(s)) s = `"${s.replace(/"/g, '""')}"`;
    return s;
  };
  const lines = [columns.map(cell).join(';'), ...rows.map((r) => r.map(cell).join(';'))];
  download(`${exportName(base)}.csv`, '﻿' + lines.join('\r\n'), 'text/csv;charset=utf-8');
}

export function downloadJson(base: string, data: unknown) {
  download(`${exportName(base)}.json`, JSON.stringify(data, null, 2), 'application/json');
}
