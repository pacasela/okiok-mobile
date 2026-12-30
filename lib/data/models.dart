import '../core/app_config.dart';
import '../core/formatters.dart';

/// Категория каталога (`Category` из `src/lib/types.ts`).
class Category {
  const Category({
    required this.id,
    required this.name,
    required this.slug,
    this.icon,
    this.parentId,
    this.listingsCount = 0,
    this.children = const [],
  });

  final String id;
  final String name;
  final String slug;
  final String? icon;
  final String? parentId;
  final int listingsCount;
  final List<Category> children;

  factory Category.fromJson(Map<String, dynamic> j) {
    return Category(
      id: '${j['id'] ?? j['slug'] ?? ''}',
      name: (j['name'] ?? j['title'] ?? '').toString(),
      slug: (j['slug'] ?? j['id'] ?? '').toString(),
      icon: nonEmpty(j['icon']),
      parentId: j['parent_id']?.toString(),
      listingsCount: asInt(j['listings_count'] ?? j['count']),
      children: (j['children'] is List)
          ? (j['children'] as List).whereType<Map>().map((e) => Category.fromJson(Map<String, dynamic>.from(e))).toList()
          : const [],
    );
  }
}

/// Дополнительный факт для карточки (registry `category_filters`).
class ListingFact {
  const ListingFact({required this.label, required this.value});
  final String label;
  final String value;
}

/// Объявление (`Listing`), нормализованное из flat-строки API как `normalizeListing`.
class Listing {
  const Listing({
    required this.id,
    required this.title,
    required this.slug,
    required this.description,
    required this.price,
    this.oldPrice,
    this.currency = 'RUB',
    this.categoryId,
    this.categoryName,
    this.categorySlug,
    this.city = '',
    this.district,
    this.images = const [],
    this.status = 'active',
    this.userId = '',
    this.sellerName,
    this.phone,
    this.hidePhone = false,
    this.viewsCount = 0,
    this.condition = '',
    this.isFeatured = false,
    this.isHighlighted = false,
    this.isUrgent = false,
    this.type = 'regular',
    this.createdAt,
    this.companyId,
    this.companyName,
    this.companySlug,
    this.companyLogo,
    this.facts = const [],
    this.isShopProduct = false,
    this.lat,
    this.lng,
    this.allowTrade = false,
    this.sellerRole,
    this.sellerAvatar,
    this.companyRating = 0,
    this.companyIsVerified = false,
  });

  final String id;
  final String title;
  final String slug;
  final String description;
  final double price;

  /// Старая цена для зачёркнутого отображения (`old_price`), если выше текущей.
  final double? oldPrice;
  final String currency;
  final String? categoryId;
  final String? categoryName;
  final String? categorySlug;
  final String city;
  final String? district;
  final List<String> images;
  final String status;
  final String userId;
  final String? sellerName;
  final String? phone;
  final bool hidePhone;
  final int viewsCount;
  final String condition;
  final bool isFeatured;
  final bool isHighlighted;
  final bool isUrgent;
  final String type;
  final String? createdAt;
  final String? companyId;
  final String? companyName;
  final String? companySlug;
  final String? companyLogo;
  final List<ListingFact> facts;
  final bool isShopProduct;

  /// Координаты из объявления (если продавец указал точку на карте).
  final double? lat;
  final double? lng;
  final bool allowTrade;

  /// Роль продавца (`business` / `user`), аватар и агрегаты компании из API.
  final String? sellerRole;
  final String? sellerAvatar;
  final double companyRating;
  final bool companyIsVerified;

  String get href => type == 'auction' ? '/auction/$slug' : '/product/$slug';

