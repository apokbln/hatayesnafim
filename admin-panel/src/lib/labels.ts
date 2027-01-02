import type { AdminRole, Audience, CampaignStatus, Channel, Perm, PrivacyKind, PrivacyStatus, Segment, ShopStatus, UserRole } from './types';

/** Yetki tablosu — veritabanındaki private.has_perm ile aynı */
export function can(role: AdminRole | null | undefined, perm: Perm): boolean {
  const r = role ?? 'super';
  if (perm === 'any') return true;
  if (perm === 'moderation') return r === 'super' || r === 'moderator';
  if (perm === 'finance') return r === 'super' || r === 'accountant';
  return r === 'super';
}

export const adminRoleLabel = (r?: AdminRole | null) => (r === 'moderator' ? 'Moderatör' : r === 'accountant' ? 'Muhasebe' : 'Süper Admin');
export const adminRoleDescription = (r?: AdminRole | null) =>
  r === 'moderator' ? 'Kampanyalar, onay kuyruğu ve şikayetler' : r === 'accountant' ? 'Ödemeler, abonelikler ve gelir raporları' : 'Tüm yetkiler';
export const ADMIN_ROLES: AdminRole[] = ['super', 'moderator', 'accountant'];

export const userRoleLabel = (r: UserRole) => (r === 'merchant' ? 'Esnaf' : r === 'admin' ? 'Admin' : 'Müşteri');

export const shopStatusLabel: Record<ShopStatus, string> = {
  pending: 'Onay bekliyor',
  approved: 'Onaylı',
  rejected: 'Reddedildi',
  suspended: 'Askıda',
};
export const shopStatusTone: Record<ShopStatus, Tone> = { pending: 'amber', approved: 'green', rejected: 'red', suspended: 'red' };

export const campaignStatusLabel: Record<CampaignStatus, string> = {
  active: 'Yayında',
  scheduled: 'Planlı',
  unpublished: 'Taslak',
  expired: 'Süresi doldu',
  hidden: 'Admin gizledi',
  pending_review: 'Onay bekliyor',
  rejected: 'Reddedildi',
};
export const campaignStatusTone: Record<CampaignStatus, Tone> = {
  active: 'green',
  scheduled: 'blue',
  unpublished: 'gray',
  expired: 'gray',
  hidden: 'red',
  pending_review: 'purple',
  rejected: 'red',
};

export type Tone = 'gray' | 'green' | 'red' | 'amber' | 'blue' | 'purple' | 'brand' | 'teal';

export const audienceLabel = (a: Audience | string) => (a === 'customers' ? 'Müşteriler' : a === 'merchants' ? 'Esnaflar' : 'Herkes');

export const SEGMENTS: { key: Segment; label: string }[] = [
  { key: 'customers', label: 'Müşteriler' },
  { key: 'merchants', label: 'Tüm esnaflar' },
  { key: 'all', label: 'Herkes' },
  { key: 'merchants_active', label: 'Aboneliği aktif esnaflar' },
  { key: 'merchants_expiring', label: 'Aboneliği 7 gün içinde bitecek' },
  { key: 'merchants_expired', label: 'Aboneliği bitmiş esnaflar' },
];
export const segmentLabel = (s: string) => SEGMENTS.find((x) => x.key === s)?.label ?? (s === 'digest' ? 'Müşteriler (kampanya özeti)' : s === 'new_shop' ? 'Müşteriler (yeni işletme duyurusu)' : s);

export const channelLabel = (c: Channel | string) => (c === 'email' ? 'E-posta' : c === 'sms' ? 'SMS' : 'Push bildirimi');

/** Bildirime / bannera dokununca açılabilecek uygulama sayfaları (mobil router yolları) */
export const APP_ROUTES: { value: string; label: string; audience: 'customers' | 'merchants' }[] = [
  { value: '/', label: 'Ana sayfa', audience: 'customers' },
  { value: '/shops', label: 'Esnaflar listesi', audience: 'customers' },
  { value: '/map', label: 'Harita', audience: 'customers' },
  { value: '/favorites', label: 'Kaydettiklerim / takip ettiklerim', audience: 'customers' },
  { value: '/alerts', label: 'Fırsat alarmları', audience: 'customers' },
  { value: '/account', label: 'Hesabım', audience: 'customers' },
  { value: '/faq', label: 'Sık sorulan sorular', audience: 'customers' },
  { value: '/merchant/campaigns', label: 'Esnaf: Kampanyalarım', audience: 'merchants' },
  { value: '/merchant/subscription', label: 'Esnaf: Abonelik', audience: 'merchants' },
  { value: '/merchant/stats', label: 'Esnaf: İstatistikler', audience: 'merchants' },
  { value: '/merchant/shop', label: 'Esnaf: İşletme bilgileri', audience: 'merchants' },
];
export const routeLabel = (r?: string | null) => APP_ROUTES.find((x) => x.value === (r || '/'))?.label ?? r ?? 'Ana sayfa';

