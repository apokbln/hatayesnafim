// Veritabanı fonksiyonlarının döndürdüğü JSON şekilleri (bkz. supabase/migrations: private.j_* fonksiyonları)

export type Paginated<T> = { items: T[]; page: number; total: number; hasMore: boolean };

export type ImageRef = { url: string; publicId?: string | null };

export type AdminRole = 'super' | 'moderator' | 'accountant';
/** any | moderation | finance | super */
export type Perm = 'any' | 'moderation' | 'finance' | 'super';

export type UserRole = 'customer' | 'merchant' | 'admin';

export type AppUser = {
  id: string;
  name: string;
  email: string;
  phone: string | null;
  role: UserRole;
  adminRole: AdminRole | null;
  isActive: boolean;
  mustChangePassword: boolean;
  termsAccepted: boolean;
  lastLoginAt: string | null;
  createdAt: string | null;
};

export type Subscription = { endsAt: string | null; isActive: boolean; daysLeft: number };

export type ShopStatus = 'pending' | 'approved' | 'rejected' | 'suspended';

export type ManagedShop = {
  id: string;
  name: string;
  slug: string;
  description: string | null;
  category: string;
  district: string;
  neighborhood: string | null;
  address: string;
  phone: string;
  whatsapp: string | null;
  logoUrl: string | null;
  coverUrl: string | null;
  isVerified: boolean;
  verifiedAt: string | null;
  status: ShopStatus;
  statusReason: string | null;
  reviewedAt: string | null;
  subscription: Subscription;
  owner: { id: string; name: string; email: string; phone: string | null; isActive: boolean } | null;
  createdAt: string;
  updatedAt: string;
};

export type ModerationStatus = 'pending' | 'approved' | 'rejected';
export type CampaignStatus = 'active' | 'scheduled' | 'unpublished' | 'expired' | 'hidden' | 'pending_review' | 'rejected';

export type Featured = { kind: 'featured' | 'sponsored'; until: string | null; rank: number };

export type Campaign = {
  id: string;
  title: string;
  description: string | null;
  oldPrice: number | null;
  newPrice: number | null;
  discountPercent: number | null;
  unit: string | null;
  image: ImageRef | null;
  startsAt: string;
  endsAt: string;
  isPublished: boolean;
  isHiddenByAdmin: boolean;
  status: CampaignStatus;
  moderationStatus: ModerationStatus;
  moderationNote: string | null;
  featured: Featured | null;
  viewCount: number;
  callCount: number;
  whatsappCount: number;
  createdAt: string;
  shop: { id: string; name: string; slug: string; logoUrl: string | null; district: string; category: string; isVerified: boolean };
  /** yalnızca admin_list_featured */
  isPublic?: boolean;
};

export type Payment = {
  id: string;
  shop: { id: string | null; name: string | null; district?: string };
  amount: number;
  currency: string;
  periodDays: number;
  provider: string;
  status: string;
  coveredFrom: string | null;
  coveredTo: string | null;
  paidAt: string | null;
  note: string | null;
  createdAt: string;
};

export type AuditEntry = {
  id: number;
  actorId?: string | null;
  actorName: string | null;
  action: string;
  targetType: string | null;
  targetId: string | null;
  targetLabel: string | null;
  details: Record<string, unknown> | null;
  createdAt: string;
};

export type DailyPoint = { day: string; [k: string]: number | string };

export type Dashboard = {
  adminRole: AdminRole;
  pendingShops: number;
  activeShops: number;
  verifiedShops: number;
  expiringSoonShops: number;
  expiredShops: number;
  activeCampaigns: number;
  pendingCampaigns: number;
  featuredCampaigns: number;
  customers: number;
  newCustomers7d: number;
  newShops7d: number;
  monthRevenueTry: number | null;
  openReports: number;
  openErrors: number;
  openPrivacyRequests: number;
  overduePrivacyRequests: number;
  scheduledMessages: number;
  maintenance: boolean;
  campaignApproval: boolean;
  daily: { day: string; views: number; contacts: number }[];
  recentActivity: AuditEntry[] | null;
};