  Listing copyWith({String? status, bool? isFeatured, bool? isHighlighted, bool? isUrgent}) => Listing(
        id: id, title: title, slug: slug, description: description, price: price, oldPrice: oldPrice,
        currency: currency, categoryId: categoryId, categoryName: categoryName,
        categorySlug: categorySlug, city: city, district: district, images: images,
        status: status ?? this.status, userId: userId, sellerName: sellerName, phone: phone,
        hidePhone: hidePhone, viewsCount: viewsCount, condition: condition,
        isFeatured: isFeatured ?? this.isFeatured,
        isHighlighted: isHighlighted ?? this.isHighlighted,
        isUrgent: isUrgent ?? this.isUrgent, type: type, createdAt: createdAt,
        companyId: companyId, companyName: companyName, companySlug: companySlug,
        companyLogo: companyLogo, facts: facts, isShopProduct: isShopProduct,
        lat: lat, lng: lng, allowTrade: allowTrade, sellerRole: sellerRole,
        sellerAvatar: sellerAvatar, companyRating: companyRating,
        companyIsVerified: companyIsVerified,
      );

  /// Бейдж карточки (первый из `getListingBadges`).
  ListingBadge? get badge {
    if (type == 'auction') return ListingBadge.auction;
    if (isUrgent || status == 'boosted') return ListingBadge.urgent;
    if (isFeatured) return ListingBadge.vip;
    if (_isRecent) return ListingBadge.fresh;
    if (price <= 0) return ListingBadge.trade;
    return null;
  }

  bool get _isRecent {
    final d = createdAt == null ? null : DateTime.tryParse(createdAt!);
    if (d == null) return false;
    return DateTime.now().difference(d).inDays < 3;
  }

  List<ListingFact> get displayFacts {
    if (facts.isNotEmpty) return facts.take(3).toList();
    final out = <ListingFact>[];
    if (condition.isNotEmpty) out.add(ListingFact(label: 'Состояние', value: getConditionLabel(condition)));
    if (district != null && district!.isNotEmpty) out.add(ListingFact(label: 'Район', value: district!));
    return out.take(3).toList();
  }

