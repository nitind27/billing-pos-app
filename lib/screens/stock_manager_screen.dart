import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/stock_export_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/barcode_label_sheet.dart';
import '../widgets/barcode_scan_modal.dart';
import '../widgets/product_thumbnail.dart';
import 'today_menu_screen.dart';
import 'hospitality_menu_form_screen.dart';
import '../utils/app_toast.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_filter_bar.dart';

class StockManagerScreenController extends GetxController {
  StockManagerScreenController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  final searchCtrl = TextEditingController();
  Timer? debounce;

  List<PosProduct> products = [];
  String stockStatus = 'ALL';
  String categoryFilter = 'ALL';
  int totalUnits = 0;
  int lowCount = 0;
  int outCount = 0;
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    posApi.offlineSync.addListener(_syncFromCache);
    _syncFromCache();
    load();
  }

  void _syncFromCache() {
    final cached = posApi.offlineSync.snapshot?.products;
    if (cached == null || cached.isEmpty || isClosed) return;
    final map = {for (final p in cached) p.id: p};
    if (products.isEmpty) {
      products = cached;
    } else {
      products = products.map((p) => map[p.id] ?? p).toList();
    }
    totalUnits = cached.fold(0, (s, p) => s + p.stockQty.round());
    lowCount = cached.where((p) => p.isLowStock).length;
    outCount = cached.where((p) => p.isOutOfStock).length;
    loading = false;
    if (!isClosed) update();
  }

  @override
  void onClose() {
    posApi.offlineSync.removeListener(_syncFromCache);
    debounce?.cancel();
    searchCtrl.dispose();
    super.onClose();
  }

  Future<void> load() async {
    if (products.isEmpty) loading = true;
    error = null;
    if (!isClosed) update();
    try {
      final res = await posApi.fetchProducts(
        session,
        q: searchCtrl.text,
        stockStatus: stockStatus,
        limit: 100,
      );
      if (isClosed) return;
      products = res.products;
      totalUnits = res.totalUnits;
      lowCount = res.lowStockCount;
      outCount = res.outOfStockCount;
      update();
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        error = 'Failed to load stock.';
        update();
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> scanInStock(BuildContext context) async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Product for Stock',
      subtitle: 'Inward existing item or add new product',
    );
    if (code == null || !context.mounted) return;

    try {
      final res = await posApi.lookupBarcode(session, code);
      if (!context.mounted) return;
      if (res.inStoreProduct != null) {
        showAdjustStockSheet(context, res.inStoreProduct!);
      } else {
        showAddProductSheet(
          context,
          initialBarcode: code,
          suggestion: res.suggestion,
        );
      }
    } on PosApiException catch (e) {
      showMsg(e.message, isError: true);
    } catch (_) {
      showMsg('Barcode lookup failed.', isError: true);
    }
  }

  Future<void> showPhotoPickerDialog(BuildContext context, PosProduct product) async {
    final urlCtrl = TextEditingController(text: product.imageUrl ?? '');
    final curUrl = RxnString(product.imageUrl);
    final busy = false.obs;
    final note = RxnString();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Obx(() {
        final isBusy = busy.value;
        final curNote = note.value;
        final curImgUrl = curUrl.value;

        Future<void> runSaveUrl(String? next) async {
          final updated = await posApi.updateProductImage(
            session,
            productId: product.id,
            imageUrl: next,
          );
          curUrl.value = updated.imageUrl;
          load();
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Product Photo — ${product.name}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  ProductThumbnail(
                    serverUrl: session.serverUrl,
                    imageUrl: curImgUrl,
                    size: 64,
                    borderRadius: 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.indigo,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                          ),
                          onPressed: isBusy
                              ? null
                              : () async {
                                  busy.value = true;
                                  note.value = 'Searching image automatically...';
                                  final found = await posApi.searchProductImage(
                                    session,
                                    barcode: product.barcode,
                                    query: product.name,
                                    productId: product.id,
                                  );
                                  busy.value = false;
                                  if (found != null) {
                                    curUrl.value = found;
                                    urlCtrl.text = found;
                                    note.value = 'Auto-fetched & saved!';
                                    load();
                                  } else {
                                    note.value =
                                        'Not found automatically. Choose file or paste URL.';
                                  }
                                },
                          icon: const AppIcon(HugeIcons.strokeRoundedSparkles, size: 15),
                          label: const Text('Auto Find', style: TextStyle(fontSize: 12)),
                        ),
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () async {
                                  final picked = await ImagePicker().pickImage(
                                    source: ImageSource.gallery,
                                    imageQuality: 82,
                                  );
                                  if (picked == null) return;
                                  busy.value = true;
                                  note.value = 'Uploading file...';
                                  try {
                                    final uploaded = await posApi.uploadProductImageFile(
                                      session,
                                      picked.path,
                                      barcode: product.barcode,
                                      name: product.name,
                                      productId: product.id,
                                    );
                                    curUrl.value = uploaded;
                                    urlCtrl.text = uploaded;
                                    note.value = 'Photo uploaded & saved!';
                                    load();
                                  } on PosApiException catch (e) {
                                    note.value = e.message;
                                  } finally {
                                    busy.value = false;
                                  }
                                },
                          icon: const AppIcon(HugeIcons.strokeRoundedImage01, size: 15),
                          label: const Text('File', style: TextStyle(fontSize: 12)),
                        ),
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () async {
                                  final picked = await ImagePicker().pickImage(
                                    source: ImageSource.camera,
                                    imageQuality: 82,
                                  );
                                  if (picked == null) return;
                                  busy.value = true;
                                  note.value = 'Uploading camera photo...';
                                  try {
                                    final uploaded = await posApi.uploadProductImageFile(
                                      session,
                                      picked.path,
                                      barcode: product.barcode,
                                      name: product.name,
                                      productId: product.id,
                                    );
                                    curUrl.value = uploaded;
                                    urlCtrl.text = uploaded;
                                    note.value = 'Photo uploaded & saved!';
                                    load();
                                  } on PosApiException catch (e) {
                                    note.value = e.message;
                                  } finally {
                                    busy.value = false;
                                  }
                                },
                          icon: const AppIcon(HugeIcons.strokeRoundedCamera01, size: 15),
                          label: const Text('Camera', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Or Paste Image URL (https://...)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: isBusy
                        ? null
                        : () async {
                            busy.value = true;
                            note.value = 'Saving URL...';
                            try {
                              final raw = urlCtrl.text.trim();
                              if (raw.isEmpty) {
                                await runSaveUrl(null);
                                note.value = 'Photo cleared.';
                              } else {
                                final cached = await posApi.applyProductImageUrl(
                                  session,
                                  raw,
                                  barcode: product.barcode,
                                  productId: product.id,
                                );
                                await runSaveUrl(cached);
                                urlCtrl.text = cached;
                                note.value = 'Image URL saved!';
                              }
                            } on PosApiException catch (e) {
                              note.value = e.message;
                            } finally {
                              busy.value = false;
                            }
                          },
                    child: const Text('Save'),
                  ),
                ],
              ),
              if (curNote != null) ...[
                const SizedBox(height: 8),
                Text(
                  curNote,
                  style: const TextStyle(
                    fontSize: 12,
                    color: PosTheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        );
      }),
    );
  }

  void showAdjustStockSheet(BuildContext context, PosProduct product) {
    final qtyCtrl = TextEditingController(text: '10');
    final noteCtrl = TextEditingController();
    final mode = 'INWARD'.obs;
    final saving = false.obs;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Obx(() {
        final curMode = mode.value;
        final isSaving = saving.value;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ProductThumbnail(
                    serverUrl: session.serverUrl,
                    imageUrl: product.imageUrl,
                    size: 46,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Barcode: ${product.barcode}  •  Current: ${formatQtyClean(product.stockQty)} ${product.unit}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: PosTheme.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Change Photo',
                    onPressed: () {
                      Navigator.pop(ctx);
                      showPhotoPickerDialog(context, product);
                    },
                    icon: const AppIcon(HugeIcons.strokeRoundedImageAdd02, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'INWARD',
                    label: Text('+ Add Stock'),
                  ),
                  ButtonSegment(
                    value: 'ADJUSTMENT',
                    label: Text('− Reduce Stock'),
                  ),
                ],
                selected: {curMode},
                onSelectionChanged: (v) => mode.value = v.first,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [1, 10, 25, 50, 100]
                    .map(
                      (q) => ActionChip(
                        label: Text('×$q'),
                        onPressed: () => qtyCtrl.text = '$q',
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantity',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      curMode == 'INWARD' ? PosTheme.emerald : PosTheme.amber,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: isSaving
                    ? null
                    : () async {
                        final raw = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                        if (raw <= 0) return;
                        saving.value = true;
                        try {
                          final delta = curMode == 'INWARD' ? raw : -raw;
                          final updated = await posApi.adjustStock(
                            session,
                            productId: product.id,
                            qtyDelta: delta,
                            type: curMode,
                            note: noteCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          showMsg(
                            '${updated.name}: Stock updated to ${formatQtyClean(updated.stockQty)} ${updated.unit}',
                          );
                          load();
                        } on PosApiException catch (e) {
                          showMsg(e.message, isError: true);
                        } finally {
                          saving.value = false;
                        }
                      },
                child: Text(
                  isSaving
                      ? 'Saving...'
                      : curMode == 'INWARD'
                      ? 'Save Stock Inward'
                      : 'Save Stock Reduction',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Future<void> showHospitalityMenuSheet(
    BuildContext context, {
    PosProduct? editing,
    int initialTab = 0,
  }) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HospitalityMenuFormScreen(
          posApi: posApi,
          session: session,
          existingProducts: products,
          editing: editing,
          initialTab: initialTab,
        ),
      ),
    );
    if (saved == true && !isClosed) {
      load();
    }
  }

  void showQuickStarterMenuSheet(BuildContext context) {
    final existingNames = {
      for (final p in products) p.name.trim().toLowerCase(),
    };
    final starters = <Map<String, dynamic>>[
      {'name': 'Plain Chapati', 'cat': 'Roti & Chapati', 'unit': 'pcs', 'pack': '1 Piece', 'price': 12.0, 'sel': true},
      {'name': 'Butter Chapati', 'cat': 'Roti & Chapati', 'unit': 'pcs', 'pack': '1 Piece', 'price': 15.0, 'sel': true},
      {'name': 'Tandoori Roti', 'cat': 'Roti & Chapati', 'unit': 'pcs', 'pack': '1 Piece', 'price': 20.0, 'sel': true},
      {'name': 'Butter Naan', 'cat': 'Roti & Chapati', 'unit': 'pcs', 'pack': '1 Piece', 'price': 45.0, 'sel': false},
      {'name': 'Dal Fry', 'cat': 'Dal & Rice', 'unit': 'plate', 'pack': 'Full Plate', 'price': 120.0, 'sel': true},
      {'name': 'Dal Tadka', 'cat': 'Dal & Rice', 'unit': 'plate', 'pack': 'Full Plate', 'price': 140.0, 'sel': true},
      {'name': 'Plain Rice', 'cat': 'Dal & Rice', 'unit': 'plate', 'pack': 'Full Plate', 'price': 80.0, 'sel': true},
      {'name': 'Jeera Rice', 'cat': 'Dal & Rice', 'unit': 'plate', 'pack': 'Full Plate', 'price': 110.0, 'sel': true},
      {'name': 'Paneer Butter Masala', 'cat': 'Sabzi & Main Course', 'unit': 'plate', 'pack': 'Full Plate', 'price': 220.0, 'sel': true},
      {'name': 'Mix Veg', 'cat': 'Sabzi & Main Course', 'unit': 'plate', 'pack': 'Full Plate', 'price': 170.0, 'sel': false},
      {'name': 'Regular Fixed Thali', 'cat': 'Fixed Thali & Combos', 'unit': 'thali', 'pack': '4 Chapati + Dal + 2 Sabzi + Rice + Salad', 'price': 150.0, 'sel': true},
      {'name': 'Special Fixed Thali', 'cat': 'Fixed Thali & Combos', 'unit': 'thali', 'pack': '3 Butter Roti + Paneer + Dal + Jeera Rice + Sweet + Chaas', 'price': 220.0, 'sel': true},
      {'name': 'Masala Chai', 'cat': 'Tea, Coffee & Drinks', 'unit': 'cup', 'pack': 'Hot Cup', 'price': 20.0, 'sel': true},
      {'name': 'Cold Coffee', 'cat': 'Tea, Coffee & Drinks', 'unit': 'glass', 'pack': 'Chilled 300ml', 'price': 90.0, 'sel': false},
      {'name': 'Veg Sandwich', 'cat': 'Starters & Snacks', 'unit': 'pcs', 'pack': 'Grilled', 'price': 80.0, 'sel': false},
    ];
    final priceCtrls = [
      for (final s in starters)
        TextEditingController(text: (s['price'] as double).toStringAsFixed(0)),
    ];
    final selected = starters.map((s) => s['sel'] == true).toList().obs;
    final busy = false.obs;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Obx(() {
        final isBusy = busy.value;
        final selectedCount = selected.where((v) => v).length;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              14,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom + 18,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '1-Tap Restaurant Starter Menu',
                            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          Text(
                            'Chapati, Dal, Rice, Sabzi, Fixed Thali & Chai tick karke ek saath add karein',
                            style: TextStyle(fontSize: 11, color: PosTheme.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const AppIcon(HugeIcons.strokeRoundedCancel01),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    itemCount: starters.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, idx) {
                      final item = starters[idx];
                      final name = item['name'] as String;
                      final already = existingNames.contains(name.toLowerCase());
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Checkbox(
                              value: selected[idx],
                              onChanged: already
                                  ? null
                                  : (v) => selected[idx] = v == true,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    already ? '$name (Added)' : name,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: already ? PosTheme.muted : PosTheme.ink,
                                    ),
                                  ),
                                  Text(
                                    '${item['cat']} · ${item['pack']} (${item['unit']})',
                                    style: const TextStyle(fontSize: 10.5, color: PosTheme.muted),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 72,
                              child: TextField(
                                controller: priceCtrls[idx],
                                enabled: !already,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.right,
                                decoration: const InputDecoration(
                                  prefixText: '₹',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: PosTheme.emerald,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: isBusy || selectedCount == 0
                      ? null
                      : () async {
                          busy.value = true;
                          var added = 0;
                          for (var i = 0; i < starters.length; i++) {
                            final item = starters[i];
                            final name = item['name'] as String;
                            if (!selected[i] || existingNames.contains(name.toLowerCase())) {
                              continue;
                            }
                            final price = double.tryParse(priceCtrls[i].text.trim()) ?? (item['price'] as double);
                            if (price <= 0) continue;
                            try {
                              await posApi.createProduct(session, {
                                'name': name,
                                'category': item['cat'],
                                'packSize': item['pack'],
                                'color': 'Veg',
                                'unit': item['unit'],
                                'gstRate': 5,
                                'mrp': price,
                                'sellingPrice': price,
                                'stockQty': 999,
                                'lowStockAt': 0,
                              });
                              added++;
                            } catch (_) {}
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          showMsg('Added $added menu items! Tables par order lene ke liye ready ✓');
                          load();
                        },
                  icon: const AppIcon(HugeIcons.strokeRoundedZap),
                  label: Text(
                    isBusy ? 'Adding Menu Items...' : 'Add $selectedCount Selected Dishes to Menu',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  void showAddProductSheet(
    BuildContext context, {
    String initialBarcode = '',
    Map<String, dynamic>? suggestion,
  }) {
    final preset = VerticalCategoryPreset.forStore(session.store);
    if (preset.isHospitality && initialBarcode.trim().isEmpty && suggestion == null) {
      showHospitalityMenuSheet(context);
      return;
    }
    final feat = session.store?.features ?? const CategoryFeaturesModel();
    final defaultCat = (suggestion?['category'] ?? '').toString().trim().isNotEmpty
        ? (suggestion?['category'] ?? '').toString().trim()
        : preset.categories.first;
    final defaultUnit = (suggestion?['unit'] ?? '').toString().trim().isNotEmpty
        ? (suggestion?['unit'] ?? '').toString().trim()
        : preset.unitPresets.first;
    final barcodeCtrl = TextEditingController(text: initialBarcode);
    final nameCtrl = TextEditingController(
      text: (suggestion?['name'] ?? '').toString(),
    );
    final categoryCtrl = TextEditingController(text: defaultCat);
    final packCtrl = TextEditingController(
      text: (suggestion?['packSize'] ??
              (preset.isHospitality ? 'Full Plate' : ''))
          .toString(),
    );
    final sizeCtrl = TextEditingController(
      text: preset.isCloth ? preset.variantPresets.first : '',
    );
    final colorCtrl = TextEditingController();
    final lowStockCtrl = TextEditingController(
      text: feat.isServiceIndustry || preset.isHospitality ? '5' : '5',
    );
    final expiryCtrl = TextEditingController();
    final mrpCtrl = TextEditingController(
      text: suggestion?['mrp'] != null ? suggestion!['mrp'].toString() : '',
    );
    final priceCtrl = TextEditingController(
      text: suggestion?['mrp'] != null ? suggestion!['mrp'].toString() : '',
    );
    final stockCtrl = TextEditingController(
      text: preset.isHospitality || feat.isServiceIndustry ? '999' : '20',
    );
    final imageUrlCtrl = TextEditingController(
      text: (suggestion?['imageUrl'] ?? '').toString(),
    );
    final customUnits = <String>{
      ...preset.unitPresets,
      'pcs',
      'kg',
      'g',
      'ltr',
      'ml',
      'tin',
      'jar',
      'plate',
      'thali',
      'combo',
      'cup',
      'bowl',
      'box',
      'pack',
      'service',
    }.toList();
    final imageUrl = ((suggestion?['imageUrl'] ?? '').toString().trim()).obs;
    final imageBusy = false.obs;
    final lookupBusy = false.obs;
    final candidates = <String>[].obs;
    final imageNote = RxnString(
      imageUrl.value.isNotEmpty ? 'Product photo ready!' : null,
    );
    final unit = (customUnits.contains(defaultUnit) ? defaultUnit : customUnits.first).obs;
    final saving = false.obs;
    final formErr = RxnString();
    final packText = packCtrl.text.obs;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Obx(() {
        final curImg = imageUrl.value;
        final isImgBusy = imageBusy.value;
        final isLookupBusy = lookupBusy.value;
        final curNote = imageNote.value;
        final curUnit = unit.value;
        final isSaving = saving.value;
        final curErr = formErr.value;
        final curPack = packText.value;

        Future<void> runAutoFindImage() async {
          final bc = barcodeCtrl.text.trim();
          final nm = nameCtrl.text.trim();
          if (bc.isEmpty && nm.isEmpty) {
            imageNote.value = 'Enter product name or barcode first.';
            return;
          }
          imageBusy.value = true;
          imageNote.value = 'Finding original product photo...';
          final res = await posApi.searchProductImageWithCandidates(
            session,
            barcode: bc,
            query: nm,
          );
          imageBusy.value = false;
          candidates.assignAll(res.candidates);
          if (res.imageUrl != null) {
            imageUrl.value = res.imageUrl!;
            imageUrlCtrl.text = res.imageUrl!;
            imageNote.value = 'Original product image found & cached!';
          } else {
            imageNote.value = nm.isEmpty
                ? 'Enter Product Name above to auto-fetch photo, or Choose File / URL.'
                : 'Not found automatically — Choose File, Camera, or paste URL.';
          }
        }

        Future<void> runBarcodeLookup(String rawCode) async {
          final clean = rawCode.trim();
          if (clean.isEmpty) return;
          lookupBusy.value = true;
          formErr.value = null;
          imageNote.value = 'Looking up barcode & product photo...';
          try {
            final res = await posApi.lookupBarcode(
              session,
              clean,
            );
            if (!ctx.mounted) return;
            if (res.inStoreProduct != null) {
              Navigator.pop(ctx);
              showAdjustStockSheet(context, res.inStoreProduct!);
              return;
            }
            final sug = res.suggestion;
            lookupBusy.value = false;
            if (sug != null) {
              final sName = (sug['name'] ?? '').toString().trim();
              final sCat = (sug['category'] ?? '').toString().trim();
              final sPack = (sug['packSize'] ?? '').toString().trim();
              final sUnit = (sug['unit'] ?? '').toString().trim();
              final sImg = (sug['imageUrl'] ?? '').toString().trim();
              final sMrp = sug['mrp'] != null ? sug['mrp'].toString() : '';
              if (sName.isNotEmpty) nameCtrl.text = sName;
              if (sCat.isNotEmpty) categoryCtrl.text = sCat;
              if (sPack.isNotEmpty) {
                packCtrl.text = sPack;
                packText.value = sPack;
              }
              if (sUnit.isNotEmpty && customUnits.contains(sUnit)) unit.value = sUnit;
              if (sMrp.isNotEmpty) {
                mrpCtrl.text = sMrp;
                if (priceCtrl.text.trim().isEmpty) {
                  priceCtrl.text = sMrp;
                }
              }
              if (sImg.isNotEmpty) {
                imageUrl.value = sImg;
                imageUrlCtrl.text = sImg;
                imageNote.value = 'Auto-filled "${sName.isNotEmpty ? sName : clean}" + photo!';
              } else {
                imageNote.value = sName.isNotEmpty
                    ? 'Auto-filled "$sName" (photo optional).'
                    : 'Barcode scanned — enter product details (photo optional).';
              }
            } else {
              imageNote.value = 'Barcode $clean scanned — enter product details (photo optional).';
            }
          } on PosApiException catch (e) {
            lookupBusy.value = false;
            imageNote.value = e.message;
          } catch (_) {
            lookupBusy.value = false;
            imageNote.value = 'Lookup failed; enter details manually.';
          }
        }

        Future<void> pickImage(ImageSource source) async {
          final picked = await ImagePicker().pickImage(
            source: source,
            imageQuality: 82,
          );
          if (picked == null || !ctx.mounted) return;
          imageBusy.value = true;
          imageNote.value = 'Uploading image...';
          try {
            final uploaded = await posApi.uploadProductImageFile(
              session,
              picked.path,
              barcode: barcodeCtrl.text.trim(),
              name: nameCtrl.text.trim(),
            );
            imageUrl.value = uploaded;
            imageUrlCtrl.text = uploaded;
            imageNote.value = 'Photo uploaded & ready to save!';
          } on PosApiException catch (e) {
            imageNote.value = e.message;
          } finally {
            imageBusy.value = false;
          }
        }

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              16,
              18,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Add ${preset.itemLabel}',
                              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              preset.panelTitle,
                              style: const TextStyle(fontSize: 11, color: PosTheme.primary, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const AppIcon(HugeIcons.strokeRoundedCancel01),
                      ),
                    ],
                  ),
                  if (suggestion != null)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'Auto-filled from barcode catalog — verify MRP & Selling Price',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: PosTheme.emerald,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  if (!preset.isHospitality) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: barcodeCtrl,
                          autofocus: initialBarcode.trim().isEmpty,
                          textInputAction: TextInputAction.search,
                          onSubmitted: runBarcodeLookup,
                          decoration: InputDecoration(
                            labelText: 'Barcode (EAN-13 / Code128)',
                            isDense: true,
                            border: const OutlineInputBorder(),
                            suffixIcon: isLookupBusy
                                ? const Padding(
                                    padding: EdgeInsets.all(10),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : IconButton(
                                    tooltip: 'Lookup barcode',
                                    icon: const AppIcon(
                                      HugeIcons.strokeRoundedSearchList01,
                                    ),
                                    onPressed: () =>
                                        runBarcodeLookup(barcodeCtrl.text),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                        ),
                        onPressed: () {
                          barcodeCtrl.text =
                              StockExportService.generateEan13Barcode('890');
                        },
                        icon: const AppIcon(HugeIcons.strokeRoundedSparkles, size: 16),
                        label: const Text('Generate'),
                      ),
                    ],
                  ),
                  ],
                  const SizedBox(height: 10),
                  // Auto-Fetched / Manual Product Image Card
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: PosTheme.bg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: PosTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            ProductThumbnail(
                              serverUrl: session.serverUrl,
                              imageUrl: curImg,
                              size: 56,
                              borderRadius: 12,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Product Photo (Optional)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: isImgBusy
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : const AppIcon(
                                                HugeIcons.strokeRoundedSparkles,
                                                size: 15,
                                              ),
                                        label: const Text(
                                          'Auto Find',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: isImgBusy
                                            ? null
                                            : runAutoFindImage,
                                      ),
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const AppIcon(
                                          HugeIcons.strokeRoundedImage01,
                                          size: 15,
                                        ),
                                        label: const Text(
                                          'Choose File',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: isImgBusy
                                            ? null
                                            : () => pickImage(
                                                ImageSource.gallery,
                                              ),
                                      ),
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const AppIcon(
                                          HugeIcons.strokeRoundedCamera01,
                                          size: 15,
                                        ),
                                        label: const Text(
                                          'Camera',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: isImgBusy
                                            ? null
                                            : () =>
                                                pickImage(ImageSource.camera),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: imageUrlCtrl,
                                onChanged: (v) => imageUrl.value = v.trim(),
                                decoration: const InputDecoration(
                                  labelText: 'Or Paste Image URL (https://...)',
                                  isDense: true,
                                  fillColor: Colors.white,
                                  filled: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            if (curImg.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Clear Image',
                                onPressed: () {
                                  imageUrl.value = '';
                                  imageUrlCtrl.clear();
                                  imageNote.value = null;
                                },
                                icon: const AppIcon(
                                  HugeIcons.strokeRoundedCancel01,
                                  color: PosTheme.danger,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (candidates.length > 1) ...[
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 46,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: candidates.length.clamp(0, 5),
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (_, idx) {
                                final cand = candidates[idx];
                                final selected = curImg == cand;
                                return InkWell(
                                  onTap: isImgBusy
                                      ? null
                                      : () async {
                                          imageBusy.value = true;
                                          imageUrl.value = cand;
                                          imageUrlCtrl.text = cand;
                                          imageNote.value = 'Caching selected photo...';
                                          try {
                                            final saved = await posApi
                                                .applyProductImageUrl(
                                                  session,
                                                  cand,
                                                  barcode: barcodeCtrl.text.trim(),
                                                );
                                            imageUrl.value = saved;
                                            imageUrlCtrl.text = saved;
                                            imageNote.value =
                                                'Selected original photo ready!';
                                          } catch (_) {
                                            imageNote.value =
                                                'Selected URL preview.';
                                          } finally {
                                            imageBusy.value = false;
                                          }
                                        },
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: selected
                                            ? PosTheme.primary
                                            : PosTheme.border,
                                        width: selected ? 2 : 1,
                                      ),
                                    ),
                                    child: ProductThumbnail(
                                      serverUrl: session.serverUrl,
                                      imageUrl: cand,
                                      size: 38,
                                      borderRadius: 7,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        if (curNote != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            curNote,
                            style: const TextStyle(
                              fontSize: 11,
                              color: PosTheme.emerald,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: preset.isHospitality
                          ? 'Dish / Thali / Drink Name *'
                          : 'Product Name * (Auto-finds photo as you type)',
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Category Quick Presets for this business vertical
                  SizedBox(
                    height: 32,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: preset.categories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (_, idx) {
                        final cat = preset.categories[idx];
                        return ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(cat, style: const TextStyle(fontSize: 11)),
                          onPressed: () => categoryCtrl.text = cat,
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (preset.isHospitality) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: PosTheme.amberSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: PosTheme.amber.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Fixed-Price Thali / Portion Preset',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: PosTheme.ink),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: preset.variantPresets.map((vp) {
                              final selected = curPack.trim() == vp;
                              return ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(vp, style: const TextStyle(fontSize: 11)),
                                selected: selected,
                                onSelected: (_) {
                                  packCtrl.text = vp;
                                  packText.value = vp;
                                  if (vp.contains('Thali')) unit.value = 'thali';
                                  if (vp.contains('Combo')) unit.value = 'combo';
                                  if (vp.contains('Cup')) unit.value = 'cup';
                                  if (vp.contains('Plate')) unit.value = 'plate';
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: categoryCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: packCtrl,
                          onChanged: (v) => packText.value = v,
                          decoration: InputDecoration(
                            labelText: preset.isHospitality
                                ? 'Thali Contents / Portion'
                                : preset.isCloth
                                ? 'Style / Fit'
                                : 'Pack / Weight / Spec',
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (preset.isCloth) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: sizeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Garment Size (S/M/L/XL)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: colorCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Color',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: mrpCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'MRP ₹',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: priceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: preset.isHospitality
                                ? 'Menu / Fixed Thali Price ₹ *'
                                : 'Selling Price ₹ *',
                            isDense: true,
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (!preset.isHospitality) ...[
                        Expanded(
                          child: TextField(
                            controller: stockCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Opening Stock Qty',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: customUnits.contains(curUnit) ? curUnit : customUnits.first,
                          decoration: const InputDecoration(
                            labelText: 'Billing Unit',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: customUnits
                              .map(
                                (u) => DropdownMenuItem(value: u, child: Text(u)),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) unit.value = v;
                          },
                        ),
                      ),
                    ],
                  ),
                  if (!preset.isHospitality) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: lowStockCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Low Stock Alert At',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (feat.hasExpiryBatch) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: expiryCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Expiry (YYYY-MM-DD)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                  if (curErr != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      curErr,
                      style: const TextStyle(color: PosTheme.danger, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.emerald,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: isSaving
                        ? null
                        : () async {
                            final name = nameCtrl.text.trim();
                            final price =
                                double.tryParse(priceCtrl.text.trim()) ?? 0;
                            if (name.isEmpty || price <= 0) {
                              formErr.value =
                                  'Product name and valid selling price required.';
                              return;
                            }
                            saving.value = true;
                            formErr.value = null;
                            try {
                              final created = await posApi.createProduct(
                                session,
                                {
                                  'name': name,
                                  'barcode': barcodeCtrl.text.trim(),
                                  'category': categoryCtrl.text.trim(),
                                  'packSize': packCtrl.text.trim(),
                                  if (preset.isCloth && sizeCtrl.text.trim().isNotEmpty)
                                    'size': sizeCtrl.text.trim(),
                                  if (preset.isCloth && colorCtrl.text.trim().isNotEmpty)
                                    'color': colorCtrl.text.trim(),
                                  'unit': curUnit,
                                  'lowStockAt':
                                      double.tryParse(lowStockCtrl.text.trim()) ?? 5,
                                  if (feat.hasExpiryBatch && expiryCtrl.text.trim().isNotEmpty)
                                    'expiryDate': expiryCtrl.text.trim(),
                                  if (curImg.trim().isNotEmpty)
                                    'imageUrl': curImg.trim(),
                                  'mrp':
                                      double.tryParse(mrpCtrl.text.trim()) ??
                                      price,
                                  'sellingPrice': price,
                                  'stockQty':
                                      double.tryParse(stockCtrl.text.trim()) ??
                                      0,
                                },
                              );
                              if (ctx.mounted) Navigator.pop(ctx);
                              showMsg('Added ${created.name} to store stock!');
                              load();
                            } on PosApiException catch (e) {
                              formErr.value = e.message;
                            } finally {
                              saving.value = false;
                            }
                          },
                    child: Text(
                      isSaving ? 'Saving...' : 'Save New Product',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  void openExportStockSheetModal(BuildContext context) {
    final fullList =
        (posApi.offlineSync.snapshot?.products.length ?? 0) >
                products.length &&
            searchCtrl.text.trim().isEmpty &&
            stockStatus == 'ALL'
        ? posApi.offlineSync.snapshot!.products
        : products;
    if (fullList.isEmpty) {
      showMsg('No stock items to export yet.', isError: true);
      return;
    }

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Export Stock Sheet (${fullList.length} Items)',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Works 100% offline from your synced stock catalog',
                style: TextStyle(fontSize: 12, color: PosTheme.muted),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: PosTheme.emerald,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await StockExportService.printOrShareStockPdf(
                    store: session.store,
                    products: fullList,
                    shareOnly: true,
                  );
                },
                icon: const AppIcon(HugeIcons.strokeRoundedPdf01),
                label: const Text(
                  'Download / Share PDF Stock Sheet',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await StockExportService.printOrShareStockPdf(
                    store: session.store,
                    products: fullList,
                    shareOnly: false,
                  );
                },
                icon: const AppIcon(HugeIcons.strokeRoundedPrinter),
                label: const Text(
                  'Print Stock Valuation Sheet',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final savedPath =
                      await StockExportService.exportCsvToDeviceAndClipboard(
                    session.store,
                    fullList,
                  );
                  showMsg(
                    savedPath != null
                        ? 'CSV Excel Sheet saved ($savedPath) & copied to clipboard ✓'
                        : 'CSV Excel Stock Sheet copied to clipboard ✓',
                  );
                },
                icon: const AppIcon(HugeIcons.strokeRoundedTable),
                label: const Text(
                  'Save & Copy Excel / CSV Sheet',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void showMsg(String msg, {bool isError = false}) {
    if (isClosed) return;
    AppToast.error(msg);
  }
}

class StockManagerScreen extends StatelessWidget {
  const StockManagerScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<StockManagerScreenController>(
      global: false,
      init: StockManagerScreenController(posApi: posApi, session: session),
      builder: (c) => _buildContent(context, c),
    );
  }

  Widget _buildContent(BuildContext context, StockManagerScreenController c) {
    final preset = VerticalCategoryPreset.forStore(session.store);
    final isHosp = preset.isHospitality;
    final hospCats = [
      'ALL',
      ...{
        ...preset.categories,
        for (final p in c.products)
          if (p.category.trim().isNotEmpty) p.category.trim(),
      },
    ];
    final visibleProducts = isHosp && c.categoryFilter != 'ALL'
        ? c.products.where((p) => p.category.trim() == c.categoryFilter).toList()
        : c.products;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.primary,
        foregroundColor: Colors.white,
        onPressed: () => c.showAddProductSheet(context),
        icon: const AppIcon(HugeIcons.strokeRoundedAdd01),
        label: Text(isHosp ? 'Add Dish / Thali' : 'Add Product'),
      ),
      body: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: c.searchCtrl,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) {
                          c.debounce?.cancel();
                          c.debounce = Timer(
                            const Duration(milliseconds: 300),
                            c.load,
                          );
                        },
                        onSubmitted: (val) async {
                          final clean = val.trim();
                          if (!isHosp && clean.length >= 6 && RegExp(r'\d').hasMatch(clean)) {
                            try {
                              final res = await posApi.lookupBarcode(
                                session,
                                clean,
                              );
                              if (!context.mounted) return;
                              if (res.inStoreProduct != null) {
                                c.showAdjustStockSheet(context, res.inStoreProduct!);
                                return;
                              }
                              c.showAddProductSheet(
                                context,
                                initialBarcode: clean,
                                suggestion: res.suggestion,
                              );
                            } catch (_) {
                              c.load();
                            }
                          } else {
                            c.load();
                          }
                        },
                        decoration: InputDecoration(
                          hintText: isHosp
                              ? 'Search dish, Fixed Thali, category...'
                              : 'Search stock item or barcode...',
                          prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 20),
                          isDense: true,
                          filled: true,
                          fillColor: PosTheme.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: PosTheme.border),
                          ),
                        ),
                      ),
                    ),
                    if (isHosp) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.ink,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TodayMenuScreen(
                              posApi: posApi,
                              session: session,
                            ),
                          ),
                        ),
                        icon: const AppIcon(HugeIcons.strokeRoundedQrCode, size: 18),
                        label: const Text("Today's QR", style: TextStyle(fontSize: 12)),
                      ),
                    ],
                    if (!isHosp) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.ink,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () => c.scanInStock(context),
                        icon: const AppIcon(HugeIcons.strokeRoundedQrCodeScan, size: 18),
                        label: const Text('Scan'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (isHosp) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => c.showQuickStarterMenuSheet(context),
                          icon: const AppIcon(HugeIcons.strokeRoundedZap, size: 15, color: PosTheme.amber),
                          label: const Text('Starter Menu', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => c.openExportStockSheetModal(context),
                          icon: const AppIcon(HugeIcons.strokeRoundedDownload01, size: 15, color: PosTheme.emerald),
                          label: const Text('Export Menu', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  PosFilterBar<String>(
                    pickerLabel: 'Select menu category',
                    height: 34,
                    selected: c.categoryFilter,
                    options: hospCats
                        .map((cat) => PosFilterOption<String>(
                              value: cat,
                              label: cat == 'ALL' ? 'All Menu' : cat,
                              count: cat == 'ALL'
                                  ? c.products.length
                                  : c.products.where((p) => p.category.trim() == cat).length,
                            ))
                        .toList(),
                    onSelected: (cat) {
                      c.categoryFilter = cat;
                      c.update();
                    },
                  ),
                ] else ...[
                  PosFilterBar<String>(
                    height: 34,
                    selected: c.stockStatus,
                    options: [
                      PosFilterOption(value: 'ALL', label: 'All Stock', count: c.totalUnits),
                      PosFilterOption(value: 'LOW_STOCK', label: 'Low', count: c.lowCount, dotColor: PosTheme.amber),
                      PosFilterOption(value: 'OUT_OF_STOCK', label: 'Out', count: c.outCount, dotColor: PosTheme.danger),
                    ],
                    onSelected: (v) {
                      c.stockStatus = v;
                      c.update();
                      c.load();
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => c.openExportStockSheetModal(context),
                          icon: const AppIcon(HugeIcons.strokeRoundedDownload01, size: 15, color: PosTheme.emerald),
                          label: const Text('Export Sheet', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => BarcodeLabelSheet.show(context, store: session.store),
                          icon: const AppIcon(HugeIcons.strokeRoundedQrCode, size: 15, color: PosTheme.ink),
                          label: const Text('Make Barcode', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: c.load,
              child: c.loading
                  ? const Center(
                      child: CircularProgressIndicator(color: PosTheme.primary),
                    )
                  : c.error != null
                  ? Center(child: Text(c.error!))
                  : visibleProducts.isEmpty && isHosp
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const AppIcon(HugeIcons.strokeRoundedRestaurant01, size: 40, color: PosTheme.amber),
                            const SizedBox(height: 10),
                            const Text(
                              'Abhi is category me koi dish nahi hai',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Single Dish (Chapati, Dal, Chai), Half-Full ya Fixed Thali add karein, ya 1-Tap Starter Menu use karein.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12, color: PosTheme.muted),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(backgroundColor: PosTheme.amber),
                                  onPressed: () => c.showQuickStarterMenuSheet(context),
                                  icon: const AppIcon(HugeIcons.strokeRoundedZap, size: 18),
                                  label: const Text('1-Tap Starter Menu'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => c.showHospitalityMenuSheet(context),
                                  icon: const AppIcon(HugeIcons.strokeRoundedAdd01, size: 18),
                                  label: const Text('Add Dish / Thali'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 84),
                      itemCount: visibleProducts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final p = visibleProducts[idx];
                        return Container(
                          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Row(
                            children: [
                              InkWell(
                                onTap: () => c.showPhotoPickerDialog(context, p),
                                borderRadius: BorderRadius.circular(10),
                                child: ProductThumbnail(
                                  serverUrl: session.serverUrl,
                                  imageUrl: p.imageUrl,
                                  size: 46,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isHosp
                                          ? '${p.category}${p.packSize?.isNotEmpty == true ? "  •  ${p.packSize}" : ""}'
                                          : '${p.barcode}  •  ${formatInr(p.sellingPrice)}  •  ${p.category}',
                                      style: const TextStyle(
                                        color: PosTheme.muted,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isHosp)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          formatInr(p.sellingPrice),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w900,
                                            fontSize: 15,
                                            color: PosTheme.emerald,
                                          ),
                                        ),
                                        Text(
                                          'per ${p.unit}',
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    IconButton(
                                      tooltip: 'Edit Rate / Dish',
                                      visualDensity: VisualDensity.compact,
                                      icon: const AppIcon(HugeIcons.strokeRoundedEdit02, size: 19, color: PosTheme.ink),
                                      onPressed: () => c.showHospitalityMenuSheet(context, editing: p),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete Dish',
                                      visualDensity: VisualDensity.compact,
                                      icon: const AppIcon(HugeIcons.strokeRoundedDelete02, size: 19, color: PosTheme.danger),
                                      onPressed: () async {
                                        final yes = await showDialog<bool>(
                                          context: context,
                                          builder: (dCtx) => AlertDialog(
                                            title: const Text('Remove Dish?'),
                                            content: Text('Delete "${p.name}" from menu?'),
                                            actions: [
                                              TextButton(onPressed: () => Navigator.pop(dCtx, false), child: const Text('Cancel')),
                                              FilledButton(
                                                style: FilledButton.styleFrom(backgroundColor: PosTheme.danger),
                                                onPressed: () => Navigator.pop(dCtx, true),
                                                child: const Text('Delete'),
                                              ),
                                            ],
                                          ),
                                        );
                                        if (yes != true) return;
                                        try {
                                          await posApi.deleteProduct(session, p.id);
                                          c.showMsg('Removed ${p.name}');
                                          c.load();
                                        } on PosApiException catch (e) {
                                          c.showMsg(e.message, isError: true);
                                        }
                                      },
                                    ),
                                  ],
                                )
                              else
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${formatQtyClean(p.stockQty)} ${p.unit}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 13.5,
                                        color: p.isOutOfStock
                                            ? PosTheme.danger
                                            : p.isLowStock
                                            ? PosTheme.amber
                                            : PosTheme.emerald,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(
                                            minWidth: 32,
                                            minHeight: 32,
                                          ),
                                          tooltip: 'Print Barcode Label',
                                          onPressed: () => BarcodeLabelSheet.show(
                                            context,
                                            store: session.store,
                                            product: p,
                                          ),
                                          icon: const AppIcon(
                                            HugeIcons.strokeRoundedQrCode,
                                            size: 20,
                                            color: PosTheme.ink,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity: VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                            ),
                                          ),
                                          onPressed: () =>
                                              c.showAdjustStockSheet(context, p),
                                          child: const Text(
                                            '+ / − Stock',
                                            style: TextStyle(fontSize: 11.5),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}