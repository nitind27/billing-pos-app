import 'dart:convert';

import 'scanner_models.dart';

double toDouble(dynamic value, [double fallback = 0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? fallback;
}

int toInt(dynamic value, [int fallback = 0]) {
  if (value == null) return fallback;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString()) ?? fallback;
}

String buildUpiLink({
  required String upiId,
  required String upiName,
  required double amount,
  required String invoiceNo,
}) {
  final params = {
    'pa': upiId.trim(),
    'pn': upiName.trim().isEmpty ? 'Store Payment' : upiName.trim(),
    'am': amount.toStringAsFixed(2),
    'cu': 'INR',
    'tn': 'Bill $invoiceNo',
  };
  return Uri(scheme: 'upi', host: 'pay', queryParameters: params).toString();
}

String formatInr(double amount) {
  final neg = amount < 0;
  final abs = amount.abs();
  final fixed = abs.toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final decPart = parts[1];

  String formatted;
  if (intPart.length <= 3) {
    formatted = intPart;
  } else {
    final last3 = intPart.substring(intPart.length - 3);
    var rest = intPart.substring(0, intPart.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    formatted = '${groups.join(',')},$last3';
  }
  return '${neg ? '-' : ''}₹$formatted${decPart == '00' ? '' : '.$decPart'}';
}

String formatQtyClean(double q) {
  if (q == q.roundToDouble()) return q.toInt().toString();
  return q
      .toStringAsFixed(2)
      .replaceAll(RegExp(r'0+$'), '')
      .replaceAll(RegExp(r'\.$'), '');
}

bool isServiceUnitFlutter(String? unit) {
  if (unit == null) return false;
  return const {
    'service',
    'job',
    'hr',
    'night',
    'session',
    'visit',
    'appointment',
    'km',
    'test',
    'report',
    'month',
    'pass',
  }.contains(unit.trim().toLowerCase());
}

class CategoryFeaturesModel {
  const CategoryFeaturesModel({
    this.hasSizeColor = false,
    this.hasExpiryBatch = false,
    this.hasLooseWeight = false,
    this.hasSerialImei = false,
    this.hasKotTable = false,
    this.hasShortcodes = false,
    this.isServiceIndustry = false,
    this.enableTablesKot = false,
    this.enableKdsKitchen = false,
    this.enableOnlineOrders = false,
    this.enableRecipes = false,
    this.enableCrmLoyalty = true,
    this.enableShiftClose = true,
    this.enablePurchases = true,
    this.enableReturnExchange = true,
    this.enableCreditLedger = true,
    this.enableExpenses = true,
    this.enableVoiceBilling = true,
    this.enableBarcodeTags = true,
  });

  final bool hasSizeColor;
  final bool hasExpiryBatch;
  final bool hasLooseWeight;
  final bool hasSerialImei;
  final bool hasKotTable;
  final bool hasShortcodes;
  final bool isServiceIndustry;
  final bool enableTablesKot;
  final bool enableKdsKitchen;
  final bool enableOnlineOrders;
  final bool enableRecipes;
  final bool enableCrmLoyalty;
  final bool enableShiftClose;
  final bool enablePurchases;
  final bool enableReturnExchange;
  final bool enableCreditLedger;
  final bool enableExpenses;
  final bool enableVoiceBilling;
  final bool enableBarcodeTags;

  factory CategoryFeaturesModel.fromJson(
    Map<String, dynamic>? json, {
    String? fallbackCode,
    String? fallbackCategory,
  }) {
    final code = (fallbackCode ?? fallbackCategory ?? 'GENERAL').toUpperCase();
    final isHospitality =
        code == 'RESTAURANT_CAFE' || code == 'HOTEL_RESORT';
    final isServiceStation =
        code == 'SALON_SPA' ||
        code == 'REPAIR_SERVICE' ||
        code == 'CLINIC_LAB' ||
        code == 'LAUNDRY_DRYCLEAN';
    final defaultKot = isHospitality || isServiceStation;
    final defaultOnline =
        defaultKot || code == 'SWEET_SHOP' || code == 'FITNESS_GYM';
    final isSvcMode =
        code == 'HOTEL_RESORT' || isServiceStation || code == 'FITNESS_GYM';

    if (json == null) {
      return CategoryFeaturesModel(
        hasSizeColor: code == 'CLOTH_RETAIL' ||
            code == 'ELECTRONICS' ||
            code == 'HARDWARE_PAINT' ||
            code == 'JEWELLERY' ||
            code == 'GENERAL',
        hasExpiryBatch: code == 'GROCERY' ||
            code == 'SWEET_SHOP' ||
            code == 'MEDICAL_PHARMA' ||
            code == 'SALON_SPA' ||
            code == 'FITNESS_GYM',
        hasLooseWeight: code == 'GROCERY' ||
            code == 'SWEET_SHOP' ||
            code == 'HARDWARE_PAINT' ||
            code == 'JEWELLERY' ||
            code == 'LAUNDRY_DRYCLEAN' ||
            code == 'GENERAL',
        hasSerialImei: code == 'ELECTRONICS' || code == 'REPAIR_SERVICE',
        hasKotTable: defaultKot,
        hasShortcodes:
            defaultKot || code == 'SWEET_SHOP' || code == 'FITNESS_GYM',
        isServiceIndustry: isSvcMode,
        enableTablesKot: defaultKot,
        enableKdsKitchen: defaultKot,
        enableOnlineOrders: defaultOnline,
        enableRecipes:
            isHospitality || code == 'SALON_SPA' || code == 'REPAIR_SERVICE' || code == 'SWEET_SHOP',
        enableCrmLoyalty: code == 'CLOTH_RETAIL' ||
            code == 'SALON_SPA' ||
            code == 'FITNESS_GYM',
        enableShiftClose: true,
        enablePurchases: code == 'CLOTH_RETAIL' ||
            code == 'GROCERY' ||
            code == 'RESTAURANT_CAFE' ||
            code == 'MEDICAL_PHARMA' ||
            code == 'ELECTRONICS' ||
            code == 'REPAIR_SERVICE' ||
            code == 'HARDWARE_PAINT' ||
            code == 'JEWELLERY' ||
            code == 'GENERAL',
        enableReturnExchange: code == 'CLOTH_RETAIL' ||
            code == 'GROCERY' ||
            code == 'MEDICAL_PHARMA' ||
            code == 'ELECTRONICS' ||
            code == 'REPAIR_SERVICE' ||
            code == 'HARDWARE_PAINT' ||
            code == 'JEWELLERY' ||
            code == 'GENERAL',
        enableCreditLedger: code == 'GROCERY' ||
            code == 'ELECTRONICS' ||
            code == 'HARDWARE_PAINT' ||
            code == 'JEWELLERY' ||
            code == 'GENERAL',
        enableExpenses: code == 'GROCERY' ||
            code == 'RESTAURANT_CAFE' ||
            code == 'HARDWARE_PAINT' ||
            code == 'GENERAL',
        enableVoiceBilling: true,
        enableBarcodeTags: code == 'CLOTH_RETAIL' ||
            code == 'GROCERY' ||
            code == 'SWEET_SHOP' ||
            code == 'MEDICAL_PHARMA' ||
            code == 'ELECTRONICS' ||
            code == 'REPAIR_SERVICE' ||
            code == 'HARDWARE_PAINT' ||
            code == 'JEWELLERY' ||
            code == 'LAUNDRY_DRYCLEAN' ||
            code == 'GENERAL',
      );
    }

    final base = CategoryFeaturesModel.fromJson(
      null,
      fallbackCode: fallbackCode,
      fallbackCategory: fallbackCategory,
    );
    bool pickBool(String key, bool fb) =>
        json[key] is bool ? json[key] as bool : fb;

    final kotFlag = json['enableTablesKot'] is bool
        ? json['enableTablesKot'] as bool
        : json['hasKotTable'] is bool
        ? json['hasKotTable'] as bool
        : base.enableTablesKot;
    return CategoryFeaturesModel(
      hasSizeColor: isHospitality ? false : pickBool('hasSizeColor', base.hasSizeColor),
      hasExpiryBatch: pickBool('hasExpiryBatch', base.hasExpiryBatch),
      hasLooseWeight: pickBool('hasLooseWeight', base.hasLooseWeight),
      hasSerialImei: pickBool('hasSerialImei', base.hasSerialImei),
      hasKotTable: kotFlag,
      hasShortcodes: pickBool('hasShortcodes', base.hasShortcodes),
      isServiceIndustry: pickBool('isServiceIndustry', base.isServiceIndustry),
      enableTablesKot: kotFlag,
      enableKdsKitchen: pickBool('enableKdsKitchen', base.enableKdsKitchen),
      enableOnlineOrders: pickBool('enableOnlineOrders', base.enableOnlineOrders),
      enableRecipes: pickBool('enableRecipes', base.enableRecipes),
      enableCrmLoyalty: pickBool('enableCrmLoyalty', base.enableCrmLoyalty),
      enableShiftClose: pickBool('enableShiftClose', base.enableShiftClose),
      enablePurchases: pickBool('enablePurchases', base.enablePurchases),
      enableReturnExchange: pickBool('enableReturnExchange', base.enableReturnExchange),
      enableCreditLedger: pickBool('enableCreditLedger', base.enableCreditLedger),
      enableExpenses: pickBool('enableExpenses', base.enableExpenses),
      enableVoiceBilling: pickBool('enableVoiceBilling', base.enableVoiceBilling),
      enableBarcodeTags: pickBool('enableBarcodeTags', base.enableBarcodeTags),
    );
  }

  Map<String, dynamic> toJson() => {
        'hasSizeColor': hasSizeColor,
        'hasExpiryBatch': hasExpiryBatch,
        'hasLooseWeight': hasLooseWeight,
        'hasSerialImei': hasSerialImei,
        'hasKotTable': hasKotTable,
        'hasShortcodes': hasShortcodes,
        'isServiceIndustry': isServiceIndustry,
        'enableTablesKot': enableTablesKot,
        'enableKdsKitchen': enableKdsKitchen,
        'enableOnlineOrders': enableOnlineOrders,
        'enableRecipes': enableRecipes,
        'enableCrmLoyalty': enableCrmLoyalty,
        'enableShiftClose': enableShiftClose,
        'enablePurchases': enablePurchases,
        'enableReturnExchange': enableReturnExchange,
        'enableCreditLedger': enableCreditLedger,
        'enableExpenses': enableExpenses,
        'enableVoiceBilling': enableVoiceBilling,
        'enableBarcodeTags': enableBarcodeTags,
      };
}

class StoreProfile {
  StoreProfile({
    required this.id,
    required this.name,
    required this.category,
    required this.ownerName,
    required this.phone,
    this.altPhone,
    this.email,
    this.address,
    this.city,
    this.state,
    this.gstin,
    this.defaultHsn,
    this.upiId,
    this.upiName,
    required this.showUpiQrOnScanner,
    required this.invoicePrefix,
    required this.gstEnabled,
    required this.taxInclusive,
    this.footerNote,
    this.planName,
    this.logoUrl,
    this.tagline,
    this.signatureText,
    this.businessCategoryCode,
    this.featureOverrides,
    CategoryFeaturesModel? features,
  }) : features = features ??
            CategoryFeaturesModel.fromJson(
              null,
              fallbackCode: businessCategoryCode,
              fallbackCategory: category,
            );

  final String id;
  final String name;
  final String category;
  final String ownerName;
  final String phone;
  final String? altPhone;
  final String? email;
  final String? address;
  final String? city;
  final String? state;
  final String? gstin;
  final String? defaultHsn;
  final String? upiId;
  final String? upiName;
  final bool showUpiQrOnScanner;
  final String invoicePrefix;
  final bool gstEnabled;
  final bool taxInclusive;
  final String? footerNote;
  final String? planName;
  final String? logoUrl;
  final String? tagline;
  final String? signatureText;
  final String? businessCategoryCode;
  final Map<String, dynamic>? featureOverrides;
  final CategoryFeaturesModel features;

  factory StoreProfile.fromJson(Map<String, dynamic> json) {
    final plan = json['plan'] is Map<String, dynamic>
        ? json['plan'] as Map<String, dynamic>
        : null;
    return StoreProfile(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Store').toString(),
      category: (json['category'] ?? 'GENERAL').toString(),
      ownerName: (json['ownerName'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      altPhone: json['altPhone']?.toString(),
      email: json['email']?.toString(),
      address: json['address']?.toString(),
      city: json['city']?.toString(),
      state: json['state']?.toString(),
      gstin: json['gstin']?.toString(),
      defaultHsn: json['defaultHsn']?.toString(),
      upiId: json['upiId']?.toString(),
      upiName: json['upiName']?.toString(),
      showUpiQrOnScanner: json['showUpiQrOnScanner'] == true,
      invoicePrefix: (json['invoicePrefix'] ?? 'INV').toString(),
      gstEnabled: json['gstEnabled'] != false,
      taxInclusive: json['taxInclusive'] != false,
      footerNote: json['footerNote']?.toString(),
      planName: plan?['name']?.toString(),
      logoUrl: json['logoUrl']?.toString(),
      tagline: json['tagline']?.toString(),
      signatureText: json['signatureText']?.toString(),
      businessCategoryCode: json['businessCategoryCode']?.toString(),
      featureOverrides: json['featureOverrides'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(json['featureOverrides'] as Map)
          : null,
      features: CategoryFeaturesModel.fromJson(
        json['categoryFeatures'] is Map<String, dynamic>
            ? json['categoryFeatures'] as Map<String, dynamic>
            : null,
        fallbackCode: json['businessCategoryCode']?.toString(),
        fallbackCategory: json['category']?.toString(),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'ownerName': ownerName,
        'phone': phone,
        'altPhone': altPhone,
        'email': email,
        'address': address,
        'city': city,
        'state': state,
        'gstin': gstin,
        'defaultHsn': defaultHsn,
        'upiId': upiId,
        'upiName': upiName,
        'showUpiQrOnScanner': showUpiQrOnScanner,
        'invoicePrefix': invoicePrefix,
        'gstEnabled': gstEnabled,
        'taxInclusive': taxInclusive,
        'footerNote': footerNote,
        'logoUrl': logoUrl,
        'tagline': tagline,
        'signatureText': signatureText,
        'businessCategoryCode': businessCategoryCode,
        'featureOverrides': featureOverrides,
        'categoryFeatures': features.toJson(),
        if (planName != null) 'plan': {'name': planName},
      };
}

class UserSession {
  UserSession({
    required this.token,
    required this.serverUrl,
    required this.userId,
    required this.name,
    required this.email,
    required this.role,
    this.storeId,
    this.store,
    this.linkedStation,
    this.menuAccess,
  });

  final String token;
  final String serverUrl;
  final String userId;
  final String name;
  final String email;
  final String role;
  final String? storeId;
  final StoreProfile? store;
  final PairedStation? linkedStation;
  final List<String>? menuAccess;

  bool get isManagerOrOwner =>
      role == 'STORE_OWNER' || role == 'MANAGER' || role == 'SUPER_ADMIN';

  bool get isWaiter => role == 'WAITER';
  bool get isChef => role == 'CHEF';

  bool get canBill =>
      role == 'STORE_OWNER' ||
      role == 'MANAGER' ||
      role == 'CASHIER' ||
      role == 'SUPER_ADMIN';

  bool get canTakeOrders =>
      canBill || role == 'WAITER';

  bool get canViewKitchen =>
      canTakeOrders || role == 'CHEF';

  bool get canManageStock =>
      role == 'STORE_OWNER' ||
      role == 'MANAGER' ||
      role == 'SCANNER_STAFF' ||
      role == 'SUPER_ADMIN';

  bool get canViewBills =>
      role == 'STORE_OWNER' ||
      role == 'MANAGER' ||
      role == 'CASHIER' ||
      role == 'SUPER_ADMIN';

  bool get canViewLedger =>
      role == 'STORE_OWNER' ||
      role == 'MANAGER' ||
      role == 'CASHIER' ||
      role == 'SUPER_ADMIN';

  bool get canViewDashboard =>
      role == 'STORE_OWNER' || role == 'MANAGER' || role == 'SUPER_ADMIN';

  bool canOpenMenu(String key) {
    if (isManagerOrOwner) return true;
    final access = (menuAccess != null && menuAccess!.isNotEmpty)
        ? menuAccess!
        : defaultMenuAccessForRole(role);
    return access.contains(key);
  }

  static List<String> defaultMenuAccessForRole(String role) {
    switch (role) {
      case 'WAITER':
        return const ['tables', 'live_orders', 'kitchen'];
      case 'CHEF':
        return const ['kitchen'];
      case 'SCANNER_STAFF':
        return const ['stock', 'scanner'];
      case 'CASHIER':
        return const ['tables', 'pos', 'bills', 'live_orders'];
      default:
        return const ['pos', 'bills'];
    }
  }

  String get roleLabel {
    switch (role) {
      case 'STORE_OWNER':
        return 'Store Owner';
      case 'MANAGER':
        return 'Store Manager';
      case 'WAITER':
        return 'Waiter / Captain';
      case 'CHEF':
        return 'Chef / Kitchen Cook';
      case 'CASHIER':
        return 'Cashier';
      case 'SCANNER_STAFF':
        return 'Scanner Staff';
      case 'SUPER_ADMIN':
        return 'Super Admin';
      default:
        return role;
    }
  }

  UserSession copyWith({
    StoreProfile? store,
    PairedStation? linkedStation,
    bool clearLinkedStation = false,
    List<String>? menuAccess,
  }) {
    return UserSession(
      token: token,
      serverUrl: serverUrl,
      userId: userId,
      name: name,
      email: email,
      role: role,
      storeId: storeId,
      store: store ?? this.store,
      linkedStation:
          clearLinkedStation ? null : (linkedStation ?? this.linkedStation),
      menuAccess: menuAccess ?? this.menuAccess,
    );
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'serverUrl': serverUrl,
        'userId': userId,
        'name': name,
        'email': email,
        'role': role,
        'storeId': storeId,
        'store': store?.toJson(),
        'linkedStation': linkedStation?.toJson(),
        if (menuAccess != null) 'menuAccess': menuAccess,
      };

  String toRawJson() => jsonEncode(toJson());

  factory UserSession.fromJson(Map<String, dynamic> json) {
    return UserSession(
      token: (json['token'] ?? '').toString(),
      serverUrl: (json['serverUrl'] ?? '').toString(),
      userId: (json['userId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'CASHIER').toString(),
      storeId: json['storeId']?.toString(),
      store: json['store'] is Map<String, dynamic>
          ? StoreProfile.fromJson(json['store'] as Map<String, dynamic>)
          : null,
      linkedStation: json['linkedStation'] is Map<String, dynamic>
          ? PairedStation.fromJson(
              json['linkedStation'] as Map<String, dynamic>,
            )
          : null,
      menuAccess: json['menuAccess'] is List
          ? (json['menuAccess'] as List).map((e) => e.toString()).toList()
          : null,
    );
  }
}

class PosProduct {
  PosProduct({
    required this.id,
    required this.storeId,
    required this.name,
    required this.sku,
    required this.barcode,
    required this.category,
    this.brand,
    this.size,
    this.color,
    required this.unit,
    this.packSize,
    required this.allowDecimalQty,
    this.hsnCode,
    this.imageUrl,
    required this.costPrice,
    required this.mrp,
    required this.sellingPrice,
    required this.gstRate,
    required this.stockQty,
    required this.lowStockAt,
    required this.isActive,
  });

  final String id;
  final String storeId;
  final String name;
  final String sku;
  final String barcode;
  final String category;
  final String? brand;
  final String? size;
  final String? color;
  final String unit;
  final String? packSize;
  final bool allowDecimalQty;
  final String? hsnCode;
  final String? imageUrl;
  final double costPrice;
  final double mrp;
  final double sellingPrice;
  final double gstRate;
  final double stockQty;
  final double lowStockAt;
  final bool isActive;

  bool get isOutOfStock => stockQty <= 0;
  bool get isLowStock => stockQty > 0 && stockQty <= lowStockAt;

  static String? resolveImageUrl(String serverUrl, String? rawUrl) {
    final clean = (rawUrl ?? '').trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('data:') ||
        clean.startsWith('http://') ||
        clean.startsWith('https://')) {
      return clean;
    }
    final base = serverUrl.endsWith('/')
        ? serverUrl.substring(0, serverUrl.length - 1)
        : serverUrl;
    final path = clean.startsWith('/') ? clean : '/$clean';
    return '$base$path';
  }

  PosProduct copyWith({
    double? stockQty,
    String? imageUrl,
    double? gstRate,
    double? sellingPrice,
    String? unit,
  }) {
    return PosProduct(
      id: id,
      storeId: storeId,
      name: name,
      sku: sku,
      barcode: barcode,
      category: category,
      brand: brand,
      size: size,
      color: color,
      unit: unit ?? this.unit,
      packSize: packSize,
      allowDecimalQty: allowDecimalQty,
      hsnCode: hsnCode,
      imageUrl: imageUrl ?? this.imageUrl,
      costPrice: costPrice,
      mrp: mrp,
      sellingPrice: sellingPrice ?? this.sellingPrice,
      gstRate: gstRate ?? this.gstRate,
      stockQty: stockQty ?? this.stockQty,
      lowStockAt: lowStockAt,
      isActive: isActive,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'storeId': storeId,
        'name': name,
        'sku': sku,
        'barcode': barcode,
        'category': category,
        'brand': brand,
        'size': size,
        'color': color,
        'unit': unit,
        'packSize': packSize,
        'allowDecimalQty': allowDecimalQty,
        'hsnCode': hsnCode,
        'imageUrl': imageUrl,
        'costPrice': costPrice,
        'mrp': mrp,
        'sellingPrice': sellingPrice,
        'gstRate': gstRate,
        'stockQty': stockQty,
        'lowStockAt': lowStockAt,
        'isActive': isActive,
      };

  factory PosProduct.fromJson(Map<String, dynamic> json) {
    return PosProduct(
      id: (json['id'] ?? '').toString(),
      storeId: (json['storeId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      sku: (json['sku'] ?? '').toString(),
      barcode: (json['barcode'] ?? '').toString(),
      category: (json['category'] ?? 'General').toString(),
      brand: json['brand']?.toString(),
      size: json['size']?.toString(),
      color: json['color']?.toString(),
      unit: (json['unit'] ?? 'pcs').toString(),
      packSize: json['packSize']?.toString(),
      allowDecimalQty: json['allowDecimalQty'] == true,
      hsnCode: json['hsnCode']?.toString(),
      imageUrl: json['imageUrl']?.toString(),
      costPrice: toDouble(json['costPrice']),
      mrp: toDouble(json['mrp']),
      sellingPrice: toDouble(json['sellingPrice']),
      gstRate: toDouble(json['gstRate'], 5),
      stockQty: toDouble(json['stockQty']),
      lowStockAt: toDouble(json['lowStockAt'], 5),
      isActive: json['isActive'] != false,
    );
  }
}

class CartLine {
  CartLine({
    required this.product,
    required this.qty,
    this.discountPct = 0,
    this.customPrice,
  });

  final PosProduct product;
  final double qty;
  final double discountPct;
  final double? customPrice;

  double get effectivePrice => customPrice ?? product.sellingPrice;

  CartLine copyWith({
    double? qty,
    double? discountPct,
    double? customPrice,
  }) {
    return CartLine(
      product: product,
      qty: qty ?? this.qty,
      discountPct: discountPct ?? this.discountPct,
      customPrice: customPrice ?? this.customPrice,
    );
  }

  double get lineGross => effectivePrice * qty;
  double get lineNet => lineGross * (1 - (discountPct / 100));
}

class HeldBill {
  HeldBill({
    required this.id,
    required this.label,
    required this.lines,
    required this.customerName,
    required this.customerPhone,
    required this.createdAt,
  });

  final String id;
  final String label;
  final List<CartLine> lines;
  final String customerName;
  final String customerPhone;
  final DateTime createdAt;
}

class PosInvoiceItem {
  PosInvoiceItem({
    required this.id,
    this.productId,
    required this.productName,
    this.barcode,
    this.size,
    required this.unit,
    this.packSize,
    required this.qty,
    required this.mrp,
    required this.unitPrice,
    required this.discountPct,
    required this.gstRate,
    required this.taxAmount,
    required this.lineTotal,
  });

  final String id;
  final String? productId;
  final String productName;
  final String? barcode;
  final String? size;
  final String unit;
  final String? packSize;
  final double qty;
  final double mrp;
  final double unitPrice;
  final double discountPct;
  final double gstRate;
  final double taxAmount;
  final double lineTotal;

  factory PosInvoiceItem.fromJson(Map<String, dynamic> json) {
    return PosInvoiceItem(
      id: (json['id'] ?? '').toString(),
      productId: json['productId']?.toString(),
      productName: (json['productName'] ?? '').toString(),
      barcode: json['barcode']?.toString(),
      size: json['size']?.toString(),
      unit: (json['unit'] ?? 'pcs').toString(),
      packSize: json['packSize']?.toString(),
      qty: toDouble(json['qty'], 1),
      mrp: toDouble(json['mrp']),
      unitPrice: toDouble(json['unitPrice']),
      discountPct: toDouble(json['discountPct']),
      gstRate: toDouble(json['gstRate']),
      taxAmount: toDouble(json['taxAmount']),
      lineTotal: toDouble(json['lineTotal']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'productId': productId,
        'productName': productName,
        'barcode': barcode,
        'size': size,
        'unit': unit,
        'packSize': packSize,
        'qty': qty,
        'mrp': mrp,
        'unitPrice': unitPrice,
        'discountPct': discountPct,
        'gstRate': gstRate,
        'taxAmount': taxAmount,
        'lineTotal': lineTotal,
      };
}

class PosInvoice {
  PosInvoice({
    required this.id,
    required this.invoiceNo,
    this.docType = 'TAX_INVOICE',
    required this.customerName,
    this.customerPhone,
    this.customerGstin,
    this.tableName,
    this.kotNo,
    required this.subtotal,
    required this.discountType,
    required this.discountValue,
    required this.discountAmount,
    required this.taxAmount,
    required this.roundOff,
    required this.grandTotal,
    required this.paymentMode,
    required this.paymentStatus,
    required this.paidAmount,
    required this.dueAmount,
    required this.cashPaid,
    required this.upiPaid,
    required this.cardPaid,
    required this.status,
    this.notes,
    required this.createdAt,
    required this.items,
    this.cashierName,
    this.store,
  });

  final String id;
  final String invoiceNo;
  final String docType;
  final String customerName;
  final String? customerPhone;
  final String? customerGstin;
  final String? tableName;
  final String? kotNo;
  final double subtotal;
  final String discountType;
  final double discountValue;
  final double discountAmount;
  final double taxAmount;
  final double roundOff;
  final double grandTotal;
  final String paymentMode;
  final String paymentStatus;
  final double paidAmount;
  final double dueAmount;
  final double cashPaid;
  final double upiPaid;
  final double cardPaid;
  final String status;
  final String? notes;
  final DateTime createdAt;
  final List<PosInvoiceItem> items;
  final String? cashierName;
  final StoreProfile? store;

  factory PosInvoice.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] is List ? json['items'] as List : const [];
    final cashier = json['cashier'] is Map<String, dynamic>
        ? json['cashier'] as Map<String, dynamic>
        : null;
    return PosInvoice(
      id: (json['id'] ?? '').toString(),
      invoiceNo: (json['invoiceNo'] ?? '').toString(),
      docType: (json['docType'] ?? 'TAX_INVOICE').toString(),
      customerName: (json['customerName'] ?? 'Walk-in Customer').toString(),
      customerPhone: json['customerPhone']?.toString(),
      customerGstin: json['customerGstin']?.toString(),
      tableName: json['tableName']?.toString(),
      kotNo: json['kotNo']?.toString(),
      subtotal: toDouble(json['subtotal']),
      discountType: (json['discountType'] ?? 'FLAT').toString(),
      discountValue: toDouble(json['discountValue']),
      discountAmount: toDouble(json['discountAmount']),
      taxAmount: toDouble(json['taxAmount']),
      roundOff: toDouble(json['roundOff']),
      grandTotal: toDouble(json['grandTotal']),
      paymentMode: (json['paymentMode'] ?? 'CASH').toString(),
      paymentStatus: (json['paymentStatus'] ?? 'PAID').toString(),
      paidAmount: toDouble(json['paidAmount']),
      dueAmount: toDouble(json['dueAmount']),
      cashPaid: toDouble(json['cashPaid']),
      upiPaid: toDouble(json['upiPaid']),
      cardPaid: toDouble(json['cardPaid']),
      status: (json['status'] ?? 'PAID').toString(),
      notes: json['notes']?.toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(PosInvoiceItem.fromJson)
          .toList(),
      cashierName: cashier?['name']?.toString(),
      store: json['store'] is Map<String, dynamic>
          ? StoreProfile.fromJson(json['store'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'invoiceNo': invoiceNo,
        'docType': docType,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'customerGstin': customerGstin,
        'tableName': tableName,
        'kotNo': kotNo,
        'subtotal': subtotal,
        'discountType': discountType,
        'discountValue': discountValue,
        'discountAmount': discountAmount,
        'taxAmount': taxAmount,
        'roundOff': roundOff,
        'grandTotal': grandTotal,
        'paymentMode': paymentMode,
        'paymentStatus': paymentStatus,
        'paidAmount': paidAmount,
        'dueAmount': dueAmount,
        'cashPaid': cashPaid,
        'upiPaid': upiPaid,
        'cardPaid': cardPaid,
        'status': status,
        'notes': notes,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'items': items.map((i) => i.toJson()).toList(),
        if (cashierName != null) 'cashier': {'name': cashierName},
        if (store != null) 'store': store!.toJson(),
      };
}

class DashboardSummary {
  DashboardSummary({
    required this.todaySales,
    required this.todayBills,
    required this.todayTax,
    required this.todayCreditGiven,
    required this.totalReceivableDue,
    required this.cashTotal,
    required this.upiTotal,
    required this.cardTotal,
    required this.totalProducts,
    required this.lowStockProducts,
    required this.recentInvoices,
  });

  final double todaySales;
  final int todayBills;
  final double todayTax;
  final double todayCreditGiven;
  final double totalReceivableDue;
  final double cashTotal;
  final double upiTotal;
  final double cardTotal;
  final int totalProducts;
  final List<PosProduct> lowStockProducts;
  final List<PosInvoice> recentInvoices;

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    final s = json['summary'] is Map<String, dynamic>
        ? json['summary'] as Map<String, dynamic>
        : json;
    final rawLow = json['lowStockProducts'] is List
        ? json['lowStockProducts'] as List
        : const [];
    final rawInv = json['recentInvoices'] is List
        ? json['recentInvoices'] as List
        : const [];
    return DashboardSummary(
      todaySales: toDouble(s['todaySales']),
      todayBills: toInt(s['todayBills']),
      todayTax: toDouble(s['todayTax']),
      todayCreditGiven: toDouble(s['todayCreditGiven']),
      totalReceivableDue: toDouble(s['totalReceivableDue']),
      cashTotal: toDouble(s['cashTotal']),
      upiTotal: toDouble(s['upiTotal']),
      cardTotal: toDouble(s['cardTotal']),
      totalProducts: toInt(s['totalProducts']),
      lowStockProducts: rawLow
          .whereType<Map<String, dynamic>>()
          .map(PosProduct.fromJson)
          .toList(),
      recentInvoices: rawInv
          .whereType<Map<String, dynamic>>()
          .map(PosInvoice.fromJson)
          .toList(),
    );
  }
}

class PosCustomer {
  PosCustomer({
    required this.id,
    required this.name,
    required this.phone,
    this.address,
    this.partyType = 'CUSTOMER',
    this.gstin,
    this.creditLimit = 0,
    this.isFixed = false,
    this.notes,
    required this.totalBilled,
    required this.totalPaid,
    required this.balanceDue,
    required this.invoiceCount,
  });

  final String id;
  final String name;
  final String phone;
  final String? address;
  final String partyType;
  final String? gstin;
  final double creditLimit;
  final bool isFixed;
  final String? notes;
  final double totalBilled;
  final double totalPaid;
  final double balanceDue;
  final int invoiceCount;

  factory PosCustomer.fromJson(Map<String, dynamic> json) {
    final count = json['_count'] is Map<String, dynamic>
        ? json['_count'] as Map<String, dynamic>
        : null;
    return PosCustomer(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      phone: (json['phone'] ?? '').toString(),
      address: json['address']?.toString(),
      partyType: (json['partyType'] ?? 'CUSTOMER').toString(),
      gstin: json['gstin']?.toString(),
      creditLimit: toDouble(json['creditLimit']),
      isFixed: json['isFixed'] == true,
      notes: json['notes']?.toString(),
      totalBilled: toDouble(json['totalBilled']),
      totalPaid: toDouble(json['totalPaid']),
      balanceDue: toDouble(json['balanceDue']),
      invoiceCount: toInt(count?['invoices']),
    );
  }

  PosCustomer copyWith({
    double? totalBilled,
    double? totalPaid,
    double? balanceDue,
  }) {
    return PosCustomer(
      id: id,
      name: name,
      phone: phone,
      address: address,
      partyType: partyType,
      gstin: gstin,
      creditLimit: creditLimit,
      isFixed: isFixed,
      notes: notes,
      totalBilled: totalBilled ?? this.totalBilled,
      totalPaid: totalPaid ?? this.totalPaid,
      balanceDue: balanceDue ?? this.balanceDue,
      invoiceCount: invoiceCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'address': address,
        'partyType': partyType,
        'gstin': gstin,
        'creditLimit': creditLimit,
        'isFixed': isFixed,
        'notes': notes,
        'totalBilled': totalBilled,
        'totalPaid': totalPaid,
        'balanceDue': balanceDue,
        '_count': {'invoices': invoiceCount},
      };
}

class LedgerEntryModel {
  LedgerEntryModel({
    required this.id,
    required this.type,
    required this.amount,
    required this.paymentMode,
    required this.balanceAfter,
    this.invoiceNo,
    this.note,
    required this.createdAt,
  });

  final String id;
  final String type;
  final double amount;
  final String paymentMode;
  final double balanceAfter;
  final String? invoiceNo;
  final String? note;
  final DateTime createdAt;

  factory LedgerEntryModel.fromJson(Map<String, dynamic> json) {
    return LedgerEntryModel(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'DEBIT').toString(),
      amount: toDouble(json['amount']),
      paymentMode: (json['paymentMode'] ?? 'CASH').toString(),
      balanceAfter: toDouble(json['balanceAfter']),
      invoiceNo: json['invoiceNo']?.toString(),
      note: json['note']?.toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
    );
  }
}

class StaffScannerStationModel {
  StaffScannerStationModel({
    required this.id,
    required this.code,
    required this.secretToken,
    required this.label,
    required this.activeScreen,
    this.deviceName,
    required this.phoneConnected,
  });

  final String id;
  final String code;
  final String secretToken;
  final String label;
  final String activeScreen;
  final String? deviceName;
  final bool phoneConnected;

  factory StaffScannerStationModel.fromJson(Map<String, dynamic> json) {
    return StaffScannerStationModel(
      id: (json['id'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      secretToken: (json['secretToken'] ?? '').toString(),
      label: (json['label'] ?? 'Scanner').toString(),
      activeScreen: (json['activeScreen'] ?? 'BILLING').toString(),
      deviceName: json['deviceName']?.toString(),
      phoneConnected: json['phoneConnected'] == true,
    );
  }
}

class StaffMemberModel {
  StaffMemberModel({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.isActive,
    this.scannerStation,
    this.menuAccess,
  });

  final String id;
  final String name;
  final String email;
  final String role;
  final bool isActive;
  final StaffScannerStationModel? scannerStation;
  final List<String>? menuAccess;

  factory StaffMemberModel.fromJson(Map<String, dynamic> json) {
    final rawAccess = json['menuAccess'] ?? json['permissions'];
    return StaffMemberModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'CASHIER').toString(),
      isActive: json['isActive'] != false,
      scannerStation: json['scannerStation'] is Map<String, dynamic>
          ? StaffScannerStationModel.fromJson(
              json['scannerStation'] as Map<String, dynamic>,
            )
          : null,
      menuAccess: rawAccess is List
          ? rawAccess.map((e) => e.toString()).toList()
          : null,
    );
  }
}

class ReturnLineItemModel {
  ReturnLineItemModel({
    this.productId,
    required this.productName,
    this.barcode,
    required this.unit,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
  });

  final String? productId;
  final String productName;
  final String? barcode;
  final String unit;
  final double qty;
  final double unitPrice;
  final double lineTotal;

  factory ReturnLineItemModel.fromJson(Map<String, dynamic> json) {
    return ReturnLineItemModel(
      productId: json['productId']?.toString(),
      productName: (json['productName'] ?? '').toString(),
      barcode: json['barcode']?.toString(),
      unit: (json['unit'] ?? 'pcs').toString(),
      qty: toDouble(json['qty'], 1),
      unitPrice: toDouble(json['unitPrice']),
      lineTotal: toDouble(json['lineTotal']),
    );
  }

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'productName': productName,
        'barcode': barcode,
        'unit': unit,
        'qty': qty,
        'unitPrice': unitPrice,
        'lineTotal': lineTotal,
      };
}

class ReturnExchangeModel {
  ReturnExchangeModel({
    required this.id,
    required this.returnNo,
    required this.type,
    this.originalInvoiceId,
    required this.originalInvoiceNo,
    required this.customerName,
    this.customerPhone,
    required this.returnedItems,
    required this.exchangedItems,
    required this.returnTotal,
    required this.exchangeTotal,
    required this.netAmount,
    required this.settlementMode,
    this.reason,
    this.cashierName,
    required this.createdAt,
  });

  final String id;
  final String returnNo;
  final String type; // RETURN | EXCHANGE
  final String? originalInvoiceId;
  final String originalInvoiceNo;
  final String customerName;
  final String? customerPhone;
  final List<ReturnLineItemModel> returnedItems;
  final List<ReturnLineItemModel> exchangedItems;
  final double returnTotal;
  final double exchangeTotal;
  final double netAmount;
  final String settlementMode;
  final String? reason;
  final String? cashierName;
  final DateTime createdAt;

  factory ReturnExchangeModel.fromJson(Map<String, dynamic> json) {
    final retList =
        json['returnedItems'] is List ? json['returnedItems'] as List : const [];
    final exList =
        json['exchangedItems'] is List ? json['exchangedItems'] as List : const [];
    return ReturnExchangeModel(
      id: (json['id'] ?? '').toString(),
      returnNo: (json['returnNo'] ?? '').toString(),
      type: (json['type'] ?? 'RETURN').toString(),
      originalInvoiceId: json['originalInvoiceId']?.toString(),
      originalInvoiceNo: (json['originalInvoiceNo'] ?? '').toString(),
      customerName: (json['customerName'] ?? 'Walk-in Customer').toString(),
      customerPhone: json['customerPhone']?.toString(),
      returnedItems: retList
          .whereType<Map<String, dynamic>>()
          .map(ReturnLineItemModel.fromJson)
          .toList(),
      exchangedItems: exList
          .whereType<Map<String, dynamic>>()
          .map(ReturnLineItemModel.fromJson)
          .toList(),
      returnTotal: toDouble(json['returnTotal']),
      exchangeTotal: toDouble(json['exchangeTotal']),
      netAmount: toDouble(json['netAmount']),
      settlementMode: (json['settlementMode'] ?? 'CASH').toString(),
      reason: json['reason']?.toString(),
      cashierName: json['cashierName']?.toString(),
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'returnNo': returnNo,
        'type': type,
        'originalInvoiceId': originalInvoiceId,
        'originalInvoiceNo': originalInvoiceNo,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'returnedItems': returnedItems.map((i) => i.toJson()).toList(),
        'exchangedItems': exchangedItems.map((i) => i.toJson()).toList(),
        'returnTotal': returnTotal,
        'exchangeTotal': exchangeTotal,
        'netAmount': netAmount,
        'settlementMode': settlementMode,
        'reason': reason,
        'cashierName': cashierName,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };
}

class BusinessCategoryModel {
  BusinessCategoryModel({
    required this.code,
    required this.name,
    required this.shortLabel,
    this.description,
    required this.defaultHsn,
    required this.defaultGstRate,
    required this.unitPresets,
    required this.productCategories,
  });

  final String code;
  final String name;
  final String shortLabel;
  final String? description;
  final String defaultHsn;
  final double defaultGstRate;
  final List<String> unitPresets;
  final List<String> productCategories;

  factory BusinessCategoryModel.fromJson(Map<String, dynamic> json) {
    return BusinessCategoryModel(
      code: (json['code'] ?? 'GENERAL').toString(),
      name: (json['name'] ?? 'General Store').toString(),
      shortLabel: (json['shortLabel'] ?? json['name'] ?? 'General').toString(),
      description: json['description']?.toString(),
      defaultHsn: (json['defaultHsn'] ?? '2106').toString(),
      defaultGstRate: toDouble(json['defaultGstRate'], 5),
      unitPresets: (json['unitPresets'] is List ? json['unitPresets'] as List : const [])
          .map((e) => e.toString())
          .toList(),
      productCategories: (json['productCategories'] is List
              ? json['productCategories'] as List
              : const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class ExpenseModel {
  ExpenseModel({
    required this.id,
    required this.category,
    required this.title,
    required this.amount,
    required this.paymentMode,
    this.note,
    this.recordedBy,
    required this.spentAt,
  });

  final String id;
  final String category;
  final String title;
  final double amount;
  final String paymentMode;
  final String? note;
  final String? recordedBy;
  final DateTime spentAt;

  factory ExpenseModel.fromJson(Map<String, dynamic> json) {
    return ExpenseModel(
      id: (json['id'] ?? '').toString(),
      category: (json['category'] ?? 'General Expense').toString(),
      title: (json['title'] ?? '').toString(),
      amount: toDouble(json['amount']),
      paymentMode: (json['paymentMode'] ?? 'CASH').toString(),
      note: json['note']?.toString(),
      recordedBy: json['recordedBy']?.toString(),
      spentAt:
          DateTime.tryParse((json['spentAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
    );
  }
}

class CashbookSummary {
  CashbookSummary({
    required this.todayCashSales,
    required this.todayUpiSales,
    required this.todayCashExpenses,
    required this.todayCashRefunds,
    required this.netCashInDrawer,
  });

  final double todayCashSales;
  final double todayUpiSales;
  final double todayCashExpenses;
  final double todayCashRefunds;
  final double netCashInDrawer;

  factory CashbookSummary.fromJson(Map<String, dynamic> json) {
    return CashbookSummary(
      todayCashSales: toDouble(json['todayCashSales']),
      todayUpiSales: toDouble(json['todayUpiSales']),
      todayCashExpenses: toDouble(json['todayCashExpenses']),
      todayCashRefunds: toDouble(json['todayCashRefunds']),
      netCashInDrawer: toDouble(json['netCashInDrawer']),
    );
  }
}

class PurchaseModel {
  PurchaseModel({
    required this.id,
    required this.purchaseNo,
    required this.supplierName,
    this.supplierPhone,
    this.supplierGstin,
    required this.subtotal,
    required this.taxAmount,
    required this.grandTotal,
    required this.paidAmount,
    required this.dueAmount,
    required this.paymentMode,
    this.notes,
    required this.purchasedAt,
    required this.itemCount,
  });

  final String id;
  final String purchaseNo;
  final String supplierName;
  final String? supplierPhone;
  final String? supplierGstin;
  final double subtotal;
  final double taxAmount;
  final double grandTotal;
  final double paidAmount;
  final double dueAmount;
  final String paymentMode;
  final String? notes;
  final DateTime purchasedAt;
  final int itemCount;

  factory PurchaseModel.fromJson(Map<String, dynamic> json) {
    final items = json['items'] is List ? json['items'] as List : const [];
    return PurchaseModel(
      id: (json['id'] ?? '').toString(),
      purchaseNo: (json['purchaseNo'] ?? '').toString(),
      supplierName: (json['supplierName'] ?? '').toString(),
      supplierPhone: json['supplierPhone']?.toString(),
      supplierGstin: json['supplierGstin']?.toString(),
      subtotal: toDouble(json['subtotal']),
      taxAmount: toDouble(json['taxAmount']),
      grandTotal: toDouble(json['grandTotal']),
      paidAmount: toDouble(json['paidAmount']),
      dueAmount: toDouble(json['dueAmount']),
      paymentMode: (json['paymentMode'] ?? 'CASH').toString(),
      notes: json['notes']?.toString(),
      purchasedAt:
          DateTime.tryParse((json['purchasedAt'] ?? '').toString())?.toLocal() ??
          DateTime.now(),
      itemCount: items.length,
    );
  }
}

class ExpiryAlertItem {
  ExpiryAlertItem({
    required this.id,
    required this.name,
    required this.category,
    required this.stockQty,
    required this.unit,
    required this.expiryDate,
    required this.daysUntilExpiry,
    required this.severity,
  });

  final String id;
  final String name;
  final String category;
  final double stockQty;
  final String unit;
  final String expiryDate;
  final int daysUntilExpiry;
  final String severity;

  factory ExpiryAlertItem.fromJson(Map<String, dynamic> json) {
    return ExpiryAlertItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      stockQty: toDouble(json['stockQty']),
      unit: (json['unit'] ?? 'pcs').toString(),
      expiryDate: (json['expiryDate'] ?? '').toString(),
      daysUntilExpiry: toInt(json['daysUntilExpiry']),
      severity: (json['severity'] ?? 'SOON_30D').toString(),
    );
  }
}

class ReorderAlertItem {
  ReorderAlertItem({
    required this.id,
    required this.name,
    required this.category,
    required this.stockQty,
    required this.lowStockAt,
    required this.unit,
    required this.avgDailySales,
    this.daysOfCover,
    required this.suggestedReorderQty,
    required this.estimatedReorderCost,
  });

  final String id;
  final String name;
  final String category;
  final double stockQty;
  final double lowStockAt;
  final String unit;
  final double avgDailySales;
  final int? daysOfCover;
  final double suggestedReorderQty;
  final double estimatedReorderCost;

  factory ReorderAlertItem.fromJson(Map<String, dynamic> json) {
    return ReorderAlertItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      stockQty: toDouble(json['stockQty']),
      lowStockAt: toDouble(json['lowStockAt'], 5),
      unit: (json['unit'] ?? 'pcs').toString(),
      avgDailySales: toDouble(json['avgDailySales']),
      daysOfCover: json['daysOfCover'] == null ? null : toInt(json['daysOfCover']),
      suggestedReorderQty: toDouble(json['suggestedReorderQty']),
      estimatedReorderCost: toDouble(json['estimatedReorderCost']),
    );
  }
}

class DeadStockAlertItem {
  DeadStockAlertItem({
    required this.id,
    required this.name,
    required this.category,
    required this.stockQty,
    required this.unit,
    required this.blockedCapital,
    this.daysSinceLastSale,
  });

  final String id;
  final String name;
  final String category;
  final double stockQty;
  final String unit;
  final double blockedCapital;
  final int? daysSinceLastSale;

  factory DeadStockAlertItem.fromJson(Map<String, dynamic> json) {
    return DeadStockAlertItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      stockQty: toDouble(json['stockQty']),
      unit: (json['unit'] ?? 'pcs').toString(),
      blockedCapital: toDouble(json['blockedCapital']),
      daysSinceLastSale: json['daysSinceLastSale'] == null
          ? null
          : toInt(json['daysSinceLastSale']),
    );
  }
}

class StoreAlertsModel {
  StoreAlertsModel({
    required this.expiredCount,
    required this.expiringSoonCount,
    required this.lowStockCount,
    required this.deadStockCount,
    required this.totalDeadStockValue,
    required this.totalReorderBudget,
    required this.expired,
    required this.expiringSoon,
    required this.lowStockAndReorder,
    required this.deadStock,
  });

  final int expiredCount;
  final int expiringSoonCount;
  final int lowStockCount;
  final int deadStockCount;
  final double totalDeadStockValue;
  final double totalReorderBudget;
  final List<ExpiryAlertItem> expired;
  final List<ExpiryAlertItem> expiringSoon;
  final List<ReorderAlertItem> lowStockAndReorder;
  final List<DeadStockAlertItem> deadStock;

  int get totalAlerts => expiredCount + expiringSoonCount + lowStockCount + deadStockCount;

  factory StoreAlertsModel.fromJson(Map<String, dynamic> json) {
    final counts = json['counts'] is Map<String, dynamic>
        ? json['counts'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final unifiedExpiry = (json['expiryAlerts'] is List
            ? json['expiryAlerts'] as List
            : const [])
        .whereType<Map<String, dynamic>>()
        .map(ExpiryAlertItem.fromJson)
        .toList();
    final legacyExpired = (json['expired'] is List ? json['expired'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(ExpiryAlertItem.fromJson)
        .toList();
    final legacySoon =
        (json['expiringSoon'] is List ? json['expiringSoon'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(ExpiryAlertItem.fromJson)
            .toList();
    final expiredList = unifiedExpiry.isNotEmpty
        ? unifiedExpiry.where((e) => e.daysUntilExpiry < 0).toList()
        : legacyExpired;
    final soonList = unifiedExpiry.isNotEmpty
        ? unifiedExpiry.where((e) => e.daysUntilExpiry >= 0).toList()
        : legacySoon;
    final reorderSrc = json['reorderAlerts'] is List
        ? json['reorderAlerts'] as List
        : (json['lowStockAndReorder'] is List
            ? json['lowStockAndReorder'] as List
            : const []);
    final deadSrc = json['deadStockAlerts'] is List
        ? json['deadStockAlerts'] as List
        : (json['deadStock'] is List ? json['deadStock'] as List : const []);

    return StoreAlertsModel(
      expiredCount: toInt(counts['expired']),
      expiringSoonCount: toInt(counts['expiring25Days'] ?? counts['expiringSoon']),
      lowStockCount: toInt(counts['lowAndOutOfStock']),
      deadStockCount: toInt(counts['deadStock']),
      totalDeadStockValue: toDouble(counts['totalDeadStockValue']),
      totalReorderBudget: toDouble(counts['totalReorderBudget']),
      expired: expiredList,
      expiringSoon: soonList,
      lowStockAndReorder: reorderSrc
          .whereType<Map<String, dynamic>>()
          .map(ReorderAlertItem.fromJson)
          .toList(),
      deadStock: deadSrc
          .whereType<Map<String, dynamic>>()
          .map(DeadStockAlertItem.fromJson)
          .toList(),
    );
  }
}

class GstSlabModel {
  GstSlabModel({
    required this.rate,
    required this.taxableValue,
    required this.cgst,
    required this.sgst,
    required this.taxAmount,
    required this.grossValue,
  });

  final double rate;
  final double taxableValue;
  final double cgst;
  final double sgst;
  final double taxAmount;
  final double grossValue;

  factory GstSlabModel.fromJson(Map<String, dynamic> json) {
    return GstSlabModel(
      rate: toDouble(json['rate']),
      taxableValue: toDouble(json['taxableValue']),
      cgst: toDouble(json['cgst']),
      sgst: toDouble(json['sgst']),
      taxAmount: toDouble(json['taxAmount']),
      grossValue: toDouble(json['grossValue']),
    );
  }
}

class ProductProfitRowModel {
  ProductProfitRowModel({
    required this.productName,
    required this.category,
    required this.qty,
    required this.revenue,
    required this.totalCost,
    required this.profit,
  });

  final String productName;
  final String category;
  final double qty;
  final double revenue;
  final double totalCost;
  final double profit;

  factory ProductProfitRowModel.fromJson(Map<String, dynamic> j) =>
      ProductProfitRowModel(
        productName: (j['productName'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        qty: toDouble(j['qty']),
        revenue: toDouble(j['revenue']),
        totalCost: toDouble(j['totalCost']),
        profit: toDouble(j['profit']),
      );
}

class GstReportModel {
  GstReportModel({
    required this.periodDays,
    required this.invoiceCount,
    required this.grossSales,
    required this.returnsTotal,
    required this.netSales,
    required this.totalTax,
    required this.purchaseInputTax,
    required this.netGstPayable,
    required this.totalCogs,
    required this.totalExpenses,
    required this.totalPurchases,
    required this.grossProfit,
    required this.netProfit,
    required this.cashSales,
    required this.upiSales,
    required this.cardSales,
    required this.creditDue,
    required this.b2bCount,
    required this.b2bTotal,
    required this.b2cCount,
    required this.b2cTotal,
    required this.slabs,
    this.fromDate = '',
    this.toDate = '',
    this.productProfits = const [],
  });

  final int periodDays;
  final int invoiceCount;
  final double grossSales;
  final double returnsTotal;
  final double netSales;
  final double totalTax;
  final double purchaseInputTax;
  final double netGstPayable;
  final double totalCogs;
  final double totalExpenses;
  final double totalPurchases;
  final double grossProfit;
  final double netProfit;
  final double cashSales;
  final double upiSales;
  final double cardSales;
  final double creditDue;
  final int b2bCount;
  final double b2bTotal;
  final int b2cCount;
  final double b2cTotal;
  final List<GstSlabModel> slabs;
  final String fromDate;
  final String toDate;
  final List<ProductProfitRowModel> productProfits;

  factory GstReportModel.fromJson(Map<String, dynamic> json) {
    final s = json['summary'] is Map<String, dynamic>
        ? json['summary'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final p = json['payments'] is Map<String, dynamic>
        ? json['payments'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final g = json['gstr1'] is Map<String, dynamic>
        ? json['gstr1'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return GstReportModel(
      periodDays: toInt(json['periodDays'], 30),
      invoiceCount: toInt(s['invoiceCount']),
      grossSales: toDouble(s['grossSales']),
      returnsTotal: toDouble(s['returnsTotal']),
      netSales: toDouble(s['netSales']),
      totalTax: toDouble(s['totalTax']),
      purchaseInputTax: toDouble(s['purchaseInputTax']),
      netGstPayable: toDouble(s['netGstPayable']),
      totalCogs: toDouble(s['totalCogs']),
      totalExpenses: toDouble(s['totalExpenses']),
      totalPurchases: toDouble(s['totalPurchases']),
      grossProfit: toDouble(s['grossProfit']),
      netProfit: toDouble(s['netProfit']),
      cashSales: toDouble(p['cash']),
      upiSales: toDouble(p['upi']),
      cardSales: toDouble(p['card']),
      creditDue: toDouble(p['creditDue']),
      b2bCount: toInt(g['b2bCount']),
      b2bTotal: toDouble(g['b2bTotal']),
      b2cCount: toInt(g['b2cCount']),
      b2cTotal: toDouble(g['b2cTotal']),
      slabs: (g['slabs'] is List ? g['slabs'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(GstSlabModel.fromJson)
          .toList(),
      fromDate: (json['fromDate'] ?? '').toString(),
      toDate: (json['toDate'] ?? '').toString(),
      productProfits:
          (json['productProfits'] is List ? json['productProfits'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(ProductProfitRowModel.fromJson)
              .toList(),
    );
  }
}

// =========================================================================
// Petpooja Operations Models: Dining Tables, KDS KOTs, Coupons, Shift Close
// =========================================================================

class TableBillModel {
  TableBillModel({
    required this.id,
    required this.invoiceNo,
    required this.customerName,
    this.customerPhone,
    this.tableName,
    this.kotNo,
    required this.grandTotal,
    required this.paymentMode,
    required this.createdAt,
    this.itemSummary = '',
  });

  final String id;
  final String invoiceNo;
  final String customerName;
  final String? customerPhone;
  final String? tableName;
  final String? kotNo;
  final double grandTotal;
  final String paymentMode;
  final DateTime createdAt;
  final String itemSummary;

  factory TableBillModel.fromJson(Map<String, dynamic> j) => TableBillModel(
        id: (j['id'] ?? '').toString(),
        invoiceNo: (j['invoiceNo'] ?? '').toString(),
        customerName: (j['customerName'] ?? 'Guest').toString(),
        customerPhone: j['customerPhone']?.toString(),
        tableName: j['tableName']?.toString(),
        kotNo: j['kotNo']?.toString(),
        grandTotal: toDouble(j['grandTotal']),
        paymentMode: (j['paymentMode'] ?? 'CASH').toString(),
        createdAt:
            DateTime.tryParse((j['createdAt'] ?? '').toString())?.toLocal() ??
            DateTime.now(),
        itemSummary: (j['itemSummary'] ?? '').toString(),
      );
}

class DiningTableModel {
  DiningTableModel({
    required this.id,
    required this.areaName,
    required this.tableName,
    required this.capacity,
    required this.status,
    required this.guestCount,
    this.currentKotId,
    this.activeKot,
    this.activeKots = const [],
  });

  final String id;
  final String areaName;
  final String tableName;
  final int capacity;
  final String status;
  final int guestCount;
  final String? currentKotId;
  final KitchenOrderModel? activeKot;
  final List<KitchenOrderModel> activeKots;

  List<KitchenOrderModel> get runningOrders {
    if (activeKots.isNotEmpty) return activeKots;
    return activeKot != null ? [activeKot!] : const [];
  }

  double get combinedRunningTotal =>
      runningOrders.fold<double>(0, (sum, k) => sum + k.totalAmount);

  factory DiningTableModel.fromJson(Map<String, dynamic> json) {
    final parsedKots = (json['activeKots'] is List ? json['activeKots'] as List : const [])
        .whereType<Map<String, dynamic>>()
        .map(KitchenOrderModel.fromJson)
        .toList();
    final singleKot = json['activeKot'] is Map<String, dynamic>
        ? KitchenOrderModel.fromJson(json['activeKot'] as Map<String, dynamic>)
        : (parsedKots.isNotEmpty ? parsedKots.first : null);
    if (parsedKots.isEmpty && singleKot != null) {
      parsedKots.add(singleKot);
    }
    return DiningTableModel(
      id: (json['id'] ?? '').toString(),
      areaName: (json['areaName'] ?? 'Main Hall').toString(),
      tableName: (json['tableName'] ?? '').toString(),
      capacity: toInt(json['capacity'], 4),
      status: (json['status'] ?? 'VACANT').toString(),
      guestCount: toInt(json['guestCount']),
      currentKotId: json['currentKotId']?.toString(),
      activeKot: singleKot,
      activeKots: parsedKots,
    );
  }
}

class VerticalCategoryPreset {
  const VerticalCategoryPreset({
    required this.code,
    required this.panelTitle,
    required this.itemLabel,
    required this.tableLabel,
    required this.billLabel,
    required this.unitPresets,
    required this.categories,
    required this.variantPresets,
    required this.isHospitality,
    required this.isCloth,
  });

  final String code;
  final String panelTitle;
  final String itemLabel;
  final String tableLabel;
  final String billLabel;
  final List<String> unitPresets;
  final List<String> categories;
  final List<String> variantPresets;
  final bool isHospitality;
  final bool isCloth;

  static VerticalCategoryPreset forStore(StoreProfile? store) {
    final code = (store?.businessCategoryCode?.trim().isNotEmpty == true
            ? store!.businessCategoryCode!
            : (store?.category ?? 'GENERAL'))
        .toUpperCase();
    switch (code) {
      case 'RESTAURANT_CAFE':
        return const VerticalCategoryPreset(
          code: 'RESTAURANT_CAFE',
          panelTitle: 'Cafe & Restaurant POS',
          itemLabel: 'Menu Dish / Fixed Thali',
          tableLabel: 'Tables & Multi-Seat KOT',
          billLabel: 'Table / Takeaway Bill',
          unitPresets: ['pcs', 'plate', 'half', 'full', 'thali', 'combo', 'bowl', 'cup', 'glass', 'box'],
          categories: [
            'Roti & Chapati',
            'Dal & Rice',
            'Sabzi & Main Course',
            'Fixed Thali & Combos',
            'Starters & Snacks',
            'Tea, Coffee & Drinks',
            'Fast Food & Chinese',
            'Desserts & Sweets',
          ],
          variantPresets: ['Fixed Thali', 'Half Plate', 'Full Plate', '1 Piece', 'Combo Meal', 'Single Cup'],
          isHospitality: true,
          isCloth: false,
        );
      case 'HOTEL_RESORT':
        return const VerticalCategoryPreset(
          code: 'HOTEL_RESORT',
          panelTitle: 'Hotel & Room Service POS',
          itemLabel: 'Room Tariff / Dining Item',
          tableLabel: 'Rooms & Dining Tables',
          billLabel: 'Folio / Dining Bill',
          unitPresets: ['night', 'plate', 'thali', 'combo', 'service', 'hr', 'pcs'],
          categories: [
            'Room Stay & Tariff',
            'Room Service Food',
            'Fixed Thali & Combos',
            'Restaurant & Dining',
            'Banquet & Hall',
            'Laundry & Housekeeping',
          ],
          variantPresets: ['Standard AC', 'Deluxe', 'Suite', 'Half Plate', 'Full Plate', 'Fixed Thali'],
          isHospitality: true,
          isCloth: false,
        );
      case 'CLOTH_RETAIL':
        return const VerticalCategoryPreset(
          code: 'CLOTH_RETAIL',
          panelTitle: 'Garments & Boutique POS',
          itemLabel: 'Garment / Fashion SKU',
          tableLabel: 'Counter Billing',
          billLabel: 'Retail Invoice',
          unitPresets: ['pcs', 'set', 'pair', 'meter', 'box', 'pack'],
          categories: ['Men Wear', 'Women Wear', 'Kids Wear', 'Ethnic & Sarees', 'Innerwear & Socks', 'Footwear'],
          variantPresets: ['Free Size', 'S', 'M', 'L', 'XL', 'XXL', '32', '34', '36'],
          isHospitality: false,
          isCloth: true,
        );
      case 'GROCERY':
        return const VerticalCategoryPreset(
          code: 'GROCERY',
          panelTitle: 'Kirana & Supermart POS',
          itemLabel: 'Grocery / Packaged Item',
          tableLabel: 'Quick Counter POS',
          billLabel: 'Kirana Bill',
          unitPresets: ['pack', 'kg', 'g', 'ltr', 'ml', 'tin', 'jar', 'pcs', 'box', 'bottle'],
          categories: ['Grains & Staples', 'Oils & Ghee', 'Dairy & Bread', 'Snacks & Biscuits', 'Beverages', 'Personal Care', 'Spices & Masala'],
          variantPresets: ['100g', '250g', '500g', '1kg', '500ml', '1 Ltr', '1 Tin', '1 Jar'],
          isHospitality: false,
          isCloth: false,
        );
      case 'MEDICAL_PHARMA':
        return const VerticalCategoryPreset(
          code: 'MEDICAL_PHARMA',
          panelTitle: 'Pharmacy & Chemist POS',
          itemLabel: 'Medicine / Batch SKU',
          tableLabel: 'Pharmacy Counter',
          billLabel: 'Chemist Bill',
          unitPresets: ['strip', 'bottle', 'pcs', 'box', 'tube', 'vial', 'pack'],
          categories: ['Tablets & Capsules', 'Syrups & Liquids', 'Injections', 'OTC & First Aid', 'Baby & Mother Care', 'Surgical & Devices'],
          variantPresets: ['10 Tabs', '15 Tabs', '100ml', '200ml', '30g Tube'],
          isHospitality: false,
          isCloth: false,
        );
      case 'SWEET_SHOP':
        return const VerticalCategoryPreset(
          code: 'SWEET_SHOP',
          panelTitle: 'Mithai, Bakery & Namkeen POS',
          itemLabel: 'Sweet / Bakery Item',
          tableLabel: 'Party & Counter Orders',
          billLabel: 'Mithai Bill',
          unitPresets: ['kg', 'g', 'box', 'pcs', 'tray', 'pack', 'tin'],
          categories: ['Desi Ghee Sweets', 'Dry Fruit Mithai', 'Bengali Sweets', 'Namkeen & Farsan', 'Cakes & Pastries', 'Gift Hampers'],
          variantPresets: ['250g', '500g', '1kg', 'Box 500g', 'Box 1kg', 'Gift Tray'],
          isHospitality: false,
          isCloth: false,
        );
      case 'SALON_SPA':
        return const VerticalCategoryPreset(
          code: 'SALON_SPA',
          panelTitle: 'Salon, Parlour & Spa POS',
          itemLabel: 'Service / Beauty Product',
          tableLabel: 'Chairs & Stylist Stations',
          billLabel: 'Service Bill',
          unitPresets: ['service', 'session', 'pkg', 'pcs', 'bottle', 'ml'],
          categories: ['Haircut & Styling', 'Facial & Cleanup', 'Bridal & Makeup', 'Spa & Massage', 'Beard & Grooming', 'Retail Beauty Care'],
          variantPresets: ['30 Mins', '45 Mins', '60 Mins', 'Full Package'],
          isHospitality: false,
          isCloth: false,
        );
      case 'CLINIC_LAB':
        return const VerticalCategoryPreset(
          code: 'CLINIC_LAB',
          panelTitle: 'Clinic & Diagnostics POS',
          itemLabel: 'Test / Consultation',
          tableLabel: 'OPD Cabins & Sample Bays',
          billLabel: 'OPD / Lab Receipt',
          unitPresets: ['test', 'visit', 'session', 'pkg', 'pcs'],
          categories: ['OPD Consultation', 'Blood & Pathology', 'X-Ray & Ultrasound', 'Dental & Procedures', 'Health Checkup Packages'],
          variantPresets: ['Standard', 'Fast Report', 'Home Collection'],
          isHospitality: false,
          isCloth: false,
        );
      case 'REPAIR_SERVICE':
        return const VerticalCategoryPreset(
          code: 'REPAIR_SERVICE',
          panelTitle: 'Workshop & Repair Garage POS',
          itemLabel: 'Spare Part / Labour Job',
          tableLabel: 'Service Bays & Job Cards',
          billLabel: 'Job Card Invoice',
          unitPresets: ['service', 'job', 'pcs', 'hr', 'ltr', 'set'],
          categories: ['Labour & Servicing', 'Engine Oil & Filters', 'Spare Parts', 'Tyres & Battery', 'AC & Electrical'],
          variantPresets: ['2-Wheeler', '4-Wheeler', 'Mobile Repair', 'Laptop Service'],
          isHospitality: false,
          isCloth: false,
        );
      case 'ELECTRONICS':
        return const VerticalCategoryPreset(
          code: 'ELECTRONICS',
          panelTitle: 'Mobile & Electronics POS',
          itemLabel: 'Device / Serial SKU',
          tableLabel: 'IMEI & Warranty Counter',
          billLabel: 'GST Warranty Invoice',
          unitPresets: ['pcs', 'box', 'set', 'meter'],
          categories: ['Smartphones', 'Chargers & Cables', 'Audio & Earbuds', 'Home Appliances', 'Laptops & Accessories'],
          variantPresets: ['128GB', '256GB', '1 Year Warranty'],
          isHospitality: false,
          isCloth: false,
        );
      default:
        return VerticalCategoryPreset(
          code: code,
          panelTitle: '${store?.category ?? "Retail"} Command POS',
          itemLabel: 'Product / Service',
          tableLabel: 'Counter Billing',
          billLabel: 'Tax Invoice',
          unitPresets: const ['pcs', 'pack', 'kg', 'g', 'ltr', 'ml', 'box', 'tin', 'jar', 'service'],
          categories: const ['General', 'Featured', 'Daily Essentials', 'Services'],
          variantPresets: const ['Standard', 'Small', 'Regular', 'Large', 'Pack'],
          isHospitality: false,
          isCloth: store?.features.hasSizeColor == true,
        );
    }
  }
}

class KitchenOrderItemModel {
  KitchenOrderItemModel({
    this.productId,
    required this.productName,
    required this.unit,
    required this.qty,
    required this.unitPrice,
    required this.gstRate,
    required this.station,
  });

  final String? productId;
  final String productName;
  final String unit;
  final double qty;
  final double unitPrice;
  final double gstRate;
  final String station;

  factory KitchenOrderItemModel.fromJson(Map<String, dynamic> json) {
    return KitchenOrderItemModel(
      productId: json['productId']?.toString(),
      productName: (json['productName'] ?? 'Item').toString(),
      unit: (json['unit'] ?? 'pcs').toString(),
      qty: toDouble(json['qty'], 1),
      unitPrice: toDouble(json['unitPrice']),
      gstRate: toDouble(json['gstRate']),
      station: (json['station'] ?? 'MAIN_KITCHEN').toString(),
    );
  }
}

String normalizeKitchenChannel(Map<String, dynamic> json) {
  final candidates = [
    json['channel'],
    json['orderType'],
    json['source'],
    json['platform'],
    json['aggregator'],
  ];
  for (final raw in candidates) {
    final value = (raw ?? '').toString().trim().toUpperCase();
    if (value.isEmpty) continue;
    if (value.contains('SWIGGY')) return 'SWIGGY';
    if (value.contains('ZOMATO')) return 'ZOMATO';
    if (value.contains('WHATSAPP') || value == 'WA') return 'WHATSAPP';
    if (value == 'APP' || value.contains('CUSTOMER')) return 'APP';
    if (value.contains('TAKEAWAY') || value.contains('TAKE_AWAY')) return 'TAKEAWAY';
    if (value == 'DIRECT' || value == 'ONLINE' || value == 'DELIVERY') return value == 'DELIVERY' ? 'DIRECT' : value;
    if (value == 'DINE_IN' || value == 'COUNTER') return value;
  }
  final notes = (json['notes'] ?? '').toString().toUpperCase();
  if (notes.contains('SWIGGY')) return 'SWIGGY';
  if (notes.contains('ZOMATO')) return 'ZOMATO';
  if (notes.contains('WHATSAPP')) return 'WHATSAPP';
  return 'DINE_IN';
}

class KitchenOrderModel {
  KitchenOrderModel({
    required this.id,
    required this.kotNo,
    required this.channel,
    required this.station,
    required this.status,
    this.tableId,
    this.tableName,
    this.invoiceId,
    required this.customerName,
    this.customerPhone,
    this.notes,
    this.guestCount,
    this.createdBy,
    required this.items,
    required this.subtotal,
    required this.totalAmount,
    required this.createdAt,
  });

  final String id;
  final String kotNo;
  final String channel;
  final String station;
  final String status;
  final String? tableId;
  final String? tableName;
  final String? invoiceId;
  final String customerName;
  final String? customerPhone;
  final String? notes;
  final int? guestCount;
  final String? createdBy;
  final List<KitchenOrderItemModel> items;
  final double subtotal;
  final double totalAmount;
  final String createdAt;

  factory KitchenOrderModel.fromJson(Map<String, dynamic> json) {
    final rawNotes = json['notes']?.toString();
    int? parsedGuests = json['guestCount'] != null ? toInt(json['guestCount']) : null;
    if ((parsedGuests == null || parsedGuests <= 0) && rawNotes != null) {
      final m = RegExp(r'(\d+)\s+Guest', caseSensitive: false).firstMatch(rawNotes);
      if (m != null) parsedGuests = int.tryParse(m.group(1) ?? '');
    }
    return KitchenOrderModel(
      id: (json['id'] ?? '').toString(),
      kotNo: (json['kotNo'] ?? '').toString(),
      channel: normalizeKitchenChannel(json),
      station: (json['station'] ?? 'MAIN_KITCHEN').toString(),
      status: (json['status'] ?? 'PREPARING').toString(),
      tableId: json['tableId']?.toString(),
      tableName: json['tableName']?.toString(),
      invoiceId: json['invoiceId']?.toString(),
      customerName: (json['customerName'] ?? 'Walk-in').toString(),
      customerPhone: json['customerPhone']?.toString(),
      notes: rawNotes,
      guestCount: parsedGuests,
      createdBy: json['createdBy']?.toString(),
      items: (json['items'] is List ? json['items'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(KitchenOrderItemModel.fromJson)
          .toList(),
      subtotal: toDouble(json['subtotal']),
      totalAmount: toDouble(json['totalAmount']),
      createdAt: (json['createdAt'] ?? '').toString(),
    );
  }
}

class CouponModel {
  CouponModel({
    required this.id,
    required this.code,
    required this.title,
    required this.discountType,
    required this.discountValue,
    required this.minOrderAmount,
    required this.maxDiscount,
    required this.usedCount,
    required this.isActive,
  });

  final String id;
  final String code;
  final String title;
  final String discountType;
  final double discountValue;
  final double minOrderAmount;
  final double maxDiscount;
  final int usedCount;
  final bool isActive;

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    return CouponModel(
      id: (json['id'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      discountType: (json['discountType'] ?? 'PERCENT').toString(),
      discountValue: toDouble(json['discountValue']),
      minOrderAmount: toDouble(json['minOrderAmount']),
      maxDiscount: toDouble(json['maxDiscount']),
      usedCount: toInt(json['usedCount']),
      isActive: json['isActive'] != false,
    );
  }
}

class ShiftRegisterModel {
  ShiftRegisterModel({
    required this.id,
    required this.openedByName,
    required this.status,
    required this.openingCash,
    required this.expectedCash,
    required this.actualCash,
    required this.variance,
    required this.totalSales,
    required this.totalCash,
    required this.totalUpi,
    required this.totalCard,
    required this.totalExpenses,
    required this.invoiceCount,
    required this.openedAt,
    this.closedAt,
  });

  final String id;
  final String openedByName;
  final String status;
  final double openingCash;
  final double expectedCash;
  final double actualCash;
  final double variance;
  final double totalSales;
  final double totalCash;
  final double totalUpi;
  final double totalCard;
  final double totalExpenses;
  final int invoiceCount;
  final String openedAt;
  final String? closedAt;

  factory ShiftRegisterModel.fromJson(Map<String, dynamic> json) {
    return ShiftRegisterModel(
      id: (json['id'] ?? '').toString(),
      openedByName: (json['openedByName'] ?? 'Cashier').toString(),
      status: (json['status'] ?? 'OPEN').toString(),
      openingCash: toDouble(json['openingCash']),
      expectedCash: toDouble(json['expectedCash']),
      actualCash: toDouble(json['actualCash']),
      variance: toDouble(json['variance']),
      totalSales: toDouble(json['totalSales']),
      totalCash: toDouble(json['totalCash']),
      totalUpi: toDouble(json['totalUpi']),
      totalCard: toDouble(json['totalCard']),
      totalExpenses: toDouble(json['totalExpenses']),
      invoiceCount: toInt(json['invoiceCount']),
      openedAt: (json['openedAt'] ?? '').toString(),
      closedAt: json['closedAt']?.toString(),
    );
  }
}

class LiveShiftStats {
  LiveShiftStats({
    required this.invoiceCount,
    required this.totalSales,
    required this.totalCash,
    required this.totalUpi,
    required this.totalCard,
    required this.totalExpenses,
    required this.expectedCash,
  });

  final int invoiceCount;
  final double totalSales;
  final double totalCash;
  final double totalUpi;
  final double totalCard;
  final double totalExpenses;
  final double expectedCash;

  factory LiveShiftStats.fromJson(Map<String, dynamic> json) {
    return LiveShiftStats(
      invoiceCount: toInt(json['invoiceCount']),
      totalSales: toDouble(json['totalSales']),
      totalCash: toDouble(json['totalCash']),
      totalUpi: toDouble(json['totalUpi']),
      totalCard: toDouble(json['totalCard']),
      totalExpenses: toDouble(json['totalExpenses']),
      expectedCash: toDouble(json['expectedCash']),
    );
  }
}

class StoreReminderModel {
  StoreReminderModel({
    required this.id,
    this.storeId,
    this.storeName,
    required this.title,
    required this.message,
    required this.type,
    this.dueAt,
    this.targetPhone,
    this.targetName,
    required this.status,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String? storeId;
  final String? storeName;
  final String title;
  final String message;
  final String type;
  final String? dueAt;
  final String? targetPhone;
  final String? targetName;
  final String status;
  final String createdBy;
  final String createdAt;

  factory StoreReminderModel.fromJson(Map<String, dynamic> json) {
    return StoreReminderModel(
      id: (json['id'] ?? '').toString(),
      storeId: json['storeId']?.toString(),
      storeName: json['storeName']?.toString(),
      title: (json['title'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      type: (json['type'] ?? 'CUSTOM').toString(),
      dueAt: json['dueAt']?.toString(),
      targetPhone: json['targetPhone']?.toString(),
      targetName: json['targetName']?.toString(),
      status: (json['status'] ?? 'PENDING').toString(),
      createdBy: (json['createdBy'] ?? 'STORE').toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
    );
  }
}

class SubscriptionAlertModel {
  SubscriptionAlertModel({
    required this.planName,
    required this.status,
    this.expiresAt,
    this.daysLeft,
  });

  final String planName;
  final String status;
  final String? expiresAt;
  final int? daysLeft;

  factory SubscriptionAlertModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionAlertModel(
      planName: (json['planName'] ?? 'Standard').toString(),
      status: (json['status'] ?? 'ACTIVE').toString(),
      expiresAt: json['expiresAt']?.toString(),
      daysLeft: json['daysLeft'] == null ? null : toInt(json['daysLeft']),
    );
  }
}

class DueCustomerSummary {
  DueCustomerSummary({
    required this.id,
    required this.name,
    this.phone,
    required this.balanceDue,
  });

  final String id;
  final String name;
  final String? phone;
  final double balanceDue;

  factory DueCustomerSummary.fromJson(Map<String, dynamic> json) {
    return DueCustomerSummary(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Customer').toString(),
      phone: json['phone']?.toString(),
      balanceDue: toDouble(json['balanceDue']),
    );
  }
}

class StoreRemindersPayload {
  StoreRemindersPayload({
    required this.reminders,
    this.subscriptionAlert,
    required this.dueCustomers,
    required this.lowStockCount,
    required this.expiredCount,
    required this.expiringSoonCount,
  });

  final List<StoreReminderModel> reminders;
  final SubscriptionAlertModel? subscriptionAlert;
  final List<DueCustomerSummary> dueCustomers;
  final int lowStockCount;
  final int expiredCount;
  final int expiringSoonCount;

  factory StoreRemindersPayload.fromJson(Map<String, dynamic> json) {
    final stockCounts = json['stockCounts'] is Map<String, dynamic>
        ? json['stockCounts'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return StoreRemindersPayload(
      reminders: (json['reminders'] is List ? json['reminders'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(StoreReminderModel.fromJson)
          .toList(),
      subscriptionAlert: json['subscriptionAlert'] is Map<String, dynamic>
          ? SubscriptionAlertModel.fromJson(
              json['subscriptionAlert'] as Map<String, dynamic>,
            )
          : null,
      dueCustomers:
          (json['dueCustomers'] is List ? json['dueCustomers'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(DueCustomerSummary.fromJson)
              .toList(),
      lowStockCount: toInt(stockCounts['lowStock']),
      expiredCount: toInt(stockCounts['expired']),
      expiringSoonCount: toInt(stockCounts['expiringSoon']),
    );
  }
}