  factory Listing.fromJson(Map<String, dynamic> row) {
    final rawImages = row['images'];
    final images = <String>[];
    if (rawImages is List) {
      for (final img in rawImages) {
        if (img is String && img.isNotEmpty) {
          images.add(img);
        } else if (img is Map) {
          final u = img['url'] ?? img['image_url'] ?? img['src'];
          if (u != null) images.add(u.toString());
        }
      }
    } else if (rawImages is String && rawImages.isNotEmpty) {
      // Postgres array literal: {url1,url2}
      final cleaned = rawImages.replaceAll('{', '').replaceAll('}', '');
      for (final part in cleaned.split(',')) {
        final u = part.trim().replaceAll('"', '');
        if (u.isNotEmpty) images.add(u);
      }
    }

    Map<String, dynamic>? company;
    if (row['companies'] is Map) company = Map<String, dynamic>.from(row['companies'] as Map);
    Map<String, dynamic>? category;
    if (row['categories'] is Map) category = Map<String, dynamic>.from(row['categories'] as Map);
    Map<String, dynamic>? profile;
    if (row['profiles'] is Map) profile = Map<String, dynamic>.from(row['profiles'] as Map);

    final facts = <ListingFact>[];
    final rawFilters = row['filters'];
    if (rawFilters is List) {
      for (final f in rawFilters) {
        if (f is! Map) continue;
        final label = (f['label'] ?? f['name'] ?? f['title'] ?? '').toString();
        var value = (f['value_label'] ?? f['value'] ?? '').toString();
        final unit = f['unit']?.toString();
        if (value.isEmpty) continue;
        if (unit != null && unit.isNotEmpty && !value.contains(unit)) value = '$value $unit';
        facts.add(ListingFact(label: label.isEmpty ? 'Параметр' : label, value: value));
      }
    }

    return Listing(
      id: '${row['id'] ?? ''}',
      title: (row['title'] ?? '').toString(),
      slug: (row['slug'] ?? row['id'] ?? '').toString(),
      description: (row['description'] ?? '').toString(),
      price: asDouble(row['price']),
      oldPrice: row['old_price'] == null ? null : asDouble(row['old_price']),
      currency: (row['currency'] ?? 'RUB').toString(),
      categoryId: row['category_id']?.toString(),
      categoryName: nonEmpty(row['category_name']) ?? (category?['name']?.toString()),
      categorySlug: nonEmpty(row['category_slug']) ?? (category?['slug']?.toString()),
      city: (row['city'] ?? '').toString(),
      district: nonEmpty(row['district']),
      images: images,
      status: (row['status'] ?? 'active').toString(),
      userId: '${row['user_id'] ?? ''}',
      sellerName: nonEmpty(row['seller_name']) ?? nonEmpty(row['user_name']) ?? nonEmpty(row['business_name']) ?? (profile?['name']?.toString()) ?? (profile?['full_name']?.toString()),
      phone: nonEmpty(row['phone']),
      hidePhone: asBool(row['hide_phone']),
      viewsCount: asInt(row['views_count']),
      condition: (row['condition'] ?? '').toString(),
      isFeatured: asBool(row['is_featured']),
      isHighlighted: asBool(row['is_highlighted']),
      isUrgent: asBool(row['is_urgent']),
      type: (row['type'] ?? 'regular').toString(),
      createdAt: nonEmpty(row['created_at']),
      companyId: row['company_id']?.toString() ?? company?['id']?.toString(),
      companyName: nonEmpty(row['company_name']) ?? nonEmpty(row['business_name']) ?? company?['name']?.toString(),
      companySlug: nonEmpty(row['company_slug']) ?? company?['slug']?.toString(),
      companyLogo: nonEmpty(row['company_logo']) ?? nonEmpty(row['business_logo']) ?? company?['logo']?.toString(),
      facts: facts,
      isShopProduct: asBool(row['is_shop_product']),
      lat: _optionalDouble(row['lat']),
      lng: _optionalDouble(row['lng']),
      allowTrade: asBool(row['allow_trade']),
      sellerRole: nonEmpty(row['user_role']) ?? nonEmpty(row['role']) ?? nonEmpty(profile?['role']),
      sellerAvatar: nonEmpty(row['user_avatar']) ?? nonEmpty(row['avatar']) ?? nonEmpty(profile?['avatar']),
      companyRating: asDouble(row['company_rating'] ?? company?['rating']),
      companyIsVerified: asBool(row['company_is_verified'] ?? company?['is_verified']),
    );
  }
}

double? _optionalDouble(dynamic v) {
  if (v == null) return null;
  final d = asDouble(v, double.nan);
  return d.isFinite ? d : null;
}

enum ListingBadge { urgent, fresh, trade, vip, auction }

extension ListingBadgeX on ListingBadge {
  String get label {
    switch (this) {
      case ListingBadge.urgent:
        return 'СРОЧНО';
      case ListingBadge.fresh:
        return 'НОВОЕ';
      case ListingBadge.trade:
        return 'ТОРГ';
      case ListingBadge.vip:
        return 'VIP';
      case ListingBadge.auction:
        return 'АУКЦИОН';
    }
  }
}

/// Магазин / компания (`Company`).
class Company {
  const Company({
    required this.id,
    required this.name,
    required this.slug,
    this.logo,
    this.coverImage,
    this.description = '',
    this.phone = '',
    this.email = '',
    this.website = '',
    this.address = '',
    this.city = '',
    this.region = '',
    this.rating = 0,
    this.reviewsCount = 0,
    this.isVerified = false,
    this.isPremium = false,
    this.listingCount = 0,
    this.subscriberCount = 0,
    this.category = '',
    this.workingHours = const {},
    this.userId = '',
    this.isVipMagazine = false,
    this.isRecommended = false,
    this.isPromoted = false,
    this.isOwner = false,
    this.canManageListings = false,
    this.canManageProducts = false,
    this.canManageStories = false,
    this.canRespondReviews = false,
    this.createdAt,
  });

