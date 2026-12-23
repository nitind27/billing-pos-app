import 'pos_models.dart';

class CustomerAccountModel {
  CustomerAccountModel({
    required this.id,
    required this.name,
    required this.phone,
    this.email,
    this.city,
    this.address,
    this.photoUrl,
    this.createdAt = '',
  });

  final String id;
  final String name;
  final String phone;
  final String? email;
  final String? city;
  final String? address;
  final String? photoUrl;
  final String createdAt;

  factory CustomerAccountModel.fromJson(Map<String, dynamic> json) {
    return CustomerAccountModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Customer').toString(),
      phone: (json['phone'] ?? '').toString(),
      email: json['email']?.toString(),
      city: json['city']?.toString(),
      address: json['address']?.toString(),
      photoUrl: json['photoUrl']?.toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        if (email != null) 'email': email,
        if (city != null) 'city': city,
        if (address != null) 'address': address,
        if (photoUrl != null) 'photoUrl': photoUrl,
        'createdAt': createdAt,
      };
}

class CustomerCrossStoreSummary {
  const CustomerCrossStoreSummary({
    this.totalBills = 0,
    this.totalSpent = 0,
    this.totalLoyaltyPoints = 0,
    this.totalBalanceDue = 0,
    this.activeOrdersCount = 0,
    this.linkedStoresCount = 0,
  });

  final int totalBills;
  final double totalSpent;
  final int totalLoyaltyPoints;
  final double totalBalanceDue;
  final int activeOrdersCount;
  final int linkedStoresCount;

  factory CustomerCrossStoreSummary.fromJson(Map<String, dynamic> json) {
    return CustomerCrossStoreSummary(
      totalBills: toInt(json['totalBills']),
      totalSpent: toDouble(json['totalSpent']),
      totalLoyaltyPoints: toInt(json['totalLoyaltyPoints']),
      totalBalanceDue: toDouble(json['totalBalanceDue']),
      activeOrdersCount: toInt(json['activeOrdersCount']),
      linkedStoresCount: toInt(json['linkedStoresCount']),
    );
  }

  Map<String, dynamic> toJson() => {
        'totalBills': totalBills,
        'totalSpent': totalSpent,
        'totalLoyaltyPoints': totalLoyaltyPoints,
        'totalBalanceDue': totalBalanceDue,
        'activeOrdersCount': activeOrdersCount,
        'linkedStoresCount': linkedStoresCount,
      };
}

class CustomerSession {
  CustomerSession({
    required this.token,
    required this.serverUrl,
    required this.customer,
    this.summary = const CustomerCrossStoreSummary(),
  });

  final String token;
  final String serverUrl;
  final CustomerAccountModel customer;
  final CustomerCrossStoreSummary summary;

  CustomerSession copyWith({
    String? token,
    String? serverUrl,
    CustomerAccountModel? customer,
    CustomerCrossStoreSummary? summary,
  }) {
    return CustomerSession(
      token: token ?? this.token,
      serverUrl: serverUrl ?? this.serverUrl,
      customer: customer ?? this.customer,
      summary: summary ?? this.summary,
    );
  }

  factory CustomerSession.fromJson(Map<String, dynamic> json) {
    return CustomerSession(
      token: (json['token'] ?? '').toString(),
      serverUrl: (json['serverUrl'] ?? '').toString(),
      customer: CustomerAccountModel.fromJson(
        (json['customer'] as Map<String, dynamic>?) ?? const {},
      ),
      summary: json['summary'] is Map<String, dynamic>
          ? CustomerCrossStoreSummary.fromJson(
              json['summary'] as Map<String, dynamic>,
            )
          : const CustomerCrossStoreSummary(),
    );
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'serverUrl': serverUrl,
        'customer': customer.toJson(),
        'summary': summary.toJson(),
      };
}

class PublicStoreCard {
  PublicStoreCard({
    required this.id,
    required this.name,
    required this.category,
    required this.businessCategoryCode,
    required this.categoryLabel,
    this.city,
    this.address,
    required this.phone,
    this.logoUrl,
    this.tagline,
    this.upiId,
    this.upiName,
    this.gstEnabled = true,
    this.taxInclusive = true,
    this.productCount = 0,
    required this.features,
    this.myLoyaltyPoints = 0,
    this.myVisitCount = 0,
    this.myBalanceDue = 0,
    this.myBillsCount = 0,
  });