export type ShopDetail = {
  shop: ManagedShop;
  payments: Payment[];
  stats: { totalCampaigns: number; activeCampaigns: number; last30: { views: number; calls: number; whatsapps: number } };
  history: { action: string; actorName: string | null; details: Record<string, unknown> | null; createdAt: string }[];
};

export type Report = {
  id: string;
  targetType: 'campaign' | 'shop';
  campaignId: string | null;
  shopId: string | null;
  campaignTitle: string | null;
  shopName: string | null;
  reason: string;
  reasonLabel: string;
  note: string | null;
  reporter: { id: string; name: string; email: string } | null;
  status: 'open' | 'resolved' | 'dismissed';
  adminNote: string | null;
  resolvedAt: string | null;
  createdAt: string;
};

export type ClientError = {
  id: string;
  message: string;
  stack: string | null;
  context: string | null;
  fatal: boolean;
  platform: string | null;
  appVersion: string | null;
  count: number;
  firstSeenAt: string;
  lastSeenAt: string;
  resolved: boolean;
};

/** Demo verisi sıfırlanınca silinecek kayıt sayıları */
export type DemoCounts = {
  users: number;
  customers: number;
  merchants: number;
  shops: number;
  campaigns: number;
  reports: number;
  payments: number;
  banners: number;
  announcements: number;
  notifications: number;
  privacyRequests: number;
  follows: number;
  alerts: number;
};

export type AppConfig = {
  subscriptionPriceTry: number;
  subscriptionPeriodDays: number;
  trialDays: number;
  maxCampaignDays: number;
  maxActiveCampaigns: number;
  supportPhone: string | null;
  supportWhatsapp: string | null;
  supportEmail: string | null;
  legalVersion: string;
  legalBaseUrl: string | null;
  minAppVersion: string;
  storeUrlAndroid: string | null;
  storeUrlIos: string | null;
  maintenanceMode: boolean;
  maintenanceMessage: string | null;
  requireCampaignApproval: boolean;
  bannedWords: string[];
  flashMaxHours: number;
  flashDailyLimit: number;
  alertDailyCap: number;
  shopAlertDailyCap: number;
  sponsoredSlots: number;
  updatedAt: string;
};

export type LookupKind = 'districts' | 'categories' | 'reportReasons';
export type LookupItem = { key: string; label: string; icon?: string | null; sort: number; active: boolean; usage: number };
export type Lookups = Record<LookupKind, LookupItem[]>;

export type LinkType = 'none' | 'campaign' | 'shop' | 'url' | 'route';

export type Banner = {
  id: string;
  title: string;
  subtitle: string | null;
  image: ImageRef | null;
  bgColor: string | null;
  linkType: LinkType;
  linkValue: string | null;
  district: string | null;
  startsAt: string | null;
  endsAt: string | null;
  isActive: boolean;
  isLive: boolean;
  sort: number;
};

export type Audience = 'all' | 'customers' | 'merchants';

export type Announcement = {
  id: string;
  title: string;
  body: string;
  kind: 'info' | 'success' | 'warning' | 'promo';
  audience: Audience;
  district: string | null;
  linkType: LinkType;
  linkValue: string | null;
  startsAt: string | null;
  endsAt: string | null;
  isActive: boolean;
  dismissible: boolean;
  isLive: boolean;
  sort: number;
};

export type LegalDoc = { key: string; title: string; body: string | null; version: string | null; updatedAt: string; updatedByName: string | null };
export type LegalOverview = { legalVersion: string; docs: LegalDoc[]; acceptedCurrent: number; totalUsers: number };

export type Faq = { id: string; question: string; answer: string; audience: Audience; sort: number; isActive: boolean };

export type Flag = { key: string; label: string; description: string | null; enabled: boolean; audience: Audience; updatedAt: string; updatedByName: string | null };