  final String id;
  final String name;
  final String slug;
  final String? logo;
  final String? coverImage;
  final String description;
  final String phone;
  final String email;
  final String website;
  final String address;
  final String city;
  final String region;
  final double rating;
  final int reviewsCount;
  final bool isVerified;
  final bool isPremium;
  final int listingCount;
  final int subscriberCount;
  final String category;
  final Map<String, String> workingHours;
  final String userId;
  final bool isVipMagazine;
  final bool isRecommended;
  final bool isPromoted;
  // Права из `/companies/my`: владелец или участник с отдельными флагами.
  final bool isOwner;
  final bool canManageListings;
  final bool canManageProducts;
  final bool canManageStories;
  final bool canRespondReviews;
  final String? createdAt;

  factory Company.fromJson(Map<String, dynamic> j) {
    final hours = <String, String>{};
    if (j['working_hours'] is Map) {
      (j['working_hours'] as Map).forEach((k, v) => hours[k.toString()] = v.toString());
    }
    final premium = asBool(j['is_premium']);
    return Company(
      id: '${j['id'] ?? ''}',
      name: (j['name'] ?? '').toString(),
      slug: (j['slug'] ?? j['id'] ?? '').toString(),
      logo: nonEmpty(j['logo'] ?? j['logo_url']),
      coverImage: nonEmpty(j['cover_image'] ?? j['cover_url']),
      description: (j['description'] ?? '').toString(),
      phone: (j['phone'] ?? '').toString(),
      email: (j['email'] ?? '').toString(),
      website: (j['website'] ?? '').toString(),
      address: (j['address'] ?? '').toString(),
      city: (j['city'] ?? '').toString(),
      region: (j['region'] ?? '').toString(),
      rating: asDouble(j['rating']),
      reviewsCount: asInt(j['reviews_count']),
      isVerified: asBool(j['is_verified']),
      isPremium: premium,
      listingCount: asInt(j['listing_count'] ?? j['listings_count']),
      subscriberCount: asInt(j['subscriber_count']),
      category: (j['category'] ?? j['category_name'] ?? '').toString(),
      workingHours: hours,
      userId: '${j['user_id'] ?? ''}',
      isVipMagazine: asBool(j['is_vip_magazine']) || premium,
      isRecommended: asBool(j['is_recommended']),
      isPromoted: asBool(j['is_promoted']),
      isOwner: asBool(j['is_owner']),
      canManageListings: asBool(j['can_manage_listings']),
      canManageProducts: asBool(j['can_manage_products']),
      canManageStories: asBool(j['can_manage_stories']),
      canRespondReviews: asBool(j['can_respond_reviews']),
      createdAt: nonEmpty(j['created_at']),
    );
  }

  Company copyWith({
    String? name,
    String? slug,
    String? logo,
    String? coverImage,
    String? description,
    String? phone,
    String? email,
    String? website,
    String? address,
    String? city,
    String? region,
    String? category,
    Map<String, String>? workingHours,
    int? subscriberCount,
    String? userId,
    bool? isOwner,
    bool? canManageListings,
    bool? canManageProducts,
    bool? canManageStories,
    bool? canRespondReviews,
    bool? isPromoted,
  }) =>
      Company(
        id: id,
        name: name ?? this.name,
        slug: slug ?? this.slug,
        logo: logo ?? this.logo,
        coverImage: coverImage ?? this.coverImage,
        description: description ?? this.description,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        website: website ?? this.website,
        address: address ?? this.address,
        city: city ?? this.city,
        region: region ?? this.region,
        rating: rating,
        reviewsCount: reviewsCount,
        isVerified: isVerified,
        isPremium: isPremium,
        listingCount: listingCount,
        subscriberCount: subscriberCount ?? this.subscriberCount,
        category: category ?? this.category,
        workingHours: workingHours ?? this.workingHours,
        userId: userId ?? this.userId,
        isVipMagazine: isVipMagazine,
        isRecommended: isRecommended,
        isPromoted: isPromoted ?? this.isPromoted,
        isOwner: isOwner ?? this.isOwner,
        canManageListings: canManageListings ?? this.canManageListings,
        canManageProducts: canManageProducts ?? this.canManageProducts,
        canManageStories: canManageStories ?? this.canManageStories,
        canRespondReviews: canRespondReviews ?? this.canRespondReviews,
        createdAt: createdAt,
      );
}

