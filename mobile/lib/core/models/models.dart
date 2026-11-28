import 'json.dart';

export 'json.dart';

// ---------------------------------------------------------------------------
// Ortak küçük modeller
// ---------------------------------------------------------------------------

class ImageRef {
  const ImageRef({required this.url, this.publicId});

  final String url;
  final String? publicId;

  static ImageRef? fromJson(Object? json) {
    final m = asMap(json);
    final url = str(m['url']);
    if (url == null || url.isEmpty) return null;
    return ImageRef(url: url, publicId: str(m['publicId']));
  }

  Map<String, dynamic> toJson() => {'url': url, if (publicId != null) 'publicId': publicId};
}

class SubscriptionInfo {
  const SubscriptionInfo({this.endsAt, this.isActive = false, this.daysLeft = 0});

  final DateTime? endsAt;
  final bool isActive;
  final int daysLeft;

  bool get neverStarted => endsAt == null;

  factory SubscriptionInfo.fromJson(Object? json) {
    final m = asMap(json);
    return SubscriptionInfo(
      endsAt: parseDate(m['endsAt']),
      isActive: m['isActive'] == true,
      daysLeft: parseInt(m['daysLeft']),
    );
  }

  Map<String, dynamic> toJson() => {
        'endsAt': endsAt?.toUtc().toIso8601String(),
        'isActive': isActive,
        'daysLeft': daysLeft,
      };

  @override
  bool operator ==(Object other) =>
      other is SubscriptionInfo && other.endsAt == endsAt && other.isActive == isActive && other.daysLeft == daysLeft;

  @override
  int get hashCode => Object.hash(endsAt, isActive, daysLeft);
}

// ---------------------------------------------------------------------------
// Kullanıcı
// ---------------------------------------------------------------------------

class UserRole {
  static const customer = 'customer';
  static const merchant = 'merchant';
  static const admin = 'admin';

