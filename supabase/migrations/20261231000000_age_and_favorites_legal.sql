-- ============================================================================
-- Hatay Esnafım: yaş sınırı ve hesapta saklanan listeler (uygulama içi yasal metinler)
--   * Müşteri üyeliği 13+ (18 yaş altı veli izniyle), işletme üyeliği 18+. Üyeliksiz kullanımda yaş şartı yok.
--   * Kaydedilen kampanyaların üyelik hesabında saklandığı açıklanır (1.0.1).
--   * legal_version DEĞİŞMEZ: mevcut kullanıcılardan yeniden onay istenmez.
--   * Metin panelden elle değiştirilmiş ve eşleşmiyorsa hiçbir şey değiştirilmez, hata verir.
-- ============================================================================
begin;
do $do$
declare
  r record;
begin
  for r in select * from (values
    ('kosullar', $md$Hesap oluşturmak için 18 yaşını doldurmuş olmanız gerekir.$md$,
     $md$Müşteri hesabı oluşturmak için en az 13 yaşında olmanız gerekir; 18 yaşından küçükseniz velinizin izniyle üye olabilirsiniz. İşletme (Esnaf) hesabı oluşturmak için 18 yaşını doldurmuş olmanız gerekir.$md$),
    ('gizlilik', $md$Hesap oluşturmak için 18 yaşını doldurmuş olmak gerekir. 18 yaşından küçüklere ait olduğunu öğrendiğimiz hesaplar silinir.$md$,
     $md$Uygulama çocuklara yönelik değildir. Müşteri hesabı için en az 13 yaşında olmak gerekir; 18 yaşından küçükler velisinin izniyle üye olabilir. İşletme hesabı için 18 yaşını doldurmuş olmak gerekir. 13 yaşından küçüklere ait olduğunu veya veli izni bulunmadığını öğrendiğimiz hesaplar silinir. Veliler, çocuklarına ait hesabın silinmesini info.hatayesnafim@gmail.com adresinden isteyebilir.$md$),
    ('gizlilik', $md$| Takip ettiğiniz işletmeler ve fırsat alarmlarınız | Bir işletmeyi$md$,
     $md$| Kaydettiğiniz kampanyalar | Giriş yapmış olarak bir kampanyayı kaydettiğinizde | Listenizi hesabınızda saklamak ve başka bir cihazda giriş yaptığınızda geri getirmek. Giriş yapmadıysanız yalnızca cihazınızda saklanır. |
| Takip ettiğiniz işletmeler ve fırsat alarmlarınız | Bir işletmeyi$md$),
    ('kvkk', $md$takip ettiğiniz işletmeler, fırsat alarmı tercihleri;$md$,
     $md$takip ettiğiniz işletmeler, kaydettiğiniz kampanyalar (giriş yaptıysanız), fırsat alarmı tercihleri;$md$),
    ('kvkk', $md$takip ve alarm özelliklerinin çalışması$md$,
     $md$takip, kaydetme ve alarm özelliklerinin çalışması; listelerinizin başka bir cihazda geri getirilmesi$md$),
    ('kvkk', $md$Seçtiğiniz ilçe, kaydettiğiniz kampanyalar ve görünüm tercihleri yalnızca kendi cihazınızda saklanır.$md$,
     $md$Görünüm tercihleriniz yalnızca kendi cihazınızda saklanır. Kaydettiğiniz kampanyalar cihazınızda, giriş yaptıysanız hesabınızda da saklanır.$md$),
    ('kvkk', $md$Takip ettiğiniz işletmeler ve fırsat alarmları: Siz kaldırana$md$,
     $md$Takip ettiğiniz işletmeler, kaydettiğiniz kampanyalar ve fırsat alarmları: Siz kaldırana$md$),
    ('hesap-silme', $md$| Takip ettiğiniz işletmeler ve fırsat alarmlarınız | Silinir |$md$,
     $md$| Takip ettiğiniz işletmeler, kaydettiğiniz kampanyalar ve fırsat alarmlarınız | Silinir |$md$)
  ) v (doc, eski, yeni)
  loop
    update public.legal_docs set body = replace(body, r.eski, r.yeni), updated_at = now()
     where key = r.doc and strpos(body, r.eski) > 0;
    if not found then raise exception 'Metin bulunamadı (%): %', r.doc, left(r.eski, 60); end if;
  end loop;
end $do$;
commit;