class User {
  const User({
    required this.id,
    required this.name,
    required this.email,
    this.phone,
    this.role = 'user',
    this.city,
    this.avatar,
    this.isVerified = true,
    this.companyId,
    this.companyName,
    this.createdAt,
    this.deletionRequestedAt,
  });

  final String id;
  final String name;
  final String email;
  final String? phone;
  final String role;
  final String? city;
  final String? avatar;
  final bool isVerified;
  final String? companyId;
  final String? companyName;
  final String? createdAt;

  /// Когда запрошено удаление аккаунта (30-дневный период), иначе null.
  final String? deletionRequestedAt;

  factory User.fromJson(Map<String, dynamic> j) {
    final profile = j['profile'] is Map ? Map<String, dynamic>.from(j['profile'] as Map) : const <String, dynamic>{};
    return User(
      id: '${j['id'] ?? j['user_id'] ?? ''}',
      name: (j['name'] ?? j['full_name'] ?? profile['name'] ?? profile['full_name'] ?? j['email'] ?? 'Пользователь').toString(),
      email: (j['email'] ?? '').toString(),
      phone: nonEmpty(j['phone']) ?? nonEmpty(profile['phone']),
      role: (j['role'] ?? 'user').toString(),
      city: nonEmpty(j['city']) ?? nonEmpty(profile['city']),
      avatar: nonEmpty(j['avatar']) ?? nonEmpty(profile['avatar']),
      isVerified: j['email_verified'] != null ? asBool(j['email_verified']) : asBool(j['is_verified'] ?? true),
      companyId: j['company_id']?.toString(),
      companyName: nonEmpty(j['company_name']),
      createdAt: nonEmpty(j['created_at']),
      deletionRequestedAt: nonEmpty(j['deletion_requested_at']) ?? nonEmpty(profile['deletion_requested_at']),
    );
  }
}

class SiteSettings {
  const SiteSettings({
    this.siteName = 'OkiOk',
    this.heroTitle = 'Найдите всё, что нужно',
    this.heroSubtitle = 'Покупайте и продавайте на OkiOk',
    this.contactName = '',
    this.contactInn = '',
    this.contactPhone = '',
    this.contactEmail = '',
    this.rules = '',
  });

  final String siteName;
  final String heroTitle;
  final String heroSubtitle;
  final String contactName;
  final String contactInn;
  final String contactPhone;
  final String contactEmail;
  final String rules;

  factory SiteSettings.fromJson(Map<String, dynamic> j) {
    return SiteSettings(
      siteName: nonEmpty(j['site_name']) ?? 'OkiOk',
      heroTitle: nonEmpty(j['hero_title']) ?? 'Найдите всё, что нужно',
      heroSubtitle: nonEmpty(j['hero_subtitle']) ?? 'Покупайте и продавайте на OkiOk',
      contactName: (j['contact_name'] ?? '').toString().trim(),
      contactInn: (j['contact_inn'] ?? '').toString().trim(),
      contactPhone: (j['contact_phone'] ?? '').toString().trim(),
      contactEmail: (j['contact_email'] ?? '').toString().trim(),
      rules: (j['rules'] ?? '').toString(),
    );
  }
}

class Conversation {
  const Conversation({
    required this.id,
    required this.title,
    this.avatar,
    this.preview = '',
    this.unreadCount = 0,
    this.updatedAt,
    this.isSupport = false,
    this.isOnline = false,
    this.listingId,
    this.listingTitle,
    this.listingImage,
    this.buyerId,
    this.sellerId,
    this.categoryName,
    this.listingSlug,
    this.listingPrice,
    this.listingCurrency = 'RUB',
    this.otherUserId,
    this.subject,
  });