  static String label(String role) => switch (role) {
        merchant => 'Esnaf',
        admin => 'Admin',
        _ => 'Müşteri',
      };
}

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.phone,
    this.isActive = true,
    this.mustChangePassword = false,
    this.termsAccepted = true,
    this.lastLoginAt,
    this.createdAt,
  });

  final String id;
  final String name;
  final String email;
  final String role;
  final String? phone;
  final bool isActive;

  /// Admin geçici şifre atadıysa true: uygulama kullanıcıyı yeni şifre ekranına yönlendirir
  final bool mustChangePassword;

  /// Güncel Kullanım Koşulları sürümü kabul edildi mi? (false → onay ekranı)
  final bool termsAccepted;
  final DateTime? lastLoginAt;
  final DateTime? createdAt;

  bool get isMerchant => role == UserRole.merchant;
  bool get isAdmin => role == UserRole.admin;

  factory AppUser.fromJson(Object? json) {
    final m = asMap(json);
    return AppUser(
      id: str(m['id']) ?? '',
      name: str(m['name']) ?? '',
      email: str(m['email']) ?? '',
      role: str(m['role']) ?? UserRole.customer,
      phone: str(m['phone']),
      isActive: m['isActive'] != false,
      mustChangePassword: m['mustChangePassword'] == true,
      termsAccepted: m['termsAccepted'] != false,
      lastLoginAt: parseDate(m['lastLoginAt']),
      createdAt: parseDate(m['createdAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'role': role,
        'phone': phone,
        'isActive': isActive,
        'mustChangePassword': mustChangePassword,
        'termsAccepted': termsAccepted,
      };

  @override
  bool operator ==(Object other) =>
      other is AppUser &&
      other.id == id &&
      other.name == name &&
      other.email == email &&
      other.role == role &&
      other.phone == phone &&
      other.isActive == isActive &&
      other.mustChangePassword == mustChangePassword &&
      other.termsAccepted == termsAccepted;

  @override
  int get hashCode => Object.hash(id, name, email, role, phone, isActive, mustChangePassword, termsAccepted);
}

// ---------------------------------------------------------------------------
// İşletme
// ---------------------------------------------------------------------------

class ShopStatus {
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';
  static const suspended = 'suspended';

  static String label(String status) => switch (status) {
        pending => 'Onay Bekliyor',
        approved => 'Onaylı',
        rejected => 'Reddedildi',
        suspended => 'Askıda',
        _ => status,
      };
}

/// Oturumda tutulan işletme özeti (/auth/me)
class ShopSummary {
  const ShopSummary({
    required this.id,
    required this.name,
    required this.status,
    required this.category,
    required this.district,
    required this.subscription,
    this.slug,
    this.logoUrl,
    this.statusReason,
  });

  final String id;
  final String name;
  final String? slug;
  final String category;
  final String district;
  final String? logoUrl;
  final String status;
  final String? statusReason;
  final SubscriptionInfo subscription;

  bool get isApproved => status == ShopStatus.approved;

  static ShopSummary? fromJson(Object? json) {
    if (json == null) return null;
    final m = asMap(json);
    return ShopSummary(
      id: str(m['id']) ?? '',
      name: str(m['name']) ?? '',
      slug: str(m['slug']),
      category: str(m['category']) ?? '',
      district: str(m['district']) ?? '',
      logoUrl: str(m['logoUrl']),
      status: str(m['status']) ?? ShopStatus.pending,
      statusReason: str(m['statusReason']),
      subscription: SubscriptionInfo.fromJson(m['subscription']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'slug': slug,
        'category': category,
        'district': district,
        'logoUrl': logoUrl,
        'status': status,
        'statusReason': statusReason,
        'subscription': subscription.toJson(),
      };

  @override
  bool operator ==(Object other) =>
      other is ShopSummary &&
      other.id == id &&
      other.name == name &&
      other.slug == slug &&
      other.category == category &&
      other.district == district &&
      other.logoUrl == logoUrl &&
      other.status == status &&
      other.statusReason == statusReason &&
      other.subscription == subscription;

  @override
  int get hashCode => Object.hash(id, name, slug, category, district, logoUrl, status, statusReason, subscription);
}

/// Müşteriye açık işletme profili
class PublicShop {
  const PublicShop({
    required this.id,
    required this.name,
    required this.category,
    required this.district,
    required this.address,
    required this.phone,
    this.slug,
    this.description,
    this.neighborhood,
    this.whatsapp,
    this.logoUrl,
    this.coverUrl,
  });

  final String id;
  final String name;
  final String? slug;
  final String? description;
  final String category;
  final String district;
  final String? neighborhood;
  final String address;
  final String phone;
  final String? whatsapp;
  final String? logoUrl;
  final String? coverUrl;

  factory PublicShop.fromJson(Object? json) {
    final m = asMap(json);
    return PublicShop(
      id: str(m['id']) ?? '',
      name: str(m['name']) ?? '',
      slug: str(m['slug']),
      description: str(m['description']),
      category: str(m['category']) ?? '',
      district: str(m['district']) ?? '',
      neighborhood: str(m['neighborhood']),
      address: str(m['address']) ?? '',
      phone: str(m['phone']) ?? '',
      whatsapp: str(m['whatsapp']),
      logoUrl: str(m['logoUrl']),
      coverUrl: str(m['coverUrl']),
    );
  }
}

class OwnerInfo {
  const OwnerInfo({required this.id, required this.name, required this.email, this.phone, this.isActive = true});

  final String id;
  final String name;
  final String email;
  final String? phone;
  final bool isActive;

  static OwnerInfo? fromJson(Object? json) {
    if (json == null) return null;
    final m = asMap(json);
    return OwnerInfo(
      id: str(m['id']) ?? '',
      name: str(m['name']) ?? '',
      email: str(m['email']) ?? '',
      phone: str(m['phone']),
      isActive: m['isActive'] != false,
    );
  }
}

/// Esnafın kendi paneli ve admin için tam işletme bilgisi
class ManagedShop extends PublicShop {
  const ManagedShop({
    required super.id,
    required super.name,
    required super.category,
    required super.district,
    required super.address,
    required super.phone,
    required this.status,
    required this.subscription,
    super.slug,
    super.description,
    super.neighborhood,
    super.whatsapp,
    super.logoUrl,
    super.coverUrl,
    this.statusReason,
    this.owner,
    this.createdAt,
  });

  final String status;
  final String? statusReason;
  final SubscriptionInfo subscription;
  final OwnerInfo? owner;
  final DateTime? createdAt;

  factory ManagedShop.fromJson(Object? json) {
    final m = asMap(json);
    final p = PublicShop.fromJson(m);
    return ManagedShop(
      id: p.id,
      name: p.name,
      slug: p.slug,
      description: p.description,
      category: p.category,
      district: p.district,
      neighborhood: p.neighborhood,
      address: p.address,
      phone: p.phone,
      whatsapp: p.whatsapp,
      logoUrl: p.logoUrl,
      coverUrl: p.coverUrl,
      status: str(m['status']) ?? ShopStatus.pending,
      statusReason: str(m['statusReason']),
      subscription: SubscriptionInfo.fromJson(m['subscription']),
      owner: OwnerInfo.fromJson(m['owner']),
      createdAt: parseDate(m['createdAt']),
    );
  }
}

// ---------------------------------------------------------------------------
// Kampanya
// ---------------------------------------------------------------------------

class CampaignStatus {
  static const active = 'active';
  static const scheduled = 'scheduled';
  static const unpublished = 'unpublished';
  static const expired = 'expired';
  static const hidden = 'hidden';

  static String label(String s) => switch (s) {
        active => 'Yayında',
        scheduled => 'Planlı',
        unpublished => 'Taslak',
        expired => 'Süresi doldu',
        hidden => 'Admin gizledi',
        _ => s,
      };
}

class CampaignShop {
  const CampaignShop({required this.id, required this.name, required this.district, required this.category, this.slug, this.logoUrl});

  final String id;
  final String name;
  final String? slug;
  final String? logoUrl;
  final String district;
  final String category;

  factory CampaignShop.fromJson(Object? json) {
    final m = asMap(json);
    return CampaignShop(
      id: str(m['id']) ?? '',
      name: str(m['name']) ?? '',
      slug: str(m['slug']),
      logoUrl: str(m['logoUrl']),
      district: str(m['district']) ?? '',
      category: str(m['category']) ?? '',
    );
  }
}

class Campaign {
  const Campaign({
    required this.id,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    required this.shop,
    required this.status,
    this.description,
    this.oldPrice,
    this.newPrice,
    this.discountPercent,
    this.unit,
    this.image,
    this.isPublished = true,
    this.isHiddenByAdmin = false,
    this.viewCount = 0,
    this.callCount = 0,
    this.whatsappCount = 0,
    this.createdAt,
  });

  final String id;
  final String title;
  final String? description;
  final double? oldPrice;
  final double? newPrice;
  final int? discountPercent;
  final String? unit;
  final ImageRef? image;
  final DateTime startsAt;
  final DateTime endsAt;
  final bool isPublished;
  final bool isHiddenByAdmin;
  final String status;
  final int viewCount;
  final int callCount;
  final int whatsappCount;
  final DateTime? createdAt;
  final CampaignShop shop;

  bool get hasPrice => oldPrice != null && newPrice != null;

  factory Campaign.fromJson(Object? json) {
    final m = asMap(json);
    final pct = m['discountPercent'];
    return Campaign(
      id: str(m['id']) ?? '',
      title: str(m['title']) ?? '',
      description: str(m['description']),
      oldPrice: parseDouble(m['oldPrice']),
      newPrice: parseDouble(m['newPrice']),
      discountPercent: pct == null ? null : parseInt(pct),
      unit: str(m['unit']),
      image: ImageRef.fromJson(m['image']),
      startsAt: parseDate(m['startsAt']) ?? DateTime.now(),
      endsAt: parseDate(m['endsAt']) ?? DateTime.now(),
      isPublished: m['isPublished'] != false,
      isHiddenByAdmin: m['isHiddenByAdmin'] == true,
      status: str(m['status']) ?? CampaignStatus.active,
      viewCount: parseInt(m['viewCount']),
      callCount: parseInt(m['callCount']),
      whatsappCount: parseInt(m['whatsappCount']),
      createdAt: parseDate(m['createdAt']),
      shop: CampaignShop.fromJson(m['shop']),
    );
  }
}

// ---------------------------------------------------------------------------
// Ödeme (manuel abonelik kayıtları)
// ---------------------------------------------------------------------------

class Payment {
  const Payment({
    required this.id,
    required this.amount,
    required this.periodDays,
    required this.provider,
    required this.status,
    this.shopId,
    this.shopName,
    this.coveredFrom,
    this.coveredTo,
    this.paidAt,
    this.note,
    this.createdAt,
  });

  final String id;
  final String? shopId;
  final String? shopName;
  final double amount;
  final int periodDays;
  final String provider;
  final String status;
  final DateTime? coveredFrom;
  final DateTime? coveredTo;
  final DateTime? paidAt;
  final String? note;
  final DateTime? createdAt;

  factory Payment.fromJson(Object? json) {
    final m = asMap(json);
    final shop = asMap(m['shop']);
    return Payment(
      id: str(m['id']) ?? '',
      shopId: str(shop['id']),
      shopName: str(shop['name']),
      amount: parseDouble(m['amount']) ?? 0,
      periodDays: parseInt(m['periodDays']),
      provider: str(m['provider']) ?? 'manual',
      status: str(m['status']) ?? 'paid',
      coveredFrom: parseDate(m['coveredFrom']),
      coveredTo: parseDate(m['coveredTo']),
      paidAt: parseDate(m['paidAt']),
      note: str(m['note']),
      createdAt: parseDate(m['createdAt']),
    );
  }
}

// ---------------------------------------------------------------------------
// Sayfalı liste
// ---------------------------------------------------------------------------

class Paginated<T> {
  const Paginated({required this.items, required this.page, required this.hasMore, required this.total});

  final List<T> items;
  final int page;
  final bool hasMore;
  final int total;

  factory Paginated.fromJson(Object? data, Map<String, dynamic>? meta, T Function(Object? json) parse) {
    final list = data is List ? data.map(parse).toList() : <T>[];
    final m = meta ?? const <String, dynamic>{};
    return Paginated(
      items: list,
      page: parseInt(m['page'], 1),
      hasMore: m['hasMore'] == true,
      total: parseInt(m['total'], list.length),
    );
  }
}