export type Channel = 'push' | 'email' | 'sms';
export type Segment = 'customers' | 'merchants' | 'all' | 'merchants_active' | 'merchants_expiring' | 'merchants_expired';

export type Template = { id: string; name: string; channel: Channel; title: string; body: string; route: string | null };

export type MessageLog = {
  id: string;
  channel: Channel;
  status: 'scheduled' | 'sending' | 'sent' | 'failed' | 'cancelled';
  title: string;
  body: string;
  audience: Segment;
  district: string | null;
  category: string | null;
  route: string | null;
  targetCount: number;
  successCount: number;
  failureCount: number;
  error: string | null;
  scheduledAt: string | null;
  sentAt: string | null;
  sentByName: string | null;
  createdAt: string;
};

export type AudienceCounts = {
  channels: Record<Channel, boolean>;
  problems: Record<Channel, string | null>;
  counts: Record<Segment, Record<Channel, number>>;
};

export type PrivacyKind = 'access' | 'export' | 'deletion' | 'correction' | 'objection' | 'other';
export type PrivacyStatus = 'open' | 'in_progress' | 'completed' | 'rejected';

export type PrivacyRequest = {
  id: string;
  kind: PrivacyKind;
  name: string;
  email: string;
  phone: string | null;
  message: string | null;
  status: PrivacyStatus;
  response: string | null;
  adminNote: string | null;
  handledByName: string | null;
  dueAt: string;
  completedAt: string | null;
  createdAt: string;
  user: { id: string; name: string; email: string; role: UserRole; isActive: boolean } | null;
};

export type BreakdownRow = {
  key: string;
  label: string;
  campaignViews: number;
  shopViews: number;
  calls: number;
  whatsapps: number;
  views: number;
  contacts: number;
  shops: number;
  activeCampaigns: number;
};

export type Analytics = {
  from: string;
  to: string;
  totals: { campaignViews: number; shopViews: number; calls: number; whatsapps: number };
  previousTotals: { campaignViews: number; shopViews: number; calls: number; whatsapps: number };
  daily: { day: string; views: number; calls: number; whatsapps: number }[];
  byDistrict: BreakdownRow[];
  byCategory: BreakdownRow[];
  topShops: { id: string; name: string; district: string; category: string; logoUrl: string | null; isVerified: boolean; views: number; calls: number; whatsapps: number; contacts: number }[];
  topCampaigns: { id: string; title: string; imageUrl: string | null; shopId: string; shopName: string; district: string; viewCount: number; callCount: number; whatsappCount: number; startsAt: string; endsAt: string }[];
};

export type RevenueReport = {
  months: { month: string; revenue: number; paidCount: number; newShops: number; activeAtEnd: number; due: number; renewed: number }[];
  activeSubscriptions: number;
  priceTry: number;
  periodDays: number;
  totalRevenue: number;
};

export type ExportTable = { columns: string[]; rows: unknown[][] };

export type Option = { key: string; label: string; active: boolean; icon?: string | null };

export type Meta = {
  districts: Option[];
  categories: Option[];
  reportReasons: Option[];
  subscription: { priceTry: number; periodDays: number; trialDays: number };
  maintenance: { enabled: boolean; message: string | null };
  campaignApproval: boolean;
};

// Görsel depolama (Cloudflare R2)
export type StorageLevel = 'normal' | 'info' | 'cleanup' | 'warn' | 'blocked';
export type StorageOverview = {
  usageBytes: number;
  level: StorageLevel;
  limits: { infoGb: number; cleanupGb: number; warnGb: number; blockGb: number; archiveDays: number };
  totalCount: number;
  byKind: { kind: string; count: number; bytes: number; avgBytes: number }[];
  byStatus: Partial<Record<'pending' | 'attached' | 'orphaned' | 'deleting', { count: number; bytes: number }>>;
  uploads7d: number;
  lastCleanup: { at: string; deleted: number; failed: number; archivedCampaigns?: number; usageBytes: number } | null;
};