  final String id;
  final String title;
  final String? avatar;
  final String preview;
  final int unreadCount;
  final String? updatedAt;
  final bool isSupport;
  final bool isOnline;
  final String? listingId;
  final String? listingTitle;
  final String? listingImage;
  final String? buyerId;
  final String? sellerId;
  final String? categoryName;
  final String? listingSlug;
  final num? listingPrice;
  final String listingCurrency;
  final String? otherUserId;
  final String? subject;

  factory Conversation.fromJson(Map<String, dynamic> j) {
    final listing = j['listing'] is Map ? Map<String, dynamic>.from(j['listing'] as Map) : null;
    final other = j['other_participant'] is Map
        ? Map<String, dynamic>.from(j['other_participant'] as Map)
        : null;
    return Conversation(
      id: '${j['id'] ?? ''}',
      title: (j['title'] ?? j['name'] ?? j['other_name'] ?? other?['name'] ?? 'Диалог').toString(),
      avatar: nonEmpty(j['avatar'] ?? j['other_avatar'] ?? other?['avatar']),
      preview: (j['last_message'] ?? j['preview'] ?? j['last_message_text'] ?? '').toString(),
      unreadCount: asInt(j['unread_count'] ?? j['unread']),
      updatedAt: nonEmpty(j['updated_at'] ?? j['last_message_at'] ?? j['created_at']),
      isSupport: asBool(j['is_support']) || j['type'] == 'support',
      isOnline: asBool(j['is_online'] ?? j['online']),
      listingId: nonEmpty(j['listing_id'] ?? listing?['id']),
      listingTitle: nonEmpty(j['listing_title'] ?? listing?['title']),
      listingImage: nonEmpty(j['listing_image'] ?? listing?['image'] ?? (listing?['images'] is List && (listing?['images'] as List).isNotEmpty ? (listing?['images'] as List).first : null)),
      buyerId: nonEmpty(j['buyer_id']),
      sellerId: nonEmpty(j['seller_id']),
      categoryName: nonEmpty(j['category_name'] ?? listing?['category_name']),
      listingSlug: nonEmpty(j['listing_slug'] ?? listing?['slug']),
      listingPrice: listing != null ? asDouble(listing['price'], 0) : null,
      listingCurrency: (listing?['currency'] ?? 'RUB').toString(),
      otherUserId: nonEmpty(other?['id']),
      subject: nonEmpty(j['subject']),
    );
  }
}