  final String id;
  final String name;
  final String category;
  final String businessCategoryCode;
  final String categoryLabel;
  final String? city;
  final String? address;
  final String phone;
  final String? logoUrl;
  final String? tagline;
  final String? upiId;
  final String? upiName;
  final bool gstEnabled;
  final bool taxInclusive;
  final int productCount;
  final CategoryFeaturesModel features;
  final int myLoyaltyPoints;
  final int myVisitCount;
  final double myBalanceDue;
  final int myBillsCount;

  factory PublicStoreCard.fromJson(Map<String, dynamic> json) {
    final code =
        (json['businessCategoryCode'] ?? json['category'] ?? 'GENERAL').toString();
    return PublicStoreCard(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Store').toString(),
      category: (json['category'] ?? 'GENERAL').toString(),
      businessCategoryCode: code,
      categoryLabel: (json['categoryLabel'] ?? code).toString(),
      city: json['city']?.toString(),
      address: json['address']?.toString(),
      phone: (json['phone'] ?? '').toString(),
      logoUrl: json['logoUrl']?.toString(),
      tagline: json['tagline']?.toString(),
      upiId: json['upiId']?.toString(),
      upiName: json['upiName']?.toString(),
      gstEnabled: json['gstEnabled'] != false,
      taxInclusive: json['taxInclusive'] != false,
      productCount: toInt(json['productCount']),
      features: CategoryFeaturesModel.fromJson(
        json['categoryFeatures'] is Map<String, dynamic>
            ? json['categoryFeatures'] as Map<String, dynamic>
            : null,
        fallbackCode: code,
        fallbackCategory: json['category']?.toString(),
      ),
      myLoyaltyPoints: toInt(json['myLoyaltyPoints']),
      myVisitCount: toInt(json['myVisitCount']),
      myBalanceDue: toDouble(json['myBalanceDue']),
      myBillsCount: toInt(json['myBillsCount']),
    );
  }
}

class CustomerOrderModel {
  CustomerOrderModel({
    required this.id,
    required this.storeId,
    required this.kotNo,
    required this.orderType,
    required this.channel,
    required this.status,
    this.tableName,
    this.deliveryAddress,
    this.notes,
    this.invoiceId,
    required this.items,
    required this.totalAmount,
    required this.createdAt,
    this.storeName,
    this.storeLogoUrl,
    this.storePhone,
    this.storeCategoryCode,
  });

  final String id;
  final String storeId;
  final String kotNo;
  final String orderType;
  final String channel;
  final String status;
  final String? tableName;
  final String? deliveryAddress;
  final String? notes;
  final String? invoiceId;
  final List<KitchenOrderItemModel> items;
  final double totalAmount;
  final String createdAt;
  final String? storeName;
  final String? storeLogoUrl;
  final String? storePhone;
  final String? storeCategoryCode;

