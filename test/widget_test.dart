import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:billin_pos_scanner/main.dart';
import 'package:billin_pos_scanner/models/customer_models.dart';
import 'package:billin_pos_scanner/models/pos_models.dart';
import 'package:billin_pos_scanner/screens/customer_home_shell.dart';
import 'package:billin_pos_scanner/screens/pos_home_shell.dart';
import 'package:billin_pos_scanner/services/customer_api.dart';
import 'package:billin_pos_scanner/services/offline_sync_service.dart';
import 'package:billin_pos_scanner/services/pos_api.dart';
import 'package:billin_pos_scanner/services/scanner_api.dart';
import 'package:billin_pos_scanner/services/stock_export_service.dart';
import 'package:billin_pos_scanner/services/voice_billing_parser.dart';

void main() {
  test('ScannerApi parses valid pairing QR payload and normalizes URL', () {
    final api = ScannerApi();
    expect(api.normalizeUrl('192.168.1.10:3000/'), 'http://192.168.1.10:3000');
    expect(
      api.normalizeUrl('billbadshah.in/'),
      'https://billbadshah.in',
    );
    expect(
      api.normalizeUrl('https://billbadshah.in/'),
      'https://billbadshah.in',
    );

    final parsed = api.parsePairingQr(
      '{"t":"BILLIN_SCANNER","u":"https://billbadshah.in/","c":"K7M4P2","k":"tok123"}',
    );
    expect(parsed, isNotNull);
    expect(parsed!['url'], 'https://billbadshah.in');
    expect(parsed['code'], 'K7M4P2');
    expect(parsed['token'], 'tok123');

    expect(api.parsePairingQr('8901314010520'), isNull);
  });

  test('UserSession role permissions match Manager, Cashier, and Scanner Staff', () {
    final manager = UserSession(
      token: 't',
      serverUrl: 'https://pos.codeatinfotech.com',
      userId: '1',
      name: 'M',
      email: 'm@x.com',
      role: 'MANAGER',
    );
    expect(manager.isManagerOrOwner, isTrue);
    expect(manager.canBill, isTrue);
    expect(manager.canManageStock, isTrue);

    final cashier = UserSession(
      token: 't',
      serverUrl: 'https://pos.codeatinfotech.com',
      userId: '2',
      name: 'C',
      email: 'c@x.com',
      role: 'CASHIER',
    );
    expect(cashier.isManagerOrOwner, isFalse);
    expect(cashier.canBill, isTrue);
    expect(cashier.canViewBills, isTrue);
    expect(cashier.canManageStock, isFalse);

    final scanner = UserSession(
      token: 't',
      serverUrl: 'https://pos.codeatinfotech.com',
      userId: '3',
      name: 'S',
      email: 's@x.com',
      role: 'SCANNER_STAFF',
    );
    expect(scanner.canBill, isFalse);
    expect(scanner.canManageStock, isTrue);
  });

  testWidgets('App shows Login and Wireless Scanner option without demo stores', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const BillinPosScannerApp());
    await tester.pumpAndSettle();

    expect(find.text('Store & Staff Sign In'), findsOneWidget);
    expect(find.text('Grocery POS — FreshMart'), findsNothing);
    expect(find.text('Cloth POS — Urban Thread'), findsNothing);
    expect(find.text('Super Admin — Platform Hub'), findsNothing);
    expect(find.text('Wireless PC Scanner Mode'), findsOneWidget);
  });

  test('OfflineSyncService cron schedule triggers on interval & daily time', () {
    final now = DateTime(2026, 12, 16, 22, 5);
    const intervalCfg = SyncScheduleConfig(
      mode: OfflineSyncScheduleMode.interval,
      intervalMinutes: 15,
      dailyTime: '22:00',
      syncOnReconnect: true,
      lastSyncedAt: '2026-12-16T21:40:00',
    );
    expect(OfflineSyncService.shouldRunCronNow(intervalCfg, 0, now), isFalse);
    expect(OfflineSyncService.shouldRunCronNow(intervalCfg, 2, now), isTrue);

    const dailyCfg = SyncScheduleConfig(
      mode: OfflineSyncScheduleMode.dailyTime,
      intervalMinutes: 15,
      dailyTime: '22:00',
      syncOnReconnect: true,
    );
    expect(OfflineSyncService.shouldRunCronNow(dailyCfg, 1, now), isTrue);
    expect(
      OfflineSyncService.shouldRunCronNow(
        dailyCfg.copyWith(lastAutoRunDate: '2026-12-16'),
        1,
        now,
      ),
      isFalse,
    );
    expect(
      OfflineSyncService.shouldRunCronNow(
        const SyncScheduleConfig(
          mode: OfflineSyncScheduleMode.manual,
          intervalMinutes: 15,
          dailyTime: '22:00',
          syncOnReconnect: true,
        ),
        3,
        now,
      ),
      isFalse,
    );
  });

  test('OfflineSyncService calculates offline invoice & decrements stock', () {
    final store = StoreProfile(
      id: 'st1',
      name: 'Demo Mart',
      category: 'GROCERY',
      ownerName: 'Nitin',
      phone: '9999999999',
      showUpiQrOnScanner: false,
      invoicePrefix: 'INV',
      gstEnabled: true,
      taxInclusive: true,
    );
    final prod = PosProduct(
      id: 'p1',
      storeId: 'st1',
      name: 'Basmati Rice 5kg',
      sku: 'SKU-RICE',
      barcode: '8901234567890',
      category: 'Grains',
      unit: 'bag',
      allowDecimalQty: false,
      costPrice: 350,
      mrp: 500,
      sellingPrice: 450,
      gstRate: 5,
      stockQty: 10,
      lowStockAt: 2,
      isActive: true,
    );

    final built = OfflineSyncService.calculateOfflineInvoice(
      store: store,
      cashierName: 'Nitin',
      customerName: 'Ramesh',
      customerPhone: '9876543210',
      discountType: 'FLAT',
      discountValue: 50,
      paymentMode: 'CASH',
      items: [CartLine(product: prod, qty: 2)],
    );

    expect(built.invoice.invoiceNo, startsWith('OFF-'));
    expect(built.invoice.grandTotal, 850);
    expect(built.invoice.cashPaid, 850);
    expect(built.updatedProducts.first.stockQty, 8);
  });

  test('StockExportService generates valid EAN-13 check digit & CSV sheet', () {
    final ean = StockExportService.generateEan13Barcode('890');
    expect(ean.length, 13);
    expect(ean, startsWith('890'));
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      final d = int.parse(ean[i]);
      sum += i.isEven ? d : d * 3;
    }
    final expectedCheck = (10 - (sum % 10)) % 10;
    expect(int.parse(ean[12]), expectedCheck);

    final csv = StockExportService.buildStockCsv([
      PosProduct(
        id: 'p1',
        storeId: 'st1',
        name: 'Toor Dal 1kg',
        sku: 'SKU-DAL',
        barcode: ean,
        category: 'Pulses',
        unit: 'pack',
        allowDecimalQty: false,
        costPrice: 120,
        mrp: 165,
        sellingPrice: 150,
        gstRate: 0,
        stockQty: 25,
        lowStockAt: 5,
        isActive: true,
      ),
    ]);
    expect(csv, contains('Product Name,SKU,Barcode'));
    expect(csv, contains('Toor Dal 1kg'));
    expect(csv, contains(ean));
    expect(csv, contains('IN_STOCK'));
  });

  test('ReturnExchangeModel round-trip & offline queue adjusts stock accurately', () async {
    SharedPreferences.setMockInitialValues({});
    final model = ReturnExchangeModel.fromJson({
      'id': 'ret_1',
      'returnNo': 'RET-0001',
      'type': 'EXCHANGE',
      'originalInvoiceId': 'inv_1',
      'originalInvoiceNo': 'URB-0001',
      'customerName': 'Aarav',
      'customerPhone': '9876543210',
      'returnedItems': [
        {
          'productId': 'p_old',
          'productName': 'Kurti M',
          'barcode': '8901111111111',
          'unit': 'pcs',
          'qty': 1,
          'unitPrice': 800,
          'lineTotal': 800,
        }
      ],
      'exchangedItems': [
        {
          'productId': 'p_new',
          'productName': 'Kurti L',
          'barcode': '8902222222222',
          'unit': 'pcs',
          'qty': 1,
          'unitPrice': 950,
          'lineTotal': 950,
        }
      ],
      'returnTotal': 800,
      'exchangeTotal': 950,
      'netAmount': 150,
      'settlementMode': 'UPI',
      'reason': 'Size exchange M -> L',
      'createdAt': '2026-12-18T10:00:00.000Z',
    });

    final back = ReturnExchangeModel.fromJson(model.toJson());
    expect(back.returnNo, 'RET-0001');
    expect(back.type, 'EXCHANGE');
    expect(back.netAmount, 150);
    expect(back.returnedItems.first.productId, 'p_old');
    expect(back.exchangedItems.first.productId, 'p_new');

    final sync = OfflineSyncService();
    final session = UserSession(
      token: 't',
      serverUrl: 'https://pos.codeatinfotech.com',
      userId: 'u1',
      name: 'Owner',
      email: 'owner@x.com',
      role: 'OWNER',
      store: StoreProfile(
        id: 'st1',
        name: 'Store',
        category: 'Apparel',
        ownerName: 'Owner',
        phone: '9999999999',
        showUpiQrOnScanner: false,
        invoicePrefix: 'URB',
        gstEnabled: true,
        taxInclusive: true,
      ),
    );
    sync.snapshot = OfflineSnapshot(
      store: session.store,
      products: [
        PosProduct(
          id: 'p_old',
          storeId: 'st1',
          name: 'Kurti M',
          sku: 'KM',
          barcode: '8901111111111',
          category: 'Apparel',
          unit: 'pcs',
          allowDecimalQty: false,
          costPrice: 500,
          mrp: 900,
          sellingPrice: 800,
          gstRate: 5,
          stockQty: 4,
          lowStockAt: 2,
          isActive: true,
        ),
        PosProduct(
          id: 'p_new',
          storeId: 'st1',
          name: 'Kurti L',
          sku: 'KL',
          barcode: '8902222222222',
          category: 'Apparel',
          unit: 'pcs',
          allowDecimalQty: false,
          costPrice: 600,
          mrp: 1100,
          sellingPrice: 950,
          gstRate: 5,
          stockQty: 6,
          lowStockAt: 2,
          isActive: true,
        ),
      ],
      customers: const [],
      invoices: const [],
      returns: const [],
      cachedAt: DateTime.now().toIso8601String(),
    );

    final inv = PosInvoice(
      id: 'inv_1',
      invoiceNo: 'URB-0001',
      customerName: 'Aarav',
      customerPhone: '9876543210',
      subtotal: 800,
      discountType: 'FLAT',
      discountValue: 0,
      discountAmount: 0,
      taxAmount: 0,
      roundOff: 0,
      grandTotal: 800,
      paymentMode: 'CASH',
      paymentStatus: 'PAID',
      paidAmount: 800,
      dueAmount: 0,
      cashPaid: 800,
      upiPaid: 0,
      cardPaid: 0,
      status: 'PAID',
      createdAt: DateTime.now(),
      items: [],
    );

    final queued = await sync.queueOfflineReturnExchange(
      session: session,
      invoice: inv,
      returnedItems: model.returnedItems,
      exchangedItems: model.exchangedItems,
      returnTotal: 800,
      exchangeTotal: 950,
      settlementMode: 'UPI',
      reason: 'Size swap',
    );

    expect(queued.type, 'EXCHANGE');
    expect(queued.netAmount, 150);
    expect(sync.queue.last.type, 'RETURN_EXCHANGE');
    final prods = sync.snapshot!.products;
    expect(prods.firstWhere((p) => p.id == 'p_old').stockQty, 5);
    expect(prods.firstWhere((p) => p.id == 'p_new').stockQty, 5);
  });

  test('PosProduct resolves relative & external imageUrl paths cleanly', () {
    expect(
      PosProduct.resolveImageUrl(
        'https://billbadshah.in',
        '/api/uploads/products/test_123.jpg',
      ),
      'https://billbadshah.in/api/uploads/products/test_123.jpg',
    );
    expect(
      PosProduct.resolveImageUrl(
        'http://192.168.1.5:3000/',
        'https://cdn.example.com/item.png',
      ),
      'https://cdn.example.com/item.png',
    );
    expect(
      PosProduct.resolveImageUrl('https://billbadshah.in', ''),
      isNull,
    );

    final prod = PosProduct.fromJson({
      'id': 'img1',
      'storeId': 'st1',
      'name': 'Lays Classic',
      'sku': 'SKU-1',
      'barcode': '8901491101837',
      'category': 'Snacks',
      'unit': 'pack',
      'allowDecimalQty': false,
      'imageUrl': '/api/uploads/products/lays.jpg',
      'costPrice': 15,
      'mrp': 20,
      'sellingPrice': 20,
      'gstRate': 12,
      'stockQty': 10,
      'lowStockAt': 3,
      'isActive': true,
    });
    expect(prod.imageUrl, '/api/uploads/products/lays.jpg');
    expect(prod.toJson()['imageUrl'], '/api/uploads/products/lays.jpg');
  });

  test('VoiceBillingParser parses Hinglish loose items, rates, and GST commands', () {
    final catalog = [
      PosProduct(
        id: 'p1',
        storeId: 's1',
        name: 'Colgate Strong Teeth',
        sku: 'COL-1',
        barcode: '8901314010520',
        category: 'Personal Care',
        unit: 'pcs',
        allowDecimalQty: false,
        costPrice: 40,
        mrp: 60,
        sellingPrice: 55,
        gstRate: 18,
        stockQty: 20,
        lowStockAt: 5,
        isActive: true,
      ),
    ];

    final res = VoiceBillingParser.parse(
      'chaval 5 kg 10 rs per kg aur chaval me 5% gst add kare, 2 colgate, payment upi',
      catalog,
    );

    expect(res.actions.length, 4);
    expect(res.actions[0].type, VoiceActionType.addItem);
    expect(res.actions[0].itemName, 'Chaval');
    expect(res.actions[0].qty, 5);
    expect(res.actions[0].unit, 'kg');
    expect(res.actions[0].unitPrice, 10);

    expect(res.actions[1].type, VoiceActionType.setGst);
    expect(res.actions[1].gstRate, 5);

    expect(res.actions[2].type, VoiceActionType.addItem);
    expect(res.actions[2].product?.id, 'p1');
    expect(res.actions[2].qty, 2);

    expect(res.actions[3].type, VoiceActionType.setPayment);
    expect(res.actions[3].paymentMode, 'UPI');

    // Single-clause inline GST & phonetic match test
    final single = VoiceBillingParser.parse(
      'chawal 5 kg ₹10 per kg 5 percent gst',
      catalog,
    );
    expect(single.actions.length, 1);
    expect(single.actions.first.type, VoiceActionType.addItem);
    expect(single.actions.first.qty, 5);
    expect(single.actions.first.unit, 'kg');
    expect(single.actions.first.unitPrice, 10);
    expect(single.actions.first.gstRate, 5);
    expect(VoiceBillingParser.phoneticMatch('Chawal', 'chaval'), isTrue);

    // Partial match returns suggestions, unrelated word returns not-found
    final multiCatalog = [
      ...catalog,
      PosProduct(
        id: 'p2',
        storeId: 's1',
        name: 'Colgate Max Fresh Gel',
        sku: 'COL-2',
        barcode: '8901314010999',
        category: 'Personal Care',
        unit: 'pcs',
        allowDecimalQty: false,
        costPrice: 50,
        mrp: 75,
        sellingPrice: 70,
        gstRate: 18,
        stockQty: 15,
        lowStockAt: 5,
        isActive: true,
      ),
    ];
    final partial = VoiceBillingParser.parse('colg 2', multiCatalog);
    expect(partial.actions.first.product, isNull);
    expect(partial.actions.first.suggestions.length, 2);

    final missing = VoiceBillingParser.parse('xyzunknownitem 1', multiCatalog);
    expect(missing.actions.first.product, isNull);
    expect(missing.actions.first.suggestions, isEmpty);

    // Additive GST merge vs explicit set GST inside View & Bill
    final addGst = VoiceBillingParser.parse('5% gst add karo', multiCatalog);
    expect(addGst.actions.first.type, VoiceActionType.setGst);
    expect(addGst.actions.first.gstRate, 5);
    expect(addGst.actions.first.isAdditiveGst, isTrue);
    expect(addGst.actions.first.itemName, isNull);

    final setGst = VoiceBillingParser.parse('set 12% gst', multiCatalog);
    expect(setGst.actions.first.type, VoiceActionType.setGst);
    expect(setGst.actions.first.gstRate, 12);
    expect(setGst.actions.first.isAdditiveGst, isFalse);
  });

  test('OfflineSyncService upsertCachedProducts immediately notifies & decrements stock', () {
    final sync = OfflineSyncService();
    final prod = PosProduct(
      id: 'p10',
      storeId: 's1',
      name: 'Tata Salt',
      sku: 'SALT-1',
      barcode: '8904043901015',
      category: 'Grocery',
      unit: 'kg',
      allowDecimalQty: false,
      costPrice: 20,
      mrp: 28,
      sellingPrice: 26,
      gstRate: 0,
      stockQty: 50,
      lowStockAt: 5,
      isActive: true,
    );
    sync.snapshot = OfflineSnapshot(
      store: null,
      products: [prod],
      customers: const [],
      invoices: const [],
      returns: const [],
      cachedAt: DateTime.now().toIso8601String(),
    );
    var notified = 0;
    sync.addListener(() => notified++);

    sync.upsertCachedProducts([prod.copyWith(stockQty: 47)]);
    expect(sync.snapshot!.products.first.stockQty, 47);
    expect(notified, 1);
  });

  test('Petpooja Models deserialize Tables, KOTs, Coupons and Shift Register', () {
    final table = DiningTableModel.fromJson({
      'id': 't1',
      'areaName': 'AC Lounge',
      'tableName': 'A1',
      'capacity': 4,
      'status': 'OCCUPIED',
      'guestCount': 3,
      'currentKotId': 'k1',
      'activeKot': {
        'id': 'k1',
        'kotNo': 'KOT-101',
        'channel': 'DINE_IN',
        'station': 'MAIN_KITCHEN',
        'status': 'PREPARING',
        'customerName': 'Table A1',
        'subtotal': 420,
        'totalAmount': 420,
        'items': [
          {
            'productName': 'Paneer Tikka',
            'unit': 'plate',
            'qty': 2,
            'unitPrice': 210,
            'gstRate': 5,
            'station': 'TANDOOR',
          }
        ],
      },
    });
    expect(table.tableName, 'A1');
    expect(table.activeKot?.kotNo, 'KOT-101');
    expect(table.activeKot?.items.first.productName, 'Paneer Tikka');

    final coupon = CouponModel.fromJson({
      'id': 'c1',
      'code': 'WELCOME10',
      'title': '10% Off',
      'discountType': 'PERCENT',
      'discountValue': 10,
      'minOrderAmount': 200,
      'maxDiscount': 100,
      'usedCount': 4,
      'isActive': true,
    });
    expect(coupon.code, 'WELCOME10');
    expect(coupon.discountValue, 10);

    final shift = ShiftRegisterModel.fromJson({
      'id': 's1',
      'openedByName': 'Aarav',
      'status': 'CLOSED',
      'openingCash': 1000,
      'expectedCash': 4500,
      'actualCash': 4500,
      'variance': 0,
      'totalSales': 8500,
      'totalCash': 3500,
      'totalUpi': 4000,
      'totalCard': 1000,
      'totalExpenses': 0,
      'invoiceCount': 18,
      'openedAt': '2026-12-22T09:00:00Z',
    });
    expect(shift.status, 'CLOSED');
    expect(shift.variance, 0);
    expect(shift.invoiceCount, 18);
  });

  test('StoreProfile CategoryFeaturesModel adapts Hotel, Cloth & Service presets cleanly', () {
    final hotel = StoreProfile.fromJson({
      'id': 's_h',
      'name': 'Grand Hotel',
      'category': 'GENERAL',
      'businessCategoryCode': 'HOTEL_RESORT',
      'ownerName': 'Raj',
      'phone': '9999999999',
    });
    expect(hotel.features.enableTablesKot, isTrue);
    expect(hotel.features.enableKdsKitchen, isTrue);
    expect(hotel.features.enableOnlineOrders, isTrue);
    expect(hotel.features.enableRecipes, isTrue);
    expect(hotel.features.isServiceIndustry, isTrue);

    final cloth = StoreProfile.fromJson({
      'id': 's_c',
      'name': 'Urban Vastra',
      'category': 'CLOTH_RETAIL',
      'businessCategoryCode': 'CLOTH_RETAIL',
      'ownerName': 'Aarav',
      'phone': '9876543210',
    });
    expect(cloth.features.hasSizeColor, isTrue);
    expect(cloth.features.enableTablesKot, isFalse);
    expect(cloth.features.enableKdsKitchen, isFalse);
    expect(cloth.features.enableOnlineOrders, isFalse);
    expect(cloth.features.enableReturnExchange, isTrue);
    expect(isServiceUnitFlutter('service'), isTrue);
    expect(isServiceUnitFlutter('night'), isTrue);
    expect(isServiceUnitFlutter('test'), isTrue);
    expect(isServiceUnitFlutter('month'), isTrue);
    expect(isServiceUnitFlutter('pcs'), isFalse);

    final clinic = StoreProfile.fromJson({
      'id': 's_clinic',
      'name': 'City Care Clinic',
      'category': 'GENERAL',
      'businessCategoryCode': 'CLINIC_LAB',
      'ownerName': 'Dr. Sharma',
      'phone': '9888888888',
    });
    expect(clinic.features.isServiceIndustry, isTrue);
    expect(clinic.features.enableTablesKot, isTrue);
    expect(clinic.features.enablePurchases, isFalse);
    expect(clinic.features.enableCreditLedger, isFalse);

    final laundry = StoreProfile.fromJson({
      'id': 's_laundry',
      'name': 'Sparkle Laundry',
      'category': 'GENERAL',
      'businessCategoryCode': 'LAUNDRY_DRYCLEAN',
      'ownerName': 'Amit',
      'phone': '9777777777',
    });
    expect(laundry.features.isServiceIndustry, isTrue);
    expect(laundry.features.hasLooseWeight, isTrue);
    expect(laundry.features.enableBarcodeTags, isTrue);
  });

  test('StoreProfile per-store categoryFeatures overrides Hotel defaults & StoreReminderModel parses', () {
    final restrictedHotel = StoreProfile.fromJson({
      'id': 's_h_override',
      'name': 'Room Only Lodge',
      'category': 'GENERAL',
      'businessCategoryCode': 'HOTEL_RESORT',
      'ownerName': 'Nitin',
      'phone': '9999999999',
      'categoryFeatures': {
        'enableTablesKot': false,
        'enableOnlineOrders': false,
        'enableCreditLedger': false,
      },
    });
    expect(restrictedHotel.features.enableTablesKot, isFalse);
    expect(restrictedHotel.features.enableOnlineOrders, isFalse);
    expect(restrictedHotel.features.enableCreditLedger, isFalse);
    expect(restrictedHotel.features.isServiceIndustry, isTrue);

    final reminder = StoreReminderModel.fromJson({
      'id': 'r1',
      'storeId': 's_h_override',
      'storeName': 'Room Only Lodge',
      'title': 'Renewal Due in 3 Days',
      'message': 'Please renew your Pro plan.',
      'type': 'RENEWAL',
      'status': 'PENDING',
      'createdBy': 'SUPER_ADMIN',
      'createdAt': '2026-12-22T10:00:00Z',
    });
    expect(reminder.createdBy, 'SUPER_ADMIN');
    expect(reminder.type, 'RENEWAL');
    expect(reminder.status, 'PENDING');
  });

  test('Customer Panel models parse Stores, Orders, Bills & Khata Cards cleanly', () {
    final storeCard = PublicStoreCard.fromJson({
      'id': 'st1',
      'name': 'Nitin Restaurant',
      'category': 'GENERAL',
      'businessCategoryCode': 'RESTAURANT_CAFE',
      'categoryLabel': 'Cafe / Restaurant',
      'phone': '9876543210',
      'productCount': 24,
      'myLoyaltyPoints': 45,
      'myBillsCount': 3,
      'myBalanceDue': 120.5,
    });
    expect(storeCard.name, 'Nitin Restaurant');
    expect(storeCard.features.enableTablesKot, isTrue);
    expect(storeCard.myLoyaltyPoints, 45);
    expect(storeCard.myBalanceDue, 120.5);

    final bill = CustomerBillModel.fromJson({
      'id': 'inv1',
      'invoiceNo': 'INV-0001',
      'customerName': 'Rahul',
      'customerPhone': '9876543210',
      'subtotal': 190,
      'discountType': 'FLAT',
      'discountValue': 0,
      'discountAmount': 0,
      'taxAmount': 10,
      'roundOff': 0,
      'grandTotal': 200,
      'paymentMode': 'UPI',
      'paymentStatus': 'PAID',
      'paidAmount': 200,
      'dueAmount': 0,
      'cashPaid': 0,
      'upiPaid': 200,
      'cardPaid': 0,
      'status': 'PAID',
      'createdAt': '2026-12-22T12:00:00Z',
      'items': [],
      'store': {
        'id': 'st1',
        'name': 'Nitin Restaurant',
        'upiId': 'nitin@okicici',
        'businessCategoryCode': 'RESTAURANT_CAFE',
      },
    });
    expect(bill.storeName, 'Nitin Restaurant');
    expect(bill.invoice.grandTotal, 200);
    expect(bill.toStoreProfileFallback().upiId, 'nitin@okicici');
  });

  testWidgets('Customer / User Portal tab switches cleanly to Registration on LoginScreen', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const BillinPosScannerApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('User / Customer'));
    await tester.pumpAndSettle();
    expect(find.text('BillBadshah Customer'), findsOneWidget);
    expect(find.text('Sign in with Mobile Number'), findsOneWidget);
    expect(find.text('Use Demo'), findsOneWidget);
    expect(find.text('New Registration'), findsOneWidget);

    await tester.ensureVisible(find.text('Use Demo'));
    await tester.tap(find.text('Use Demo'));
    await tester.pumpAndSettle();
    expect(find.text('9876501111'), findsOneWidget);

    await tester.ensureVisible(find.text('New Registration'));
    await tester.tap(find.text('New Registration'));
    await tester.pumpAndSettle();
    expect(find.text('Full Name *'), findsOneWidget);
    expect(find.text('Contact / Mobile Number (10 digits) *'), findsOneWidget);
    expect(find.text('Create Your User Profile'), findsOneWidget);
  });

  testWidgets('Responsive UI has zero layout overflow on 320x640 compact phone', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const BillinPosScannerApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('help@billbadshah.in'), findsOneWidget);
    expect(find.text('+91 87359 95467'), findsOneWidget);
    expect(find.text('billbadshah.in'), findsOneWidget);

    await tester.tap(find.text('User / Customer'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('New Registration'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify CustomerHomeShell bottom bar & screen layout at 320px width
    await tester.pumpWidget(
      MaterialApp(
        home: CustomerHomeShell(
          customerApi: CustomerApi(),
          session: CustomerSession(
            token: 'tok',
            serverUrl: 'http://127.0.0.1:1',
            customer: CustomerAccountModel(
              id: 'c1',
              name: 'Nitin Dube Very Long Customer Name',
              phone: '9876543210',
              city: 'Ahmedabad',
            ),
          ),
          onSessionUpdated: (_) {},
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify PosHomeShell header & bottom nav bar at 320px width
    await tester.pumpWidget(
      MaterialApp(
        home: PosHomeShell(
          posApi: PosApi(),
          session: UserSession(
            token: 'tok',
            serverUrl: 'http://127.0.0.1:1',
            userId: 'u1',
            name: 'Admin User',
            email: 'admin@test.com',
            role: 'OWNER',
          ),
          onSessionUpdated: (_) {},
          onLogout: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
