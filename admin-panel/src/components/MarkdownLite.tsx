import { Fragment, type ReactNode } from 'react';

/**
 * Yasal metinler ve SSS için sade biçimlendirme (mobil uygulamadaki MarkdownLite ile aynı kurallar):
 *   "## " / "### " başlık · "- " madde · "1. " numaralı · "> " kutu · "| a | b |" tablo (ilk satır başlık) · **kalın** · boş satır = paragraf
 */
function inline(text: string): ReactNode[] {
  return text.split(/(\*\*[^*]+\*\*)/g).map((part, i) =>
    part.startsWith('**') && part.endsWith('**') ? <strong key={i}>{part.slice(2, -2)}</strong> : <Fragment key={i}>{part}</Fragment>,
  );
}

export function MarkdownLite({ text }: { text: string }) {
  const lines = (text ?? '').replace(/\r/g, '').split('\n');
  const out: ReactNode[] = [];
  let i = 0;
  let key = 0;
  while (i < lines.length) {
    const line = lines[i].trimEnd();
    if (!line.trim()) {
      i++;
      continue;
    }
    if (line.startsWith('### ')) {
      out.push(<h4 key={key++} className="mt-4 mb-1.5 font-bold text-gray-900">{inline(line.slice(4))}</h4>);
      i++;
    } else if (line.startsWith('## ')) {
      out.push(<h3 key={key++} className="mt-5 mb-2 text-[17px] font-extrabold text-gray-900">{inline(line.slice(3))}</h3>);
      i++;
    } else if (line.startsWith('# ')) {
      out.push(<h2 key={key++} className="mt-5 mb-2 text-xl font-extrabold text-gray-900">{inline(line.slice(2))}</h2>);
      i++;
    } else if (/^[-*] /.test(line)) {
      const items: string[] = [];
      while (i < lines.length && /^[-*] /.test(lines[i])) items.push(lines[i++].slice(2));
      out.push(
        <ul key={key++} className="my-2 list-disc space-y-1 pl-5">
          {items.map((t, j) => <li key={j}>{inline(t)}</li>)}
        </ul>,
      );
    } else if (/^\d+\. /.test(line)) {
      const items: string[] = [];
      while (i < lines.length && /^\d+\. /.test(lines[i])) items.push(lines[i++].replace(/^\d+\. /, ''));
      out.push(
        <ol key={key++} className="my-2 list-decimal space-y-1 pl-5">
          {items.map((t, j) => <li key={j}>{inline(t)}</li>)}
        </ol>,
      );
    } else if (line.startsWith('> ')) {
      const parts: string[] = [];
      while (i < lines.length && lines[i].startsWith('> ')) parts.push(lines[i++].slice(2));
      out.push(<div key={key++} className="my-3 rounded-lg border border-amber-200 bg-amber-50 px-4 py-3">{inline(parts.join(' '))}</div>);
    } else if (line.startsWith('|')) {
      const rows: string[][] = [];
      while (i < lines.length && lines[i].trim().startsWith('|')) {
        const cells = lines[i].trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());
        if (!cells.every((c) => /^:?-{2,}:?$/.test(c))) rows.push(cells);
        i++;
      }
      const [head, ...body] = rows;
      out.push(
        <div key={key++} className="my-3 overflow-x-auto rounded-lg border border-gray-200">
          <table className="min-w-full text-[13px]">
            <thead className="bg-gray-50">
              <tr>{head.map((c, j) => <th key={j} className="px-3 py-2 text-left font-semibold">{inline(c)}</th>)}</tr>
            </thead>
            <tbody className="divide-y divide-gray-100">
              {body.map((r, j) => (
                <tr key={j}>{r.map((c, k) => <td key={k} className="px-3 py-2 align-top">{inline(c)}</td>)}</tr>
              ))}
            </tbody>
          </table>
        </div>,
      );
    } else {
      const parts: string[] = [];
      while (i < lines.length && lines[i].trim() && !/^(#{1,3} |[-*] |\d+\. |> |\|)/.test(lines[i])) parts.push(lines[i++].trim());
      out.push(<p key={key++} className="my-2">{inline(parts.join(' '))}</p>);
    }
  }
  return <div className="text-[14px] leading-relaxed text-gray-700">{out}</div>;
}
