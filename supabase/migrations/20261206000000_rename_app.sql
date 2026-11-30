-- ============================================================================
-- Hatay Esnafım — Uygulama adı değişikliği
-- "Hatay Mobil Esnafım" -> "Hatay Esnafım" (veritabanında saklanan metinler)
-- ============================================================================

update public.legal_docs
   set title = replace(title, 'Hatay Mobil Esnafım', 'Hatay Esnafım'),
       body  = replace(body,  'Hatay Mobil Esnafım', 'Hatay Esnafım')
 where title like '%Hatay Mobil Esnafım%'
    or body  like '%Hatay Mobil Esnafım%';

update public.push_templates
   set title = replace(title, 'Hatay Mobil Esnafım', 'Hatay Esnafım'),
       body  = replace(body,  'Hatay Mobil Esnafım', 'Hatay Esnafım')
 where title like '%Hatay Mobil Esnafım%'
    or body  like '%Hatay Mobil Esnafım%';