/// Вложение сообщения (`attachments` из `/api/conversations/:id/messages`).
/// Приватные файлы приходят как `/api/conversations/attachments/<uuid>` —
/// запрос к ним обязан нести Bearer-токен (OkiImage делает это автоматически).
class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.filePath,
    this.fileName = '',
    this.mimeType = '',
    this.size = 0,
    this.durationSeconds,
  });

  final String id;
  final String filePath;
  final String fileName;
  final String mimeType;
  final int size;
  final int? durationSeconds;

  String get url => filePath.startsWith('http://') || filePath.startsWith('https://')
      ? filePath
      : AppConfig.absolute(filePath);

  bool get isImage => mimeType.startsWith('image/') || RegExp(r'\.(png|jpe?g|gif|webp|bmp)$', caseSensitive: false).hasMatch(fileName);
  bool get isAudio => mimeType.startsWith('audio/') || RegExp(r'\.(m4a|mp3|ogg|oga|wav|aac|flac|weba)$', caseSensitive: false).hasMatch(fileName);
  /// Любое аудио-вложение — голосовое (как в веб-версии: `mime_type` начинается
  /// с `audio/`). Длительность может отсутствовать у старых записей — её
  /// дочитывает плеер из метаданных файла.
  bool get isVoice => isAudio;

  factory ChatAttachment.fromJson(Map<String, dynamic> j) {
    final path = nonEmpty(j['file_path'] ?? j['url'] ?? j['file_url']) ?? '';
    return ChatAttachment(
      id: '${j['id'] ?? ''}',
      filePath: path,
      fileName: (j['file_name'] ?? '').toString(),
      mimeType: (j['mime_type'] ?? '').toString(),
      size: asInt(j['size']),
      durationSeconds: j['duration_seconds'] == null ? null : asInt(j['duration_seconds']),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.text,
    required this.isMine,
    this.createdAt,
    this.image,
    this.isRead = true,
    this.readAt,
    this.isAi = false,
    this.senderName,
    this.senderAvatar,
    this.attachments = const [],
  });

  final String id;
  final String text;
  final bool isMine;
  final String? createdAt;
  final String? image;
  final bool isRead;
  final String? readAt;
  final bool isAi;
  final String? senderName;
  final String? senderAvatar;
  final List<ChatAttachment> attachments;

  bool get hasReadReceipt => isMine && readAt != null;
  bool get hasVoice => attachments.any((a) => a.isVoice);

  factory ChatMessage.fromJson(Map<String, dynamic> j, {String? currentUserId}) {
    final sender = (j['sender_id'] ?? j['user_id'] ?? j['from_user_id'])?.toString();
    final mine = j['is_mine'] != null ? asBool(j['is_mine']) : (currentUserId != null && sender == currentUserId);
    final raw = j['attachments'];
    final attachments = <ChatAttachment>[];
    if (raw is List) {
      for (final a in raw) {
        if (a is Map) attachments.add(ChatAttachment.fromJson(Map<String, dynamic>.from(a)));
      }
    }
    String? attachmentImage;
    for (final a in attachments) {
      if (a.isImage) {
        attachmentImage = a.filePath;
        break;
      }
    }
    return ChatMessage(
      id: '${j['id'] ?? ''}',
      text: (j['text'] ?? j['content'] ?? j['message'] ?? j['body'] ?? '').toString(),
      isMine: mine,
      createdAt: nonEmpty(j['created_at'] ?? j['sent_at']),
      image: nonEmpty(j['image'] ?? j['image_url']) ?? attachmentImage,
      isRead: j['is_read'] != null ? asBool(j['is_read']) : (j['read_at'] != null || !mine),
      readAt: nonEmpty(j['read_at']),
      isAi: asBool(j['is_ai']),
      senderName: nonEmpty(j['sender_name']),
      senderAvatar: nonEmpty(j['sender_avatar']),
      attachments: attachments,
    );
  }
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    this.body = '',
    this.createdAt,
    this.isRead = false,
    this.type = 'system',
    this.link,
  });

  final String id;
  final String title;
  final String body;
  final String? createdAt;
  final bool isRead;
  final String type;
  final String? link;

  factory AppNotification.fromJson(Map<String, dynamic> j) {
    return AppNotification(
      id: '${j['id'] ?? ''}',
      title: (j['title'] ?? 'Уведомление').toString(),
      body: (j['body'] ?? j['message'] ?? j['text'] ?? '').toString(),
      createdAt: nonEmpty(j['created_at']),
      isRead: asBool(j['is_read'] ?? j['read']),
      type: (j['type'] ?? 'system').toString(),
      link: nonEmpty(j['link'] ?? j['url']),
    );
  }
}

class WalletTransaction {
  const WalletTransaction({
    required this.id,
    required this.title,
    required this.amount,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String title;
  final double amount;
  final String status;
  final String? createdAt;

  factory WalletTransaction.fromJson(Map<String, dynamic> j) {
    return WalletTransaction(
      id: '${j['id'] ?? ''}',
      title: (j['title'] ?? j['description'] ?? j['type'] ?? 'Операция').toString(),
      amount: asDouble(j['amount']),
      status: (j['status'] ?? 'completed').toString(),
      createdAt: nonEmpty(j['created_at']),
    );
  }
}
