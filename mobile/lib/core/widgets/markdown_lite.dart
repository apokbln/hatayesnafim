import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// Yasal metinler / SSS için sade biçim çözümleyici (harici paket yok).
/// Desteklenen: "## " / "### " başlık, "- " madde, "1. " numaralı madde, "> " kutu,
/// "| a | b |" tablo satırları (ilk satır başlık), **kalın**, boş satırla ayrılan paragraflar.
class MarkdownLite extends StatelessWidget {
  const MarkdownLite(this.text, {super.key});

  final String text;

  static final _bold = RegExp(r'\*\*(.+?)\*\*');
  static final _numbered = RegExp(r'^(\d+)\.\s+(.*)$');

  static List<InlineSpan> _inline(String s, TextStyle base) {
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in _bold.allMatches(s)) {
      if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start)));
      spans.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w800)));
      last = m.end;
    }
    if (last < s.length) spans.add(TextSpan(text: s.substring(last)));
    return spans;
  }

  Widget _rich(String s, TextStyle style) => Text.rich(TextSpan(style: style, children: _inline(s, style)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium!.copyWith(height: 1.55, fontSize: 14.5, color: AppColors.ink);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final out = <Widget>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i].trimRight();
      final t = line.trim();
      if (t.isEmpty) {
        i++;
        continue;
      }
      if (t.startsWith('### ')) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: _rich(t.substring(4), body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w800)),
          ),
        );
        i++;
      } else if (t.startsWith('## ') || t.startsWith('# ')) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 6),
            child: _rich(t.substring(t.indexOf(' ') + 1), body.copyWith(fontSize: 17.5, fontWeight: FontWeight.w900)),
          ),
        );
        i++;
      } else if (t.startsWith('> ')) {
        final buf = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          buf.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        out.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.brand.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
              border: Border(left: BorderSide(color: AppColors.brand.withValues(alpha: 0.7), width: 3)),
            ),
            child: _rich(buf.join(' '), body),
          ),
        );
      } else if (t.startsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          final r = lines[i].trim();
          final cells = r.substring(1, r.endsWith('|') ? r.length - 1 : r.length).split('|').map((c) => c.trim()).toList();
          // "| --- | --- |" ayırıcı satırı atlanır
          if (!cells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c))) rows.add(cells);
          i++;
        }
        out.add(_Table(rows: rows, style: body, rich: _rich));
      } else if (t.startsWith('- ') || t.startsWith('* ')) {
        while (i < lines.length && (lines[i].trim().startsWith('- ') || lines[i].trim().startsWith('* '))) {
          out.add(
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 3, bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 9, right: 10),
                    child: Container(width: 5, height: 5, decoration: BoxDecoration(color: AppColors.inkSoft, shape: BoxShape.circle)),
                  ),
                  Expanded(child: _rich(lines[i].trim().substring(2), body)),
                ],
              ),
            ),
          );
          i++;
        }
      } else if (_numbered.hasMatch(t)) {
        while (i < lines.length && _numbered.hasMatch(lines[i].trim())) {
          final m = _numbered.firstMatch(lines[i].trim())!;
          out.add(
            Padding(
              padding: const EdgeInsets.only(left: 2, top: 3, bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 24, child: Text('${m.group(1)}.', style: body.copyWith(fontWeight: FontWeight.w800))),
                  Expanded(child: _rich(m.group(2)!, body)),
                ],
              ),
            ),
          );
          i++;
        }
      } else {
        final buf = <String>[];
        while (i < lines.length) {
          final x = lines[i].trim();
          if (x.isEmpty ||
              x.startsWith('#') ||
              x.startsWith('>') ||
              x.startsWith('|') ||
              x.startsWith('- ') ||
              x.startsWith('* ') ||
              _numbered.hasMatch(x))
            break;
          buf.add(x);
          i++;
        }
        out.add(Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: _rich(buf.join(' '), body)));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

class _Table extends StatelessWidget {
  const _Table({required this.rows, required this.style, required this.rich});

  final List<List<String>> rows;
  final TextStyle style;
  final Widget Function(String, TextStyle) rich;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    final small = style.copyWith(fontSize: 13, height: 1.4);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (ri, r) in rows.indexed)
            Container(
              decoration: BoxDecoration(
                color: ri == 0 && rows.length > 1 ? AppColors.surfaceAlt : null,
                border: ri == 0 ? null : Border(top: BorderSide(color: AppColors.line)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var c = 0; c < cols; c++) ...[
                      if (c > 0) VerticalDivider(width: 1, color: AppColors.line),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: rich(
                            c < r.length ? r[c] : '',
                            ri == 0 && rows.length > 1 ? small.copyWith(fontWeight: FontWeight.w800) : small,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