export const privacyKindLabel: Record<PrivacyKind, string> = {
  access: 'Bilgi talebi (verilerim işleniyor mu?)',
  export: 'Verilerimin bir kopyası',
  deletion: 'Verilerimin silinmesi',
  correction: 'Düzeltme',
  objection: 'İtiraz',
  other: 'Diğer',
};
export const privacyStatusLabel: Record<PrivacyStatus, string> = {
  open: 'Yeni',
  in_progress: 'İşlemde',
  completed: 'Tamamlandı',
  rejected: 'Reddedildi',
};

/** İşlem kaydı eylemleri → Türkçe */
const AUDIT: Record<string, string> = {
  'shop.create': 'Esnaf hesabı açtı',
  'shop.approve': 'İşletmeyi onayladı',
  'shop.reject': 'Başvuruyu reddetti',
  'shop.suspend': 'İşletmeyi askıya aldı',
  'shop.reactivate': 'İşletmeyi yeniden açtı',
  'shop.update': 'İşletme bilgilerini düzenledi',
  'shop.verify': 'Doğrulama rozeti verdi',
  'shop.unverify': 'Doğrulama rozetini kaldırdı',
  'shop.subscription': 'Aboneliği güncelledi',
  'campaign.hide': 'Kampanyayı gizledi',
  'campaign.unhide': 'Kampanyayı görünür yaptı',
  'campaign.delete': 'Kampanyayı sildi',
  'campaign.approve': 'Kampanyayı onayladı',
  'campaign.approve_bulk': 'Kampanyaları toplu onayladı',
  'campaign.reject': 'Kampanyayı reddetti',
  'campaign.feature': 'Kampanyayı vitrine aldı',
  'campaign.unfeature': 'Kampanyayı vitrinden kaldırdı',
  'report.resolved': 'Şikayeti kapattı (gereği yapıldı)',
  'report.dismissed': 'Şikayeti haksız buldu',
  'report.open': 'Şikayeti yeniden açtı',
  'config.update': 'Uygulama ayarlarını değiştirdi',
  'system.reset_demo': 'Demo verisini sildi',
  'maintenance.on': 'Bakım modunu AÇTI',
  'maintenance.off': 'Bakım modunu kapattı',
  'lookup.save': 'Liste kaydını kaydetti',
  'lookup.delete': 'Liste kaydını sildi',
  'lookup.reorder': 'Liste sırasını değiştirdi',
  'banner.save': 'Banner kaydetti',
  'banner.delete': 'Banner sildi',
  'announcement.save': 'Duyuru kaydetti',
  'announcement.delete': 'Duyuru sildi',
  'content.reorder': 'İçerik sırasını değiştirdi',
  'legal.save': 'Yasal metni düzenledi',
  'legal.publish': 'Yasal metni yeni sürüm olarak yayınladı',
  'legal.delete': 'Yasal metni sildi',
  'faq.save': 'SSS kaydetti',
  'faq.delete': 'SSS sildi',
  'flag.on': 'Özelliği açtı',
  'flag.off': 'Özelliği kapattı',
  'flag.delete': 'Özellik anahtarını sildi',
  'template.save': 'Mesaj şablonu kaydetti',
  'template.delete': 'Mesaj şablonu sildi',
  'message.send': 'Mesaj gönderdi',
  'message.schedule': 'Mesaj zamanladı',
  'message.cancel': 'Zamanlanmış mesajı iptal etti',
  'user.role': 'Yönetici rolünü değiştirdi',
  'user.create_admin': 'Yönetici hesabı açtı',
  'user.reset_password': 'Geçici şifre atadı',
  'user.activate': 'Hesabı aktifleştirdi',
  'user.deactivate': 'Hesabı devre dışı bıraktı',
  'user.delete': 'Hesabı sildi (KVKK)',
  'privacy.open': 'KVKK başvurusunu yeniden açtı',
  'privacy.in_progress': 'KVKK başvurusunu işleme aldı',
  'privacy.completed': 'KVKK başvurusunu tamamladı',
  'privacy.rejected': 'KVKK başvurusunu reddetti',
  'privacy.export': 'Kişisel verileri dışa aktardı',
};

export function auditLabel(a: string): string {
  if (AUDIT[a]) return AUDIT[a];
  if (a.startsWith('export.')) return `Rapor indirdi (${a.slice(7)})`;
  return a;
}

export const AUDIT_GROUPS: { value: string; label: string }[] = [
  { value: '', label: 'Tüm işlemler' },
  { value: 'shop.', label: 'Esnaflar' },
  { value: 'campaign.', label: 'Kampanyalar' },
  { value: 'report.', label: 'Şikayetler' },
  { value: 'config', label: 'Ayarlar' },
  { value: 'maintenance', label: 'Bakım modu' },
  { value: 'lookup', label: 'Listeler' },
  { value: 'flag', label: 'Özellik anahtarları' },
  { value: 'banner', label: 'Bannerlar' },
  { value: 'announcement', label: 'Duyurular' },
  { value: 'legal', label: 'Yasal metinler' },
  { value: 'faq', label: 'SSS' },
  { value: 'message', label: 'Mesajlar' },
  { value: 'template', label: 'Şablonlar' },
  { value: 'user.', label: 'Kullanıcılar' },
  { value: 'privacy.', label: 'KVKK' },
  { value: 'export.', label: 'Dışa aktarma' },
];
