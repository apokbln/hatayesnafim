// Yönetim paneli veri erişimi: her fonksiyon bir veritabanı RPC'si veya Edge Function çağrısıdır.
import { fn, page, removeImages, rpc } from './api';
import { type ImageKind, uploadImage } from './images';
import { isoDate } from './format';
import type {
  DemoCounts,
  AdminRole,
  Analytics,
  Announcement,
  AppConfig,
  AppUser,
  AudienceCounts,
  AuditEntry,
  Banner,
  Campaign,
  ClientError,
  Dashboard,
  ExportTable,
  Faq,
  Flag,
  LegalOverview,
  LookupKind,
  Lookups,
  ManagedShop,
  Meta,
  MessageLog,
  Payment,
  PrivacyRequest,
  PrivacyStatus,
  Report,
  RevenueReport,
  ShopDetail,
  Template,
  StorageOverview,
} from './types';

const s = (v?: string | null) => (v == null || v === '' ? null : v);

export type ShopQuery = { status?: string | null; subscription?: string | null; district?: string | null; q?: string; page: number };
export type CampaignQuery = {
  shopId?: string | null;
  hidden?: boolean | null;
  status?: string | null;
  q?: string;
  page: number;
  moderation?: string | null;
  featured?: boolean | null;
};

export const repo = {
  // ---- Genel ----
  meta: async (): Promise<Meta> => rpc<Meta>('get_meta'),
  me: (login = false) => rpc<{ user: AppUser }>('get_me', { p_login: login }),
  dashboard: () => rpc<Dashboard>('admin_dashboard'),
  analytics: (from: Date, to: Date) => rpc<Analytics>('admin_analytics', { p_from: isoDate(from), p_to: isoDate(to) }),
  revenue: (months: number) => rpc<RevenueReport>('admin_revenue_report', { p_months: months }),
  /** kind: shops | campaigns | payments | users | reports | audit | privacy | shop_stats */
  export: (kind: string, from?: Date | null, to?: Date | null) =>
    rpc<ExportTable>('admin_export', { p_kind: kind, p_from: from ? isoDate(from) : null, p_to: to ? isoDate(to) : null }),

  // ---- Esnaflar ----
  shops: (q: ShopQuery) =>
    page<ManagedShop>('admin_list_shops', {
      p_status: s(q.status),
      p_subscription: s(q.subscription),
      p_district: s(q.district),
      p_category: null,
      p_q: s(q.q),
      p_page: q.page,
      p_limit: 20,
    }),
  shop: (id: string) => rpc<ShopDetail>('admin_get_shop', { p_id: id }),
  /** body: { owner: {name,email,phone?}, shop: {...}, trialDays } → geçici şifre yalnızca burada döner */
  createShop: (body: Record<string, unknown>) => fn<{ shop: ManagedShop; temporaryPassword: string }>('admin', { action: 'create_shop', ...body }),
  updateShop: (id: string, body: Record<string, unknown>) => rpc<ManagedShop>('admin_update_shop', { p_id: id, p_body: body }),
  setShopVerified: (id: string, verified: boolean) => rpc('admin_set_shop_verified', { p_id: id, p_verified: verified }),
  approveShop: (id: string, trialDays: number) => rpc('admin_approve_shop', { p_id: id, p_trial_days: trialDays }),
  rejectShop: (id: string, reason: string) => rpc('admin_reject_shop', { p_id: id, p_reason: reason }),
  suspendShop: (id: string, reason: string) => rpc('admin_suspend_shop', { p_id: id, p_reason: reason }),
  reactivateShop: (id: string) => rpc('admin_reactivate_shop', { p_id: id }),
  updateSubscription: (id: string, o: { extendDays?: number | null; endsAt?: string | null; amount?: number | null; note?: string | null }) =>
    rpc('admin_update_subscription', {
      p_id: id,
      p_extend_days: o.extendDays ?? null,
      p_ends_at: o.endsAt ?? null,
      p_amount: o.amount ?? null,
      p_note: s(o.note),
    }),

  // ---- Kampanyalar / moderasyon / vitrin ----
  campaigns: (q: CampaignQuery) =>
    page<Campaign>('admin_list_campaigns', {
      p_shop_id: s(q.shopId),
      p_district: null,
      p_hidden: q.hidden ?? null,
      p_status: s(q.status),
      p_q: s(q.q),
      p_page: q.page,
      p_limit: 20,
      p_moderation: s(q.moderation),
      p_featured: q.featured ?? null,
    }),
  hideCampaign: (id: string, hidden: boolean) => rpc('admin_hide_campaign', { p_id: id, p_hidden: hidden }),
  deleteCampaign: async (id: string) => {
    const r = await rpc<{ orphanedImage: string | null }>('admin_delete_campaign', { p_id: id });
    await removeImages([r?.orphanedImage]);
  },
  moderateCampaign: (id: string, approve: boolean, note?: string | null) =>
    rpc<Campaign>('admin_moderate_campaign', { p_id: id, p_approve: approve, p_note: s(note) }),
  approveCampaigns: async (ids: string[]) => (await rpc<{ approved: number }>('admin_approve_campaigns', { p_ids: ids })).approved,
  /** kind: featured | sponsored | null (vitrinden kaldır) */
  featureCampaign: (id: string, kind: 'featured' | 'sponsored' | null, until?: string | null, rank = 0) =>
    rpc('admin_feature_campaign', { p_id: id, p_kind: kind, p_until: until ?? null, p_rank: rank }),
  featured: () => rpc<Campaign[]>('admin_list_featured'),
  /** Esnafa push (kampanya onay / red). Push ayarlı değilse sessizce geçer. */
  notifyShop: async (shopId: string, title: string, body: string, route = '/merchant/campaigns') => {
    try {
      await fn('push', { action: 'notify_shop', shopId, title, body, route });
    } catch {
      /* önemsiz */
    }
  },

  banners: () => rpc<Banner[]>('admin_list_banners'),
  saveBanner: async (id: string | null, body: Record<string, unknown>) => {
    const r = await rpc<{ orphanedImage: string | null }>('admin_save_banner', { p_id: id, p_body: body });
    await removeImages([r?.orphanedImage]);
  },
  deleteBanner: async (id: string) => {
    const r = await rpc<{ orphanedImage: string | null }>('admin_delete_banner', { p_id: id });
    await removeImages([r?.orphanedImage]);
  },
  uploadImage: (file: File, kind: ImageKind = 'banner') => uploadImage(file, kind),

  // Görsel depolama
  storageOverview: () => rpc<StorageOverview>('admin_storage_overview'),
  runStorageCleanup: () => fn<{ deleted: number; failed: number; archivedCampaigns: number }>('images', { action: 'cleanup' }),
  /** kind: banners | announcements | faqs | legal */
  reorder: (kind: string, ids: string[]) => rpc('admin_reorder', { p_kind: kind, p_ids: ids }),
  announcements: () => rpc<Announcement[]>('admin_list_announcements'),
  saveAnnouncement: (id: string | null, body: Record<string, unknown>) => rpc('admin_save_announcement', { p_id: id, p_body: body }),
  deleteAnnouncement: (id: string) => rpc('admin_delete_announcement', { p_id: id }),

  // ---- Yasal metinler / SSS ----
  legal: () => rpc<LegalOverview>('admin_list_legal'),
  saveLegal: (key: string, title: string, body: string, requireReaccept = false) =>
    rpc('admin_save_legal', { p_key: key, p_title: title, p_body: body, p_require_reaccept: requireReaccept }),
  deleteLegal: (key: string) => rpc('admin_delete_legal', { p_key: key }),
  faqs: () => rpc<Faq[]>('admin_list_faqs'),
  saveFaq: (id: string | null, body: Record<string, unknown>) => rpc('admin_save_faq', { p_id: id, p_body: body }),
  deleteFaq: (id: string) => rpc('admin_delete_faq', { p_id: id }),

  // ---- Şikayetler / hatalar ----
  reports: (status: string | null, p: number) => page<Report>('admin_list_reports', { p_status: s(status), p_page: p, p_limit: 20 }),
  updateReport: (id: string, status: string, adminNote?: string | null, hideCampaign = false) =>
    rpc('admin_update_report', { p_id: id, p_status: status, p_admin_note: s(adminNote), p_hide_campaign: hideCampaign }),
  clientErrors: (resolved: boolean | null, p: number) => page<ClientError>('admin_list_client_errors', { p_resolved: resolved, p_page: p, p_limit: 20 }),
  setClientErrorResolved: (id: string, resolved: boolean) => rpc('admin_set_client_error_resolved', { p_id: id, p_resolved: resolved }),
  deleteResolvedClientErrors: () => rpc<{ deleted: number }>('admin_delete_resolved_client_errors'),

  // ---- Kullanıcılar / yöneticiler ----
  users: (role: string | null, q: string, p: number) =>
    page<AppUser>('admin_list_users', { p_role: s(role), p_is_active: null, p_q: s(q), p_page: p, p_limit: 20 }),
  setUserActive: (userId: string, isActive: boolean) => fn<AppUser>('admin', { action: 'set_user_status', userId, isActive }),
  resetPassword: async (userId: string) => (await fn<{ temporaryPassword: string }>('admin', { action: 'reset_password', userId })).temporaryPassword,
  createAdmin: async (name: string, email: string, adminRole: AdminRole) =>
    (await fn<{ temporaryPassword: string }>('admin', { action: 'create_admin', name, email, adminRole })).temporaryPassword,
  setAdminRole: (userId: string, role: AdminRole) => rpc<AppUser>('admin_set_admin_role', { p_user: userId, p_role: role }),
  /** KVKK silme talebi: hesap ve ilişkili veriler silinir */
  deleteUser: (userId: string) => fn('admin', { action: 'delete_user', userId }),
  /** Demo betiklerinin ürettiği veriler: önizleme ve sıfırlama (süper admin) */
  demoSummary: () => rpc<DemoCounts>('admin_demo_data_summary'),
  resetDemoData: (confirm: string) =>
    fn<{ deletedUsers: number; failedUsers: number; counts: DemoCounts }>('admin', { action: 'reset_demo_data', confirm }),
  exportUserData: (userId: string) => rpc<Record<string, unknown>>('admin_export_user_data', { p_user: userId }),

  // ---- Ödemeler ----
  payments: (p: number) => page<Payment>('admin_list_payments', { p_shop_id: null, p_page: p, p_limit: 20 }),

  // ---- Bildirim ve iletişim ----
  audience: (district?: string | null, category?: string | null) =>
    fn<AudienceCounts>('push', { action: 'audience', district: s(district), category: s(category) }),
  /** body: channel, title, body, audience, district?, category?, route?, scheduledAt? (ISO) */
  sendMessage: (body: Record<string, unknown>) =>
    fn<{ id: string | null; scheduled?: boolean; scheduledAt?: string; targetCount?: number; successCount?: number; failureCount?: number }>('push', {
      action: 'send',
      ...body,
    }),
  messages: (status: string | null, p: number) => page<MessageLog>('admin_list_push', { p_page: p, p_limit: 20, p_status: s(status) }),
  cancelScheduled: (id: string) => rpc('admin_cancel_scheduled', { p_id: id }),
  templates: () => rpc<Template[]>('admin_list_templates'),
  saveTemplate: (id: string | null, body: Record<string, unknown>) => rpc('admin_save_template', { p_id: id, p_body: body }),
  deleteTemplate: (id: string) => rpc('admin_delete_template', { p_id: id }),

  // ---- Ayarlar / listeler / özellik anahtarları ----
  config: () => rpc<AppConfig>('admin_get_config'),
  /** Yalnızca gönderilen alanlar güncellenir */
  updateConfig: (body: Partial<AppConfig>) => rpc<AppConfig>('admin_update_config', { p_body: body }),
  lookups: () => rpc<Lookups>('admin_list_lookups'),
  /** key null → yeni kayıt. body: label, active, icon (kategori) */
  saveLookup: (kind: LookupKind, key: string | null, body: Record<string, unknown>) =>
    rpc('admin_save_lookup', { p_kind: kind, p_key: key, p_body: body }),
  deleteLookup: (kind: LookupKind, key: string) => rpc('admin_delete_lookup', { p_kind: kind, p_key: key }),
  reorderLookup: (kind: LookupKind, keys: string[]) => rpc('admin_reorder_lookup', { p_kind: kind, p_keys: keys }),
  flags: () => rpc<Flag[]>('admin_list_flags'),
  /** body: label, description, enabled, audience */
  saveFlag: (key: string, body: Record<string, unknown>) => rpc('admin_save_flag', { p_key: key, p_body: body }),
  deleteFlag: (key: string) => rpc('admin_delete_flag', { p_key: key }),

  // ---- İşlem kaydı / KVKK ----
  audit: (q: string, action: string | null, p: number) =>
    page<AuditEntry>('admin_list_audit', { p_q: s(q), p_action: s(action), p_actor: null, p_page: p, p_limit: 30 }),
  /** status: null | pending (açık + işlemde) | open | in_progress | completed | rejected */
  privacyRequests: (status: string | null, p: number) =>
    page<PrivacyRequest>('admin_list_privacy_requests', { p_status: s(status), p_page: p, p_limit: 20 }),
  updatePrivacyRequest: (id: string, status: PrivacyStatus, response?: string | null, adminNote?: string | null) =>
    rpc('admin_update_privacy_request', { p_id: id, p_status: status, p_response: s(response), p_admin_note: s(adminNote) }),
};