  factory CustomerOrderModel.fromJson(Map<String, dynamic> json) {
    final store = json['store'] is Map<String, dynamic>
        ? json['store'] as Map<String, dynamic>
        : null;
    return CustomerOrderModel(
      id: (json['id'] ?? '').toString(),
      storeId: (json['storeId'] ?? '').toString(),
      kotNo: (json['kotNo'] ?? '').toString(),
      orderType: (json['orderType'] ?? 'ONLINE').toString(),
      channel: (json['channel'] ?? 'APP').toString(),
      status: (json['status'] ?? 'PREPARING').toString(),
      tableName: json['tableName']?.toString(),
      deliveryAddress: json['deliveryAddress']?.toString(),
      notes: json['notes']?.toString(),
      invoiceId: json['invoiceId']?.toString(),
      items: (json['items'] is List ? json['items'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(KitchenOrderItemModel.fromJson)
          .toList(),
      totalAmount: toDouble(json['totalAmount']),
      createdAt: (json['createdAt'] ?? '').toString(),
      storeName: store?['name']?.toString(),
      storeLogoUrl: store?['logoUrl']?.toString(),
      storePhone: store?['phone']?.toString(),
      storeCategoryCode:
          (store?['businessCategoryCode'] ?? store?['category'])?.toString(),
    );
  }
}

class CustomerBillModel {
  CustomerBillModel({
    required this.invoice,
    required this.storeName,
    this.storeLogoUrl,
    this.storePhone,
    this.storeAddress,
    this.storeCity,
    this.storeGstin,
    this.storeUpiId,
    this.storeUpiName,
    this.storeFooterNote,
    this.storeCategoryCode,
  });

  final PosInvoice invoice;
  final String storeName;
  final String? storeLogoUrl;
  final String? storePhone;
  final String? storeAddress;
  final String? storeCity;
  final String? storeGstin;
  final String? storeUpiId;
  final String? storeUpiName;
  final String? storeFooterNote;
  final String? storeCategoryCode;

  StoreProfile toStoreProfileFallback() {
    return StoreProfile(
      id: invoice.id,
      name: storeName,
      category: 'GENERAL',
      businessCategoryCode: storeCategoryCode,
      ownerName: '',
      phone: storePhone ?? '',
      address: storeAddress,
      city: storeCity,
      gstin: storeGstin,
      upiId: storeUpiId,
      upiName: storeUpiName,
      showUpiQrOnScanner: false,
      invoicePrefix: 'INV',
      gstEnabled: invoice.taxAmount > 0,
      taxInclusive: true,
      footerNote: storeFooterNote,
      logoUrl: storeLogoUrl,
    );
  }

  factory CustomerBillModel.fromJson(Map<String, dynamic> json) {
    final store = json['store'] is Map<String, dynamic>
        ? json['store'] as Map<String, dynamic>
        : null;
    return CustomerBillModel(
      invoice: PosInvoice.fromJson(json),
      storeName: (store?['name'] ?? 'Store').toString(),
      storeLogoUrl: store?['logoUrl']?.toString(),
      storePhone: store?['phone']?.toString(),
      storeAddress: store?['address']?.toString(),
      storeCity: store?['city']?.toString(),
      storeGstin: store?['gstin']?.toString(),
      storeUpiId: store?['upiId']?.toString(),
      storeUpiName: store?['upiName']?.toString(),
      storeFooterNote: store?['footerNote']?.toString(),
      storeCategoryCode:
          (store?['businessCategoryCode'] ?? store?['category'])?.toString(),
    );
  }
}

class CustomerKhataStoreCard {
  CustomerKhataStoreCard({
    required this.customerId,
    required this.storeId,
    required this.storeName,
    this.storePhone,
    this.storeCity,
    this.storeLogoUrl,
    this.upiId,
    this.upiName,
    required this.businessCategoryCode,
    this.loyaltyPoints = 0,
    this.visitCount = 0,
    this.totalBilled = 0,
    this.totalPaid = 0,
    this.balanceDue = 0,
  });

  final String customerId;
  final String storeId;
  final String storeName;
  final String? storePhone;
  final String? storeCity;
  final String? storeLogoUrl;
  final String? upiId;
  final String? upiName;
  final String businessCategoryCode;
  final int loyaltyPoints;
  final int visitCount;
  final double totalBilled;
  final double totalPaid;
  final double balanceDue;

  factory CustomerKhataStoreCard.fromJson(Map<String, dynamic> json) {
    return CustomerKhataStoreCard(
      customerId: (json['customerId'] ?? '').toString(),
      storeId: (json['storeId'] ?? '').toString(),
      storeName: (json['storeName'] ?? 'Store').toString(),
      storePhone: json['storePhone']?.toString(),
      storeCity: json['storeCity']?.toString(),
      storeLogoUrl: json['storeLogoUrl']?.toString(),
      upiId: json['upiId']?.toString(),
      upiName: json['upiName']?.toString(),
      businessCategoryCode: (json['businessCategoryCode'] ?? 'GENERAL').toString(),
      loyaltyPoints: toInt(json['loyaltyPoints']),
      visitCount: toInt(json['visitCount']),
      totalBilled: toDouble(json['totalBilled']),
      totalPaid: toDouble(json['totalPaid']),
      balanceDue: toDouble(json['balanceDue']),
    );
  }
}
