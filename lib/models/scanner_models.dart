enum ScanMode {
  auto('AUTO', 'Auto (PC)'),
  billing('BILLING', 'Billing'),
  stockInward('STOCK_INWARD', 'Add Stock'),
  stockReduce('STOCK_REDUCE', 'Reduce'),
  stockLookup('STOCK_LOOKUP', 'Lookup');

  const ScanMode(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

class PairedStation {
  const PairedStation({
    required this.serverUrl,
    required this.stationToken,
    required this.stationCode,
    required this.stationLabel,
    required this.storeName,
    required this.storeCategory,
    required this.activeScreen,
  });

  final String serverUrl;
  final String stationToken;
  final String stationCode;
  final String stationLabel;
  final String storeName;
  final String storeCategory;
  final String activeScreen;

  PairedStation copyWith({
    String? serverUrl,
    String? stationToken,
    String? stationCode,
    String? stationLabel,
    String? storeName,
    String? storeCategory,
    String? activeScreen,
  }) {
    return PairedStation(
      serverUrl: serverUrl ?? this.serverUrl,
      stationToken: stationToken ?? this.stationToken,
      stationCode: stationCode ?? this.stationCode,
      stationLabel: stationLabel ?? this.stationLabel,
      storeName: storeName ?? this.storeName,
      storeCategory: storeCategory ?? this.storeCategory,
      activeScreen: activeScreen ?? this.activeScreen,
    );
  }

  Map<String, dynamic> toJson() => {
    'serverUrl': serverUrl,
    'stationToken': stationToken,
    'stationCode': stationCode,
    'stationLabel': stationLabel,
    'storeName': storeName,
    'storeCategory': storeCategory,
    'activeScreen': activeScreen,
  };

  factory PairedStation.fromJson(Map<String, dynamic> json) {
    return PairedStation(
      serverUrl: (json['serverUrl'] ?? '').toString(),
      stationToken: (json['stationToken'] ?? '').toString(),
      stationCode: (json['stationCode'] ?? '').toString(),
      stationLabel: (json['stationLabel'] ?? 'Counter 1').toString(),
      storeName: (json['storeName'] ?? 'POS Store').toString(),
      storeCategory: (json['storeCategory'] ?? 'GENERAL').toString(),
      activeScreen: (json['activeScreen'] ?? 'BILLING').toString(),
    );
  }
}

class ScanResult {
  const ScanResult({
    required this.ok,
    required this.barcode,
    required this.action,
    required this.mode,
    required this.activeScreen,
    required this.found,
    required this.qty,
    required this.message,
    this.productName,
    this.sellingPrice,
    this.stockQty,
    this.unit,
    this.packSize,
    this.size,
    this.error,
    required this.timestamp,
  });

  final bool ok;
  final String barcode;
  final String action;
  final String mode;
  final String activeScreen;
  final bool found;
  final double qty;
  final String message;
  final String? productName;
  final double? sellingPrice;
  final double? stockQty;
  final String? unit;
  final String? packSize;
  final String? size;
  final String? error;
  final DateTime timestamp;
}

class PaymentQrData {
  const PaymentQrData({
    required this.orderId,
    required this.amount,
    required this.currency,
    required this.status,
    this.qrBase64,
    required this.upiUri,
    required this.upiId,
    required this.upiName,
    required this.storeName,
    required this.stationLabel,
    required this.expiresAt,
    this.paidAt,
    required this.createdAt,
  });

  final String orderId;
  final double amount;
  final String currency;
  final String status; // ACTIVE, PAID, EXPIRED, CANCELLED
  final String? qrBase64;
  final String upiUri;
  final String upiId;
  final String upiName;
  final String storeName;
  final String stationLabel;
  final DateTime expiresAt;
  final DateTime? paidAt;
  final DateTime createdAt;

  PaymentQrData copyWith({
    String? status,
    DateTime? paidAt,
  }) {
    return PaymentQrData(
      orderId: orderId,
      amount: amount,
      currency: currency,
      status: status ?? this.status,
      qrBase64: qrBase64,
      upiUri: upiUri,
      upiId: upiId,
      upiName: upiName,
      storeName: storeName,
      stationLabel: stationLabel,
      expiresAt: expiresAt,
      paidAt: paidAt ?? this.paidAt,
      createdAt: createdAt,
    );
  }

  factory PaymentQrData.fromJson(Map<String, dynamic> json) {
    final amountRaw = json['amount'];
    final amount = amountRaw is num
        ? amountRaw.toDouble()
        : double.tryParse((amountRaw ?? '0').toString()) ?? 0;
    return PaymentQrData(
      orderId: (json['orderId'] ?? '').toString(),
      amount: amount,
      currency: (json['currency'] ?? 'INR').toString(),
      status: (json['status'] ?? 'ACTIVE').toString(),
      qrBase64: json['qrBase64']?.toString(),
      upiUri: (json['upiUri'] ?? '').toString(),
      upiId: (json['upiId'] ?? '').toString(),
      upiName: (json['upiName'] ?? '').toString(),
      storeName: (json['storeName'] ?? 'POS Store').toString(),
      stationLabel: (json['stationLabel'] ?? 'Counter').toString(),
      expiresAt:
          DateTime.tryParse((json['expiresAt'] ?? '').toString()) ??
          DateTime.now().add(const Duration(minutes: 5)),
      paidAt: json['paidAt'] != null
          ? DateTime.tryParse(json['paidAt'].toString())
          : null,
      createdAt:
          DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }
}
