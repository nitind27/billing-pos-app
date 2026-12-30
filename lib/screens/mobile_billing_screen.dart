import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/voice_billing_parser.dart';
import '../theme/pos_theme.dart';
import '../widgets/barcode_scan_modal.dart';
import '../widgets/pos_form_sheet.dart';
import '../widgets/product_thumbnail.dart';
import 'receipt_sheet.dart';
import 'return_exchange_screen.dart';
import '../utils/app_toast.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_filter_bar.dart';

class MobileBillingScreenController extends GetxController {
  MobileBillingScreenController({
    required this.posApi,
    required this.session,
    required this.onOpenPcScanner,
    this.voiceTrigger,
  });

  final PosApi posApi;
  final UserSession session;
  final VoidCallback onOpenPcScanner;
  final ValueNotifier<int>? voiceTrigger;

  BuildContext? hostContext;
  final searchController = TextEditingController();
  Timer? _debounce;

  List<PosProduct> products = [];
  List<String> categories = ['ALL'];
  String selectedCategory = 'ALL';
  bool loading = true;
  bool listView = false;
  String? error;

  final SpeechToText speech = SpeechToText();
  bool speechReady = false;
  String? cartNotice;
  Timer? _noticeTimer;
  String? voiceCustomerName;
  String? voiceCustomerPhone;
  String? voicePaymentMode;
  String? voiceDiscountType;
  double? voiceDiscountValue;

  final List<CartLine> cart = [];
  final List<HeldBill> heldBills = [];

  @override
  void onInit() {
    super.onInit();
    posApi.offlineSync.addListener(_syncProductsFromCache);
    voiceTrigger?.addListener(_onVoiceTriggered);
    _syncProductsFromCache();
    _initSpeechWarmup();
    loadProducts();
  }

  Future<void> _initSpeechWarmup() async {
    try {
      speechReady = await speech.initialize();
    } catch (_) {
      speechReady = false;
    }
  }

  void _onVoiceTriggered() {
    final ctx = hostContext;
    if (isClosed || ctx == null || !ctx.mounted) return;
    openVoiceBillingSheet(ctx);
  }

  void _syncProductsFromCache() {
    final cached = posApi.offlineSync.snapshot?.products;
    if (cached == null || cached.isEmpty || isClosed) return;
    final map = {for (final p in cached) p.id: p};
    if (products.isEmpty) {
      products = cached;
      categories = {'ALL', ...cached.map((p) => p.category).where((c) => c.isNotEmpty)}.toList();
      loading = false;
    } else {
      products = products.map((p) => map[p.id] ?? p).toList();
    }
    if (!isClosed) update();
  }

  @override
  void onClose() {
    posApi.offlineSync.removeListener(_syncProductsFromCache);
    voiceTrigger?.removeListener(_onVoiceTriggered);
    _debounce?.cancel();
    _noticeTimer?.cancel();
    searchController.dispose();
    super.onClose();
  }

  void _setCartNotice(String msg) {
    if (isClosed) return;
    _noticeTimer?.cancel();
    cartNotice = msg;
    update();
    _noticeTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!isClosed) {
        cartNotice = null;
        update();
      }
    });
  }

  Future<void> loadProducts() async {
    if (products.isEmpty) loading = true;
    error = null;
    if (!isClosed) update();
    try {
      final res = await posApi.fetchProducts(
        session,
        q: searchController.text,
        category: selectedCategory,
        limit: 100,
      );
      if (isClosed) return;
      products = res.products;
      final cats = {'ALL', ...res.categories};
      categories = cats.toList();
      update();
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        error = 'Failed to load catalog.';
        update();
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  void onSearchChanged(String _) {
    update();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), loadProducts);
  }

  static bool isWeightUnit(String unit) {
    final u = unit.trim().toLowerCase();
    return const {'kg', 'g', 'gm', 'ltr', 'ml', 'ft', 'mtr'}.contains(u);
  }

  List<PosProduct> get searchSuggestions {
    final q = searchController.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final pool = <PosProduct>[...products];
    final seen = {for (final p in pool) p.id};
    for (final cp in posApi.offlineSync.snapshot?.products ?? const <PosProduct>[]) {
      if (seen.add(cp.id)) pool.add(cp);
    }
    return pool
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              p.barcode.toLowerCase().contains(q) ||
              p.sku.toLowerCase().contains(q) ||
              (p.brand ?? '').toLowerCase().contains(q),
        )
        .take(5)
        .toList();
  }

  Future<void> lookupSubmittedBarcode(String rawCode) async {
    final code = rawCode.trim();
    if (code.isEmpty) return;
    final clean = code.toLowerCase();
    for (final p in products) {
      if (p.barcode.toLowerCase() == clean || p.sku.toLowerCase() == clean) {
        if (addToCart(p, 1)) {
          searchController.clear();
          showMsg('Added ${p.name} to bill');
          loadProducts();
        }
        return;
      }
    }
    try {
      final res = await posApi.lookupBarcode(session, code);
      if (isClosed) return;
      if (res.inStoreProduct != null && addToCart(res.inStoreProduct!, 1)) {
        searchController.clear();
        showMsg('Added ${res.inStoreProduct!.name} to bill');
        loadProducts();
      }
    } catch (_) {}
  }

  Future<void> openWeightPriceSheet(BuildContext context, PosProduct product) async {
    final unitLower = product.unit.trim().toLowerCase();
    final isKgOrLtr = unitLower == 'kg' || unitLower == 'ltr';
    final mode = (isKgOrLtr ? 'RUPEES' : 'QTY').obs;
    final rupeesCtrl = TextEditingController(text: '20');
    final gramsCtrl = TextEditingController(text: '250');
    final qtyCtrl = TextEditingController(text: '1');
    final rateCtrl = TextEditingController(
      text: product.sellingPrice.toStringAsFixed(product.sellingPrice % 1 == 0 ? 0 : 2),
    );
    final rupeesText = '20'.obs;
    final gramsText = '250'.obs;
    final qtyText = '1'.obs;
    final rateText = rateCtrl.text.obs;

    final ok = await PosFormSheet.show<bool>(
      context,
      title: product.name,
      subtitle: 'Stock: ${formatQtyClean(product.stockQty)} ${product.unit} • Std ${formatInr(product.sellingPrice)}/${product.unit}',
      icon: HugeIcons.strokeRoundedWeightScale01,
      bodyBuilder: (ctx, _) => Obx(() {
        final curMode = mode.value;
        final rate = (double.tryParse(rateText.value.trim()) ?? product.sellingPrice)
            .clamp(0.5, 999999.0);
        final rs = double.tryParse(rupeesText.value.trim()) ?? 0;
        final gm = double.tryParse(gramsText.value.trim()) ?? 0;
        final qDirect = double.tryParse(qtyText.value.trim()) ?? 0;

        final calcQty = curMode == 'RUPEES'
            ? double.parse((rs / rate).toStringAsFixed(3))
            : curMode == 'GRAMS'
            ? double.parse((isKgOrLtr ? gm / 1000 : gm).toStringAsFixed(3))
            : double.parse(qDirect.toStringAsFixed(3));
        final calcUnitPrice = (curMode == 'RUPEES' && calcQty > 0)
            ? double.parse((rs / calcQty).toStringAsFixed(2))
            : rate;
        final totalDisplay = curMode == 'RUPEES' ? rs : (calcQty * rate);
        final gramsEq = isKgOrLtr ? (calcQty * 1000).round() : calcQty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<String>(
              segments: [
                const ButtonSegment(value: 'RUPEES', label: Text('By ₹ Amt')),
                ButtonSegment(value: 'GRAMS', label: Text(isKgOrLtr ? 'By Grams' : 'Units')),
                const ButtonSegment(value: 'QTY', label: Text('Qty & Rate')),
              ],
              selected: {curMode},
              onSelectionChanged: (s) => mode.value = s.first,
            ),
            const SizedBox(height: 12),
            if (curMode == 'RUPEES') ...[
              TextField(
                controller: rupeesCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) => rupeesText.value = v,
                decoration: const InputDecoration(
                  labelText: 'Customer Rupees Amount (₹)',
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [10, 20, 30, 50, 100, 200].map((amt) {
                  return ActionChip(
                    label: Text('₹$amt', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    onPressed: () {
                      rupeesCtrl.text = '$amt';
                      rupeesText.value = '$amt';
                    },
                  );
                }).toList(),
              ),
            ] else if (curMode == 'GRAMS') ...[
              TextField(
                controller: gramsCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) => gramsText.value = v,
                decoration: InputDecoration(
                  labelText: unitLower == 'ltr' ? 'Millilitres (ml)' : 'Exact Grams (g)',
                ),
              ),
              if (isKgOrLtr) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [50, 100, 250, 500, 750, 1000].map((g) {
                    return ActionChip(
                      label: Text(
                        g >= 1000 ? '1${product.unit}' : '$g${unitLower == 'ltr' ? 'ml' : 'g'}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      onPressed: () {
                        gramsCtrl.text = '$g';
                        gramsText.value = '$g';
                      },
                    );
                  }).toList(),
                ),
              ],
            ] else ...[
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (v) => qtyText.value = v,
                decoration: InputDecoration(labelText: 'Quantity (${product.unit})'),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: rateCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) => rateText.value = v,
              decoration: InputDecoration(labelText: 'Manual Rate Override (₹/${product.unit})'),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: PosTheme.emeraldSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: PosTheme.primarySoft),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Deduct: ${formatQtyClean(calcQty)} ${product.unit}${isKgOrLtr ? ' ($gramsEq${unitLower == 'ltr' ? 'ml' : 'g'})' : ''}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: PosTheme.primaryDark),
                  ),
                  Text(
                    formatInr(totalDisplay),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: PosTheme.emerald),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
              onPressed: calcQty > 0
                  ? () {
                      final added = addToCart(product, calcQty, calcUnitPrice);
                      if (added) Navigator.pop(ctx, true);
                    }
                  : null,
              icon: const AppIcon(HugeIcons.strokeRoundedShoppingCartAdd01, size: 18),
              label: const Text('Add to Bill'),
            ),
          ],
        );
      }),
    );
    if (ok == true && !isClosed) {
      showMsg('Added ${product.name} to bill');
    }
  }

  double cartQtyFor(String productId) {
    for (final line in cart) {
      if (line.product.id == productId) return line.qty;
    }
    return 0;
  }

  bool addToCart(PosProduct product, [double qty = 1, double? customPrice]) {
    final isSvc = isServiceUnitFlutter(product.unit);
    if (!isSvc && product.stockQty <= 0) {
      showMsg('${product.name} is out of stock.', isError: true);
      return false;
    }
    final cleanStep = double.parse(qty.toStringAsFixed(3));
    final existingIdx = cart.indexWhere((l) => l.product.id == product.id);
    if (existingIdx >= 0) {
      final existing = cart[existingIdx];
      final nextQty = double.parse((existing.qty + cleanStep).toStringAsFixed(3));
      if (!isSvc && nextQty > product.stockQty) {
        HapticFeedback.vibrate();
        showMsg(
          'Only ${formatQtyClean(product.stockQty)} ${product.unit} left in stock.',
          isError: true,
        );
        return false;
      }
      HapticFeedback.selectionClick();
      cart[existingIdx] = existing.copyWith(
        qty: nextQty,
        customPrice: customPrice,
      );
      update();
      return true;
    }
    if (!isSvc && cleanStep > product.stockQty) {
      HapticFeedback.vibrate();
      showMsg(
        'Only ${formatQtyClean(product.stockQty)} ${product.unit} left in stock.',
        isError: true,
      );
      return false;
    }
    HapticFeedback.selectionClick();
    cart.add(CartLine(product: product, qty: cleanStep, customPrice: customPrice));
    update();
    return true;
  }

  void setCartQty(String productId, double nextQty) {
    final idx = cart.indexWhere((l) => l.product.id == productId);
    if (idx < 0) return;
    final isSvc = isServiceUnitFlutter(cart[idx].product.unit);
    if (nextQty <= 0) {
      cart.removeAt(idx);
    } else if (!isSvc && nextQty > cart[idx].product.stockQty) {
      showMsg(
        'Max stock available: ${formatQtyClean(cart[idx].product.stockQty)}',
        isError: true,
      );
    } else {
      cart[idx] = cart[idx].copyWith(qty: nextQty);
    }
    update();
  }

  Future<void> scanForBilling(BuildContext context) async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Item for Bill',
      subtitle: 'Add directly to current POS cart',
    );
    if (code == null || isClosed) return;

    final clean = code.toLowerCase();
    for (final p in products) {
      if (p.barcode.toLowerCase() == clean || p.sku.toLowerCase() == clean) {
        if (addToCart(p, 1)) {
          showMsg('Added ${p.name} to bill');
        }
        return;
      }
    }

    try {
      final res = await posApi.lookupBarcode(session, code);
      if (isClosed) return;
      if (res.inStoreProduct != null) {
        if (addToCart(res.inStoreProduct!, 1)) {
          showMsg('Added ${res.inStoreProduct!.name} to bill');
        }
      } else {
        HapticFeedback.vibrate();
        showMsg(
          'Invalid barcode ($code) — Product not found in store. Please add it from Stock first.',
          isError: true,
        );
      }
    } catch (_) {
      if (!isClosed) {
        showMsg('Could not check barcode ($code).', isError: true);
      }
    }
  }

  void holdCurrentBill() {
    if (cart.isEmpty) return;
    heldBills.insert(
      0,
      HeldBill(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        label: 'Hold #${heldBills.length + 1} (${cart.length} items)',
        lines: List.of(cart),
        customerName: 'Walk-in Customer',
        customerPhone: '',
        createdAt: DateTime.now(),
      ),
    );
    cart.clear();
    update();
    showMsg('Bill placed on Hold');
  }

  void showHeldBillsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Held Bills',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              if (heldBills.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: Text('No bills on hold right now.')),
                )
              else
                ...heldBills.map(
                  (h) => ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: PosTheme.amberSoft,
                      child: AppIcon(HugeIcons.strokeRoundedPause, color: PosTheme.amber),
                    ),
                    title: Text(h.label),
                    subtitle: Text(
                      h.lines.map((e) => '${e.product.name} ×${formatQtyClean(e.qty)}').join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: FilledButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        cart
                          ..clear()
                          ..addAll(h.lines);
                        heldBills.removeWhere((b) => b.id == h.id);
                        update();
                      },
                      child: const Text('Resume'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _addLooseItemToCart({
    required String name,
    required double qty,
    required String unit,
    required double unitPrice,
    required double gstRate,
  }) {
    final prod = PosProduct(
      id: 'voice_${DateTime.now().millisecondsSinceEpoch}_${cart.length}',
      storeId: session.storeId ?? '',
      name: name,
      sku: 'LOOSE',
      barcode: 'LOOSE',
      category: 'Loose / Voice',
      unit: unit,
      allowDecimalQty: true,
      costPrice: 0,
      mrp: unitPrice,
      sellingPrice: unitPrice,
      gstRate: gstRate,
      stockQty: 9999,
      lowStockAt: 0,
      isActive: true,
    );
    HapticFeedback.selectionClick();
    cart.add(CartLine(product: prod, qty: qty));
    update();
  }

  ({int added, int updatedGst, List<VoiceAction> unresolved}) _applyVoiceTranscript(
    String transcript, {
    bool showToastOnResult = true,
  }) {
    final parsed = VoiceBillingParser.parse(transcript, products);
    if (parsed.actions.isEmpty) {
      if (showToastOnResult) {
        showMsg('Could not understand items from: "$transcript"', isError: true);
      }
      return (added: 0, updatedGst: 0, unresolved: const <VoiceAction>[]);
    }

    SystemSound.play(SystemSoundType.click);
    HapticFeedback.mediumImpact();
    var added = 0;
    var updatedGst = 0;
    String? lastMatchedName;
    final unresolved = <VoiceAction>[];

    for (final act in parsed.actions) {
      switch (act.type) {
        case VoiceActionType.clearBill:
          cart.clear();
          update();
          break;
        case VoiceActionType.addItem:
          if (act.product != null) {
            if (addToCart(act.product!, act.qty ?? 1)) {
              added++;
              lastMatchedName = act.product!.name;
              if (act.gstRate != null && act.gstRate != act.product!.gstRate) {
                final i = cart.indexWhere((l) => l.product.id == act.product!.id);
                if (i >= 0) {
                  cart[i] = CartLine(
                    product: cart[i].product.copyWith(gstRate: act.gstRate),
                    qty: cart[i].qty,
                    discountPct: cart[i].discountPct,
                  );
                  updatedGst++;
                  update();
                }
              }
            }
          } else {
            // Do NOT auto-add non-catalog product; return for suggestions or "not found"
            unresolved.add(act);
          }
          break;
        case VoiceActionType.setGst:
          final gst = act.gstRate ?? 5;
          final target = (act.itemName ?? lastMatchedName ?? '').trim();
          if (target.isEmpty) {
            for (var i = 0; i < cart.length; i++) {
              final line = cart[i];
              final nextRate = act.isAdditiveGst
                  ? (line.product.gstRate + gst).clamp(0.0, 28.0)
                  : gst;
              cart[i] = CartLine(
                product: line.product.copyWith(gstRate: nextRate),
                qty: line.qty,
                discountPct: line.discountPct,
              );
              updatedGst++;
            }
          } else {
            var idx = cart.indexWhere(
              (l) => VoiceBillingParser.phoneticMatch(l.product.name, target),
            );
            if (idx < 0 && cart.isNotEmpty) idx = cart.length - 1;
            if (idx >= 0) {
              final line = cart[idx];
              final nextRate = act.isAdditiveGst
                  ? (line.product.gstRate + gst).clamp(0.0, 28.0)
                  : gst;
              cart[idx] = CartLine(
                product: line.product.copyWith(gstRate: nextRate),
                qty: line.qty,
                discountPct: line.discountPct,
              );
              updatedGst++;
            }
          }
          update();
          break;
        case VoiceActionType.setPayment:
          voicePaymentMode = act.paymentMode;
          break;
        case VoiceActionType.setCustomer:
          if (act.customerName != null) voiceCustomerName = act.customerName;
          if (act.customerPhone != null) voiceCustomerPhone = act.customerPhone;
          break;
        case VoiceActionType.removeItem:
          final t = (act.itemName ?? '').trim();
          cart.removeWhere((l) => VoiceBillingParser.phoneticMatch(l.product.name, t));
          update();
          break;
        case VoiceActionType.setDiscount:
          voiceDiscountType = act.discountType ?? 'FLAT';
          voiceDiscountValue = act.discountValue ?? 0;
          break;
      }
    }

    if (showToastOnResult) {
      if (added > 0 || updatedGst > 0) {
        _setCartNotice(
          '✓ Added $added item(s)${updatedGst > 0 ? " · GST updated" : ""}',
        );
      } else if (unresolved.isNotEmpty) {
        final missing = unresolved.first.itemName ?? 'Product';
        showMsg(
          unresolved.first.suggestions.isNotEmpty
              ? 'Select a matching product for "$missing"'
              : 'Product "$missing" not found in catalog',
          isError: unresolved.first.suggestions.isEmpty,
        );
      }
    }

    return (added: added, updatedGst: updatedGst, unresolved: unresolved);
  }

  Future<void> openVoiceBillingSheet(BuildContext context) async {
    final textCtrl = TextEditingController();
    final listening = false.obs;
    final spokenText = ''.obs;
    var autoStartTriggered = false;
    var sheetClosed = false;
    var handledFinal = false;

    await PosFormSheet.show<void>(
      context,
      title: 'Direct Voice Billing',
      subtitle: 'Mic starts automatically — speak catalog product, qty & GST %',
      icon: HugeIcons.strokeRoundedMic01,
      accentColor: Colors.white,
      bodyBuilder: (ctx, _) => Obx(() {
        final isListening = listening.value;
        final curText = spokenText.value;
        final preview = curText.trim().isEmpty
            ? const <VoiceAction>[]
            : VoiceBillingParser.parse(curText, products).actions;

        Future<void> finishWithTranscript(String raw) async {
          if (raw.isEmpty || sheetClosed) return;
          final res = _applyVoiceTranscript(raw, showToastOnResult: false);
          if (res.unresolved.isEmpty && (res.added > 0 || res.updatedGst > 0)) {
            sheetClosed = true;
            if (ctx.mounted) Navigator.pop(ctx);
            _setCartNotice(
              '✓ Added ${res.added} item(s)${res.updatedGst > 0 ? " · GST updated" : ""} — keep adding or View & Bill',
            );
          } else if (res.unresolved.isNotEmpty && res.added > 0) {
            _setCartNotice('✓ Added ${res.added} item(s)');
          }
        }

        Future<void> startListening() async {
          if (listening.value || sheetClosed) return;
          handledFinal = false;
          if (!speechReady) {
            speechReady = await speech.initialize(
              onStatus: (st) {
                if ((st == 'done' || st == 'notListening') &&
                    ctx.mounted &&
                    !sheetClosed) {
                  listening.value = false;
                  final txt = textCtrl.text.trim();
                  if (!handledFinal && txt.isNotEmpty) {
                    handledFinal = true;
                    finishWithTranscript(txt);
                  }
                }
              },
              onError: (_) {
                listening.value = false;
              },
            );
          }
          if (!speechReady) {
            listening.value = false;
            return;
          }
          SystemSound.play(SystemSoundType.click);
          HapticFeedback.mediumImpact();
          listening.value = true;
          await speech.listen(
            listenOptions: SpeechListenOptions(partialResults: true),
            onResult: (res) {
              if (!ctx.mounted || sheetClosed) return;
              textCtrl.text = res.recognizedWords;
              spokenText.value = res.recognizedWords;
              if (res.finalResult &&
                  !handledFinal &&
                  res.recognizedWords.trim().isNotEmpty) {
                handledFinal = true;
                listening.value = false;
                finishWithTranscript(res.recognizedWords.trim());
              }
            },
          );
        }

        Future<void> stopListening() async {
          await speech.stop();
          SystemSound.play(SystemSoundType.click);
          listening.value = false;
        }

        if (!autoStartTriggered) {
          autoStartTriggered = true;
          Future.microtask(startListening);
        }

        final exactMatches = preview
            .where((a) => a.type == VoiceActionType.addItem && a.product != null)
            .toList();
        final suggestionActions = preview
            .where((a) =>
                a.type == VoiceActionType.addItem &&
                a.product == null &&
                a.suggestions.isNotEmpty)
            .toList();
        final notFoundActions = preview
            .where((a) =>
                a.type == VoiceActionType.addItem &&
                a.product == null &&
                a.suggestions.isEmpty)
            .toList();

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Live Mic Status Banner (1-tap active listening)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isListening ? const Color(0xFFFFF1F2) : const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isListening
                      ? PosTheme.danger.withValues(alpha: 0.4)
                      : PosTheme.indigo.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  InkWell(
                    onTap: isListening ? stopListening : startListening,
                    borderRadius: BorderRadius.circular(30),
                    child: CircleAvatar(
                      radius: 22,
                      backgroundColor: isListening ? PosTheme.danger : PosTheme.indigo,
                      child: AppIcon(
                        isListening ? HugeIcons.strokeRoundedStop : HugeIcons.strokeRoundedMic01,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isListening
                              ? 'Listening directly... Bolte rahiye'
                              : speechReady
                                  ? 'Tap Mic to speak again'
                                  : 'Speech unavailable — type below',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                            color: isListening ? PosTheme.dangerDark : PosTheme.ink,
                          ),
                        ),
                        const Text(
                          'Auto-adds matched catalog items · Shows suggestions on partial match',
                          style: TextStyle(fontSize: 11, color: PosTheme.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: textCtrl,
              maxLines: 2,
              onChanged: (v) => spokenText.value = v,
              decoration: InputDecoration(
                labelText: 'Spoken / Typed Command',
                hintText: 'e.g. 2 colgate aur colgate me 5% gst add kare',
                suffixIcon: curText.isNotEmpty
                    ? IconButton(
                        icon: const AppIcon(HugeIcons.strokeRoundedCancel01),
                        onPressed: () {
                          textCtrl.clear();
                          spokenText.value = '';
                        },
                      )
                    : null,
              ),
            ),

            // 1. Exact Catalog Matches
            if (exactMatches.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'MATCHED CATALOG ITEMS',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: PosTheme.emerald,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: exactMatches
                    .map(
                      (a) => Chip(
                        backgroundColor: PosTheme.emeraldSoft,
                        side: const BorderSide(color: PosTheme.primarySoft),
                        label: Text(
                          '✓ ${a.product!.name} × ${formatQtyClean(a.qty ?? 1)} (GST ${(a.gstRate ?? a.product!.gstRate).toInt()}%)',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: PosTheme.primaryDark,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],

            // 2. Partial Word Suggestions
            for (final sa in suggestionActions) ...[
              const SizedBox(height: 12),
              Text(
                'SUGGESTIONS FOR "${sa.itemName}"',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: PosTheme.amber,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              ...sa.suggestions.map(
                (sug) => Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: PosTheme.amberSoft,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: PosTheme.amber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      ProductThumbnail(
                        serverUrl: session.serverUrl,
                        imageUrl: sug.imageUrl,
                        size: 36,
                        borderRadius: 8,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sug.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              '${formatInr(sug.sellingPrice)} / ${sug.unit} • Stock: ${formatQtyClean(sug.stockQty)} • GST ${sug.gstRate.toInt()}%',
                              style: const TextStyle(
                                fontSize: 11,
                                color: PosTheme.slate,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        onPressed: sug.stockQty <= 0
                            ? null
                            : () {
                                SystemSound.play(SystemSoundType.click);
                                final qty = sa.qty ?? 1;
                                if (addToCart(sug, qty)) {
                                  if ((sa.gstRate ?? 0) > 0) {
                                    final idx = cart.indexWhere((l) => l.product.id == sug.id);
                                    if (idx >= 0) {
                                      cart[idx] = CartLine(
                                        product: cart[idx].product.copyWith(gstRate: sa.gstRate),
                                        qty: cart[idx].qty,
                                        discountPct: cart[idx].discountPct,
                                      );
                                      update();
                                    }
                                  }
                                  showMsg('Added ${sug.name} to bill');
                                  sheetClosed = true;
                                  Navigator.pop(ctx);
                                }
                              },
                        child: Text(sug.stockQty <= 0 ? 'Out' : '+ Add'),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // 3. Not Found Products Notice
            for (final nf in notFoundActions) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: PosTheme.dangerSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: PosTheme.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const AppIcon(
                      HugeIcons.strokeRoundedSearchRemove,
                      color: PosTheme.dangerDark,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Product "${nf.itemName}" not found in catalog.',
                        style: const TextStyle(
                          color: PosTheme.dangerDark,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        sheetClosed = true;
                        Navigator.pop(ctx);
                        openLooseItemDialog(
                          context,
                          initialName: nf.itemName ?? '',
                          initialQty: nf.qty ?? 1,
                          initialPrice: nf.unitPrice ?? 0,
                          initialGst: nf.gstRate ?? 5,
                        );
                      },
                      child: const Text('+ Loose'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      }),
      footerBuilder: (ctx, _) => Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.indigo),
              onPressed: () {
                final raw = textCtrl.text.trim();
                if (listening.value) speech.stop();
                if (raw.isEmpty) return;
                final res = _applyVoiceTranscript(raw);
                if (res.unresolved.isEmpty && (res.added > 0 || res.updatedGst > 0)) {
                  sheetClosed = true;
                  Navigator.pop(ctx);
                }
              },
              icon: const AppIcon(HugeIcons.strokeRoundedCheckmarkCircle02),
              label: const Text('Apply Voice Command'),
            ),
          ),
        ],
      ),
    );
    sheetClosed = true;
    if (listening.value) {
      await speech.stop();
    }
  }

  Future<void> openLooseItemDialog(
    BuildContext context, {
    String initialName = '',
    double initialQty = 1,
    double initialPrice = 0,
    double initialGst = 5,
  }) async {
    final nameCtrl = TextEditingController(text: initialName);
    final qtyCtrl = TextEditingController(text: formatQtyClean(initialQty));
    final priceCtrl = TextEditingController(
      text: initialPrice > 0 ? initialPrice.toStringAsFixed(0) : '',
    );
    final unit = 'kg'.obs;
    final gst = initialGst.obs;

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Add Loose / Custom Item',
      subtitle: 'Weight or non-barcoded custom entry with GST %',
      icon: HugeIcons.strokeRoundedWeightScale01,
      bodyBuilder: (ctx, _) => Obx(() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Item Name * (e.g. Chaval, Mithai)',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Quantity *'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: unit.value,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: const ['kg', 'gm', 'pcs', 'ltr', 'box', 'pkt', 'dozen']
                      .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                      .toList(),
                  onChanged: (v) => unit.value = v ?? unit.value,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Rate / Unit (₹) *'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<double>(
                  initialValue: const [0.0, 5.0, 12.0, 18.0, 28.0].contains(gst.value) ? gst.value : 5.0,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'GST Slab %'),
                  items: const [0.0, 5.0, 12.0, 18.0, 28.0]
                      .map((r) => DropdownMenuItem(value: r, child: Text('${r.toInt()}% GST')))
                      .toList(),
                  onChanged: (v) => gst.value = v ?? 0,
                ),
              ),
            ],
          ),
        ],
      )),
      footerBuilder: (ctx, _) => Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
              onPressed: () => Navigator.pop(ctx, true),
              icon: const AppIcon(HugeIcons.strokeRoundedShoppingCartAdd01, size: 18),
              label: const Text('Add to Bill'),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    final qty = double.tryParse(qtyCtrl.text.trim()) ?? 1;
    final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
    if (name.isEmpty || qty <= 0) return;
    _addLooseItemToCart(name: name, qty: qty, unit: unit.value, unitPrice: price, gstRate: gst.value);
  }

  void openCheckoutSheet(BuildContext context) {
    if (cart.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CheckoutSheet(
        posApi: posApi,
        session: session,
        initialCart: List.of(cart),
        catalogProducts: products,
        speech: speech,
        initialCustomerName: voiceCustomerName,
        initialCustomerPhone: voiceCustomerPhone,
        initialPaymentMode: voicePaymentMode,
        initialDiscountType: voiceDiscountType,
        initialDiscountValue: voiceDiscountValue,
        onQtyChanged: setCartQty,
        onLinesSynced: (updatedLines) {
          if (isClosed) return;
          cart
            ..clear()
            ..addAll(updatedLines);
          update();
        },
        onCompleted: (invoice) {
          cart.clear();
          voiceCustomerName = null;
          voiceCustomerPhone = null;
          voicePaymentMode = null;
          voiceDiscountType = null;
          voiceDiscountValue = null;
          update();
          if (invoice.id.startsWith('offline_inv_')) {
            showMsg(
              'Offline: Bill #${invoice.invoiceNo} saved & queued for cron sync ✓',
            );
          }
          loadProducts();
          ReceiptSheet.show(
            context,
            invoice: invoice,
            fallbackStore: session.store,
          );
        },
      ),
    );
  }

  void showMsg(String text, {bool isError = false}) {
    if (isClosed) return;
    if (isError) {
      AppToast.error(text, duration: const Duration(milliseconds: 1600));
    } else {
      AppToast.success(text, duration: const Duration(milliseconds: 1400));
    }
  }

  double get cartGross => cart.fold(0, (s, l) => s + l.lineNet);
  int get cartItemCount => cart.length;
}

class MobileBillingScreen extends StatelessWidget {
  const MobileBillingScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.onOpenPcScanner,
    this.voiceTrigger,
  });

  final PosApi posApi;
  final UserSession session;
  final VoidCallback onOpenPcScanner;
  final ValueNotifier<int>? voiceTrigger;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<MobileBillingScreenController>(
      global: false,
      init: MobileBillingScreenController(
        posApi: posApi,
        session: session,
        onOpenPcScanner: onOpenPcScanner,
        voiceTrigger: voiceTrigger,
      ),
      builder: (c) {
        c.hostContext = context;
        return _buildContent(context, c);
      },
    );
  }

  Widget _buildContent(BuildContext context, MobileBillingScreenController c) {
    final isHosp = VerticalCategoryPreset.forStore(session.store).isHospitality;
    return Stack(
      children: [
        Column(
      children: [
        // Compact search + actions
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: c.searchController,
                      onChanged: c.onSearchChanged,
                      textInputAction: TextInputAction.search,
                      onSubmitted: c.lookupSubmittedBarcode,
                      decoration: InputDecoration(
                        hintText: isHosp
                            ? 'Search dish, Fixed Thali, shortcode...'
                            : 'Search item, barcode, SKU...',
                        prefixIcon: const AppIcon(HugeIcons.strokeRoundedSearch01, size: 18),
                        suffixIcon: c.searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const AppIcon(HugeIcons.strokeRoundedCancel01, size: 16),
                                onPressed: () {
                                  c.searchController.clear();
                                  c.loadProducts();
                                },
                              )
                            : null,
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE8EDF3)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: Color(0xFFE8EDF3)),
                        ),
                      ),
                    ),
                  ),
                  if (!isHosp) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Scan Barcode into Cart',
                      child: InkWell(
                        onTap: () => c.scanForBilling(context),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: PosTheme.primary,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const AppIcon(
                            HugeIcons.strokeRoundedQrCodeScan,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 5),
                  Tooltip(
                    message: 'Hold / Resume Bill',
                    child: InkWell(
                      onTap: c.cart.isNotEmpty
                          ? c.holdCurrentBill
                          : () => c.showHeldBillsSheet(context),
                      onLongPress: () => c.showHeldBillsSheet(context),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: c.heldBills.isNotEmpty
                              ? PosTheme.amberSoft
                              : PosTheme.bg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: c.heldBills.isNotEmpty
                                ? PosTheme.amber
                                : PosTheme.border,
                          ),
                        ),
                        child: Badge(
                          isLabelVisible: c.heldBills.isNotEmpty,
                          label: Text('${c.heldBills.length}'),
                          child: AppIcon(
                            c.cart.isNotEmpty
                                ? HugeIcons.strokeRoundedPause
                                : HugeIcons.strokeRoundedClock01,
                            color: PosTheme.ink,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (session.store?.features.enableVoiceBilling ?? true) ...[
                    const SizedBox(width: 5),
                    Tooltip(
                      message: 'Hinglish Voice Billing',
                      child: InkWell(
                        onTap: () => c.openVoiceBillingSheet(context),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: PosTheme.indigo,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const AppIcon(
                            HugeIcons.strokeRoundedMic01,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (session.store?.features.enableReturnExchange ?? true) ...[
                    const SizedBox(width: 5),
                    Tooltip(
                      message: 'Return / Exchange with Scan',
                      child: InkWell(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ReturnExchangeScreen(
                              posApi: posApi,
                              session: session,
                            ),
                          ),
                        ).then((_) {
                          if (!c.isClosed) c.loadProducts();
                        }),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: PosTheme.amberSoft,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: PosTheme.amber),
                          ),
                          child: const AppIcon(
                            HugeIcons.strokeRoundedReturnRequest,
                            color: PosTheme.amber,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (c.searchSuggestions.isNotEmpty) ...[
                const SizedBox(height: 6),
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: c.searchSuggestions.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, idx) {
                      final sg = c.searchSuggestions[idx];
                      final out = !isServiceUnitFlutter(sg.unit) && sg.stockQty <= 0;
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: PosTheme.emeraldSoft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: PosTheme.primarySoft),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: out ? null : () => c.addToCart(sg, 1),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 130),
                                    child: Text(
                                      sg.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  Text(
                                    '${formatInr(sg.sellingPrice)}/${sg.unit} • ${formatQtyClean(sg.stockQty)} left',
                                    style: const TextStyle(fontSize: 10, color: PosTheme.slate),
                                  ),
                                ],
                              ),
                            ),
                            if (!out) ...[
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: () => c.openWeightPriceSheet(context, sg),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: PosTheme.amberSoft,
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(color: PosTheme.amber),
                                  ),
                                  child: const Text(
                                    '₹/g',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: PosTheme.amber),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: PosFilterBar<String>(
                      pickerLabel: 'Select category',
                      height: 34,
                      activeColor: PosTheme.ink,
                      selected: c.selectedCategory,
                      options: c.categories
                          .map((cat) => PosFilterOption<String>(
                                value: cat,
                                label: cat == 'ALL' ? 'All Items' : cat,
                              ))
                          .toList(),
                      onSelected: (cat) {
                        c.selectedCategory = cat;
                        c.update();
                        c.loadProducts();
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: c.listView ? 'Switch to Grid View' : 'Switch to List View',
                    visualDensity: VisualDensity.compact,
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF8FAFC),
                      side: const BorderSide(color: Color(0xFFE8EDF3)),
                    ),
                    icon: AppIcon(c.listView ? HugeIcons.strokeRoundedGridView : HugeIcons.strokeRoundedLeftToRightListBullet),
                    onPressed: () {
                      c.listView = !c.listView;
                      c.update();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),

        // Catalog Grid
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.loadProducts,
            child: c.loading
                ? const Center(
                    child: CircularProgressIndicator(color: PosTheme.primary),
                  )
                : c.error != null
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Column(
                          children: [
                            Text(
                              c.error!,
                              style: const TextStyle(color: PosTheme.primary),
                            ),
                            const SizedBox(height: 8),
                            FilledButton(
                              onPressed: c.loadProducts,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : c.products.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 80),
                      Center(
                        child: Column(
                          children: [
                            const AppIcon(
                              HugeIcons.strokeRoundedPackage,
                              size: 40,
                              color: PosTheme.muted,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'No matching products found',
                              style: TextStyle(
                                color: PosTheme.slate,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (!isHosp) ...[
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: onOpenPcScanner,
                                icon: const AppIcon(HugeIcons.strokeRoundedQrCodeScan),
                                label: const Text('Open Wireless PC Scanner'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  )
                : c.listView
                ? ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                    itemCount: c.products.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final p = c.products[idx];
                      final qtyInCart = c.cartQtyFor(p.id);
                      final isSvc = isHosp || isServiceUnitFlutter(p.unit);
                      final out = !isSvc && p.isOutOfStock;
                      final atMax = !isSvc && (out || qtyInCart >= p.stockQty);
                      final dotCol = _foodTypeColor(p.color);
                      final subText = isHosp
                          ? (p.packSize?.isNotEmpty == true
                              ? '${p.category} · ${p.packSize}'
                              : p.category)
                          : '${p.category} · ${out ? 'Out' : '${formatQtyClean(p.stockQty)} ${p.unit}'}';

                      return Opacity(
                        opacity: out ? 0.55 : 1.0,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: qtyInCart > 0
                                  ? (atMax ? PosTheme.amber : const Color(0xFFF97316))
                                  : const Color(0xFFE8EDF3),
                              width: qtyInCart > 0 ? 1.5 : 1,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x080F172A),
                                blurRadius: 8,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              ProductThumbnail(
                                serverUrl: session.serverUrl,
                                imageUrl: p.imageUrl,
                                width: 72,
                                height: 60,
                                borderRadius: 11,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.5,
                                        color: PosTheme.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        _FoodDotBadge(color: dotCol),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            subText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: PosTheme.muted,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Text(
                                          formatInr(p.sellingPrice),
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFF15803D),
                                          ),
                                        ),
                                        if (p.mrp > p.sellingPrice) ...[
                                          const SizedBox(width: 6),
                                          Text(
                                            formatInr(p.mrp),
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: PosTheme.muted,
                                              decoration: TextDecoration.lineThrough,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (qtyInCart > 0)
                                _CartQtyCapsule(
                                  qtyText: formatQtyClean(qtyInCart),
                                  atMax: atMax,
                                  onMinus: () => c.setCartQty(p.id, qtyInCart - 1),
                                  onPlus: atMax ? null : () => c.addToCart(p, 1),
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!out &&
                                        (p.allowDecimalQty ||
                                            MobileBillingScreenController.isWeightUnit(
                                              p.unit,
                                            )))
                                      Padding(
                                        padding: const EdgeInsets.only(right: 5),
                                        child: InkWell(
                                          onTap: () =>
                                              c.openWeightPriceSheet(context, p),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: PosTheme.amberSoft,
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: PosTheme.amber),
                                            ),
                                            child: const Text(
                                              '₹/g',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: PosTheme.amber,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    _MenuAddPill(
                                      out: out,
                                      onTap: atMax ? null : () => c.addToCart(p, 1),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 600 ? 3 : 2;
                      return GridView.builder(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 80),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisSpacing: 9,
                          crossAxisSpacing: 9,
                          mainAxisExtent: isHosp ? 202 : 206,
                        ),
                        itemCount: c.products.length,
                        itemBuilder: (_, idx) {
                          final p = c.products[idx];
                          final qtyInCart = c.cartQtyFor(p.id);
                          final isSvc = isHosp || isServiceUnitFlutter(p.unit);
                          final out = !isSvc && p.isOutOfStock;
                          final atMax = !isSvc && (out || qtyInCart >= p.stockQty);
                          final dotCol = _foodTypeColor(p.color);
                          final subLabel = isHosp
                              ? (p.packSize?.isNotEmpty == true
                                  ? '${p.category} · ${p.packSize}'
                                  : p.category)
                              : (out
                                  ? 'Out of stock'
                                  : '${p.category} · ${formatQtyClean(p.stockQty)} ${p.unit}');

                          return Opacity(
                            opacity: out ? 0.54 : 1.0,
                            child: InkWell(
                              onTap: atMax ? null : () => c.addToCart(p, 1),
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: qtyInCart > 0
                                        ? (atMax
                                            ? PosTheme.amber
                                            : const Color(0xFFF97316))
                                        : const Color(0xFFE8EDF3),
                                    width: qtyInCart > 0 ? 1.6 : 1,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x0A0F172A),
                                      blurRadius: 10,
                                      offset: Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Full-width Dish / Product Image
                                    SizedBox(
                                      width: double.infinity,
                                      height: 98,
                                      child: LayoutBuilder(
                                        builder: (_, imgBox) => ProductThumbnail(
                                          serverUrl: session.serverUrl,
                                          imageUrl: p.imageUrl,
                                          width: imgBox.maxWidth,
                                          height: 98,
                                          borderRadius: 11,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    // Bold Dish Name
                                    Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: PosTheme.ink,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    // Food Dot + Category / Portion / Stock
                                    Row(
                                      children: [
                                        _FoodDotBadge(color: dotCol),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            subLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: PosTheme.muted,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Spacer(),
                                    // Tight Price + Vibrant Add Pill Row
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                formatInr(p.sellingPrice),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF15803D),
                                                ),
                                              ),
                                              if (p.mrp > p.sellingPrice)
                                                Text(
                                                  formatInr(p.mrp),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 9.5,
                                                    color: PosTheme.muted,
                                                    decoration:
                                                        TextDecoration.lineThrough,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        if (qtyInCart > 0)
                                          _CartQtyCapsule(
                                            qtyText: formatQtyClean(qtyInCart),
                                            atMax: atMax,
                                            onMinus: () =>
                                                c.setCartQty(p.id, qtyInCart - 1),
                                            onPlus: atMax
                                                ? null
                                                : () => c.addToCart(p, 1),
                                          )
                                        else
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (!out &&
                                                  (p.allowDecimalQty ||
                                                      MobileBillingScreenController
                                                          .isWeightUnit(p.unit)))
                                                Padding(
                                                  padding: const EdgeInsets.only(
                                                    right: 4,
                                                  ),
                                                  child: InkWell(
                                                    onTap: () => c
                                                        .openWeightPriceSheet(
                                                          context,
                                                          p,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(7),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 5,
                                                            vertical: 4,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: PosTheme.amberSoft,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              7,
                                                            ),
                                                        border: Border.all(
                                                          color: PosTheme.amber,
                                                        ),
                                                      ),
                                                      child: const Text(
                                                        '₹/g',
                                                        style: TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: PosTheme.amber,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              _MenuAddPill(
                                                out: out,
                                                onTap: atMax
                                                    ? null
                                                    : () => c.addToCart(p, 1),
                                              ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
        ),

        if (c.cart.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: PosTheme.ink,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.cartItemCount} Items • Est. ${formatInr(c.cartGross)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        c.cartNotice ?? 'Speak more, scan, or tap View & Bill',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.cartNotice != null
                              ? const Color(0xFF6EE7B7)
                              : Colors.white60,
                          fontSize: 10.5,
                          fontWeight: c.cartNotice != null
                              ? FontWeight.w700
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                ),
                if (session.store?.features.enableVoiceBilling ?? true)
                  InkWell(
                    onTap: () => c.openVoiceBillingSheet(context),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: PosTheme.indigo,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const AppIcon(
                        HugeIcons.strokeRoundedMic01,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: PosTheme.emerald,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => c.openCheckoutSheet(context),
                  icon: const AppIcon(HugeIcons.strokeRoundedShoppingBag01, size: 18),
                  label: const Text(
                    'View & Bill',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ],
        ),
        Positioned(
          right: 12,
          bottom: c.cart.isNotEmpty ? 68 : 14,
          child: Material(
            color: PosTheme.ink,
            elevation: 3,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => c.openLooseItemDialog(context),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(
                      HugeIcons.strokeRoundedEdit02,
                      size: 15,
                      color: Colors.white,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'Loose',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CheckoutSheetController extends GetxController {
  _CheckoutSheetController({
    required this.posApi,
    required this.session,
    required this.initialCart,
    required this.catalogProducts,
    required this.speech,
    this.initialCustomerName,
    this.initialCustomerPhone,
    this.initialPaymentMode,
    this.initialDiscountType,
    this.initialDiscountValue,
    required this.onQtyChanged,
    required this.onLinesSynced,
    required this.onCompleted,
  });

  final PosApi posApi;
  final UserSession session;
  final List<CartLine> initialCart;
  final List<PosProduct> catalogProducts;
  final SpeechToText speech;
  final String? initialCustomerName;
  final String? initialCustomerPhone;
  final String? initialPaymentMode;
  final String? initialDiscountType;
  final double? initialDiscountValue;
  final void Function(String productId, double qty) onQtyChanged;
  final ValueChanged<List<CartLine>> onLinesSynced;
  final ValueChanged<PosInvoice> onCompleted;

  late List<CartLine> lines;
  final nameCtrl = TextEditingController(text: 'Walk-in Customer');
  final phoneCtrl = TextEditingController();
  final gstinCtrl = TextEditingController();
  final discountCtrl = TextEditingController();
  final notesCtrl = TextEditingController();
  final cashCtrl = TextEditingController();
  final upiCtrl = TextEditingController();
  final cardCtrl = TextEditingController();
  final creditPaidCtrl = TextEditingController();
  final voiceBillCtrl = TextEditingController();
  final tableCtrl = TextEditingController();
  final couponCtrl = TextEditingController();

  String docType = 'TAX_INVOICE';
  String orderType = 'COUNTER';
  String discountType = 'FLAT';
  String paymentMode = 'CASH';
  DateTime creditDueDate = DateTime.now().add(const Duration(days: 7));
  String? appliedCouponCode;
  double couponDiscount = 0;
  bool firingKot = false;
  bool submitting = false;
  bool listeningVoice = false;
  bool voiceBarExpanded = false;
  String? voiceFeedback;
  String? error;

  @override
  void onInit() {
    super.onInit();
    lines = List.of(initialCart);
    if (initialCustomerName != null && initialCustomerName!.isNotEmpty) {
      nameCtrl.text = initialCustomerName!;
    }
    if (initialCustomerPhone != null && initialCustomerPhone!.isNotEmpty) {
      phoneCtrl.text = initialCustomerPhone!;
    }
    if (initialPaymentMode != null && initialPaymentMode!.isNotEmpty) {
      paymentMode = initialPaymentMode!;
    }
    if (initialDiscountType != null) {
      discountType = initialDiscountType!;
    }
    if (initialDiscountValue != null && initialDiscountValue! > 0) {
      discountCtrl.text = initialDiscountValue!.toStringAsFixed(0);
    }
  }

  @override
  void onClose() {
    if (listeningVoice) {
      speech.stop();
    }
    nameCtrl.dispose();
    phoneCtrl.dispose();
    gstinCtrl.dispose();
    discountCtrl.dispose();
    notesCtrl.dispose();
    cashCtrl.dispose();
    upiCtrl.dispose();
    cardCtrl.dispose();
    creditPaidCtrl.dispose();
    voiceBillCtrl.dispose();
    tableCtrl.dispose();
    couponCtrl.dispose();
    super.onClose();
  }

  ({
    double subtotal,
    double discountAmount,
    double taxableValue,
    double taxAmount,
    double preRoundTotal,
    double roundOff,
    double grandTotal,
  }) get billTotals {
    final store = session.store;
    final gstEnabled = store?.gstEnabled ?? true;
    final taxInclusive = store?.taxInclusive ?? true;
    final raw = rawNetSum;
    final disc = discountAmount;
    final ratio = raw > 0 ? ((raw - disc) / raw) : 1.0;

    double totalTax = 0;
    double totalTaxable = 0;
    double preRound = 0;

    for (final l in lines) {
      final afterDisc = l.lineNet * ratio;
      final rate = gstEnabled ? l.product.gstRate : 0.0;
      if (rate > 0) {
        if (taxInclusive) {
          final lineTax = afterDisc - (afterDisc / (1 + rate / 100));
          totalTax += lineTax;
          totalTaxable += afterDisc - lineTax;
          preRound += afterDisc;
        } else {
          final lineTax = afterDisc * (rate / 100);
          totalTax += lineTax;
          totalTaxable += afterDisc;
          preRound += afterDisc + lineTax;
        }
      } else {
        totalTaxable += afterDisc;
        preRound += afterDisc;
      }
    }

    final grand = preRound.roundToDouble();
    final roundOff = grand - preRound;
    return (
      subtotal: raw,
      discountAmount: disc,
      taxableValue: totalTaxable,
      taxAmount: totalTax,
      preRoundTotal: preRound,
      roundOff: roundOff,
      grandTotal: grand,
    );
  }

  double get grandTotal => billTotals.grandTotal;

  void applyGstToAllOrTarget({
    required double gstRate,
    required bool mergeAdd,
    String? targetName,
  }) {
    if (targetName == null || targetName.trim().isEmpty) {
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final next = mergeAdd
            ? (l.product.gstRate + gstRate).clamp(0.0, 28.0)
            : gstRate.clamp(0.0, 28.0);
        lines[i] = CartLine(
          product: l.product.copyWith(gstRate: next),
          qty: l.qty,
          discountPct: l.discountPct,
        );
      }
    } else {
      final idx = lines.indexWhere(
        (l) => VoiceBillingParser.phoneticMatch(l.product.name, targetName),
      );
      final i = idx >= 0 ? idx : 0;
      if (i < lines.length) {
        final l = lines[i];
        final next = mergeAdd
            ? (l.product.gstRate + gstRate).clamp(0.0, 28.0)
            : gstRate.clamp(0.0, 28.0);
        lines[i] = CartLine(
          product: l.product.copyWith(gstRate: next),
          qty: l.qty,
          discountPct: l.discountPct,
        );
      }
    }
    onLinesSynced(List.of(lines));
    update();
  }

  void applyVoiceInBill(String transcript) {
    final parsed = VoiceBillingParser.parse(transcript, catalogProducts);
    if (parsed.actions.isEmpty) {
      voiceFeedback = 'Could not understand "$transcript"';
      update();
      return;
    }

    SystemSound.play(SystemSoundType.click);
    HapticFeedback.mediumImpact();
    final msgs = <String>[];

    for (final act in parsed.actions) {
      switch (act.type) {
        case VoiceActionType.setGst:
          final spokenGst = act.gstRate ?? 5;
          // Inside View & Bill: merge into existing GST unless user explicitly said set/sirf/only/hatao
          final merge = act.isAdditiveGst;
          if (act.itemName == null || act.itemName!.trim().isEmpty) {
            for (var i = 0; i < lines.length; i++) {
              final l = lines[i];
              final next = merge
                  ? (l.product.gstRate + spokenGst).clamp(0.0, 28.0)
                  : spokenGst.clamp(0.0, 28.0);
              lines[i] = CartLine(
                product: l.product.copyWith(gstRate: next),
                qty: l.qty,
                discountPct: l.discountPct,
              );
            }
            msgs.add(
              merge
                  ? 'Merged +${spokenGst.toInt()}% GST into all items'
                  : 'Set GST ${spokenGst.toInt()}% on all items',
            );
          } else {
            final idx = lines.indexWhere(
              (l) => VoiceBillingParser.phoneticMatch(l.product.name, act.itemName!),
            );
            if (idx >= 0) {
              final l = lines[idx];
              final next = merge
                  ? (l.product.gstRate + spokenGst).clamp(0.0, 28.0)
                  : spokenGst.clamp(0.0, 28.0);
              lines[idx] = CartLine(
                product: l.product.copyWith(gstRate: next),
                qty: l.qty,
                discountPct: l.discountPct,
              );
              msgs.add('${l.product.name}: GST ${next.toInt()}%');
            } else {
              msgs.add('"${act.itemName}" not in bill');
            }
          }
          break;
        case VoiceActionType.addItem:
          if (act.product != null) {
            final p = act.product!;
            final qty = act.qty ?? 1;
            final exIdx = lines.indexWhere((l) => l.product.id == p.id);
            if (exIdx >= 0) {
              final nextQty = (lines[exIdx].qty + qty).clamp(0.0, p.stockQty);
              final nextGst = act.gstRate != null && act.gstRate != p.gstRate
                  ? (lines[exIdx].product.gstRate + act.gstRate!).clamp(0.0, 28.0)
                  : lines[exIdx].product.gstRate;
              lines[exIdx] = CartLine(
                product: lines[exIdx].product.copyWith(gstRate: nextGst),
                qty: nextQty,
                discountPct: lines[exIdx].discountPct,
              );
            } else if (p.stockQty > 0) {
              final prodWithGst = (act.gstRate != null && act.gstRate != p.gstRate)
                  ? p.copyWith(gstRate: (p.gstRate + act.gstRate!).clamp(0.0, 28.0))
                  : p;
              lines.add(CartLine(product: prodWithGst, qty: qty.clamp(0.0, p.stockQty)));
            }
            msgs.add('+ ${p.name}');
          } else {
            msgs.add(
              act.suggestions.isNotEmpty
                  ? 'Did you mean ${act.suggestions.first.name}?'
                  : 'Product "${act.itemName}" not found',
            );
          }
          break;
        case VoiceActionType.setDiscount:
          discountType = act.discountType ?? 'FLAT';
          discountCtrl.text = (act.discountValue ?? 0).toStringAsFixed(0);
          msgs.add('Discount ${discountCtrl.text}${discountType == "PERCENT" ? "%" : "₹"}');
          break;
        case VoiceActionType.setPayment:
          paymentMode = act.paymentMode ?? paymentMode;
          msgs.add('Pay: $paymentMode');
          break;
        case VoiceActionType.setCustomer:
          if (act.customerName != null) nameCtrl.text = act.customerName!;
          if (act.customerPhone != null) phoneCtrl.text = act.customerPhone!;
          msgs.add('Customer updated');
          break;
        case VoiceActionType.removeItem:
          final t = (act.itemName ?? '').trim();
          lines.removeWhere((l) => VoiceBillingParser.phoneticMatch(l.product.name, t));
          msgs.add('Removed $t');
          break;
        case VoiceActionType.clearBill:
          break;
      }
    }
    onLinesSynced(List.of(lines));
    voiceFeedback = msgs.join(' · ');
    update();
  }

  Future<void> toggleVoiceInBill() async {
    if (listeningVoice) {
      await speech.stop();
      SystemSound.play(SystemSoundType.click);
      if (!isClosed) {
        listeningVoice = false;
        update();
      }
      return;
    }

    voiceBarExpanded = true;
    voiceFeedback = 'Listening... Say "5% gst add karo" or "colgate me 12% gst"';
    update();

    final ready = await speech.initialize(
      onStatus: (st) {
        if ((st == 'done' || st == 'notListening') && !isClosed) {
          listeningVoice = false;
          update();
        }
      },
      onError: (_) {
        if (!isClosed) {
          listeningVoice = false;
          update();
        }
      },
    );

    if (!ready) {
      if (!isClosed) {
        listeningVoice = false;
        voiceFeedback = 'Mic unavailable — type GST or item command below';
        update();
      }
      return;
    }

    SystemSound.play(SystemSoundType.click);
    HapticFeedback.mediumImpact();
    if (!isClosed) {
      listeningVoice = true;
      update();
    }
    await speech.listen(
      listenOptions: SpeechListenOptions(partialResults: true),
      onResult: (res) {
        if (isClosed) return;
        voiceBillCtrl.text = res.recognizedWords;
        update();
        if (res.finalResult && res.recognizedWords.trim().isNotEmpty) {
          listeningVoice = false;
          update();
          applyVoiceInBill(res.recognizedWords.trim());
        }
      },
    );
  }

  double get rawNetSum => lines.fold(0, (s, l) => s + l.lineNet);

  double get discountAmount {
    final val = double.tryParse(discountCtrl.text.trim()) ?? 0;
    final manual = val <= 0
        ? 0.0
        : discountType == 'PERCENT'
        ? (rawNetSum * (val.clamp(0, 100) / 100))
        : val.clamp(0, rawNetSum);
    return (manual + couponDiscount).clamp(0, rawNetSum);
  }

  Future<void> applyCoupon() async {
    final code = couponCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    error = null;
    update();
    try {
      final disc = await posApi.validateCoupon(
        session,
        code: code,
        subtotal: rawNetSum,
      );
      if (isClosed) return;
      appliedCouponCode = code;
      couponDiscount = disc;
      update();
      AppToast.show('Coupon $code applied (-${formatInr(disc)})');
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    }
  }

  Future<void> fireKot() async {
    if (lines.isEmpty || firingKot) return;
    firingKot = true;
    error = null;
    update();
    try {
      final kot = await posApi.fireKot(session, {
        'channel': orderType == 'COUNTER' ? 'DINE_IN' : orderType,
        if (tableCtrl.text.trim().isNotEmpty) 'tableName': tableCtrl.text.trim(),
        'customerName':
            nameCtrl.text.trim().isEmpty ? 'Walk-in' : nameCtrl.text.trim(),
        if (phoneCtrl.text.trim().isNotEmpty) 'customerPhone': phoneCtrl.text.trim(),
        'items': lines
            .map(
              (l) => {
                'productId': l.product.id,
                'productName': l.product.name,
                'unit': l.product.unit,
                'qty': l.qty,
                'unitPrice': l.product.sellingPrice,
                'gstRate': l.product.gstRate,
                'station': 'MAIN_KITCHEN',
              },
            )
            .toList(),
      });
      if (isClosed) return;
      AppToast.show('KOT ${kot.kotNo} sent to Kitchen Display ✓');
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } finally {
      if (!isClosed) {
        firingKot = false;
        update();
      }
    }
  }

  Future<void> submitBill(BuildContext context) async {
    if (lines.isEmpty || submitting) return;
    if (paymentMode == 'CREDIT' && phoneCtrl.text.trim().isEmpty) {
      error = 'Customer mobile number is required for Credit (Udhaar).';
      update();
      return;
    }

    submitting = true;
    error = null;
    update();

    try {
      final inv = await posApi.createInvoice(
        session,
        {
          'docType': docType,
          'orderType': orderType,
          if (tableCtrl.text.trim().isNotEmpty)
            'tableName': tableCtrl.text.trim(),
          if (appliedCouponCode != null) 'couponCode': appliedCouponCode,
          'customerName':
              nameCtrl.text.trim().isEmpty ? 'Walk-in Customer' : nameCtrl.text.trim(),
          'customerPhone': phoneCtrl.text.trim().isEmpty ? null : phoneCtrl.text.trim(),
          'customerGstin': gstinCtrl.text.trim().isEmpty ? null : gstinCtrl.text.trim().toUpperCase(),
          'notes': notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
          'discountType': discountType,
          'discountValue': double.tryParse(discountCtrl.text.trim()) ?? 0,
          'paymentMode': paymentMode,
          if (paymentMode == 'CREDIT') ...{
            'paidAmount': double.tryParse(creditPaidCtrl.text.trim()) ?? 0,
            'dueDate': '${creditDueDate.year.toString().padLeft(4, '0')}-${creditDueDate.month.toString().padLeft(2, '0')}-${creditDueDate.day.toString().padLeft(2, '0')}',
          },
          'cashPaid': double.tryParse(cashCtrl.text.trim()) ?? 0,
          'upiPaid': double.tryParse(upiCtrl.text.trim()) ?? 0,
          'cardPaid': double.tryParse(cardCtrl.text.trim()) ?? 0,
          'items': lines
              .map(
                (l) => {
                  'productId': l.product.id,
                  'productName': l.product.name,
                  'unit': l.product.unit,
                  'unitPrice': l.effectivePrice,
                  'gstRate': l.product.gstRate,
                  'qty': l.qty,
                  'discountPct': l.discountPct,
                },
              )
              .toList(),
        },
        cartItems: lines,
      );
      if (!context.mounted) return;
      Navigator.of(context).pop();
      onCompleted(inv);
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        error = 'Failed to generate bill.';
        update();
      }
    } finally {
      if (!isClosed) {
        submitting = false;
        update();
      }
    }
  }

  Future<void> editLineSheet(BuildContext context, CartLine line) async {
    final qtyCtrl = TextEditingController(text: formatQtyClean(line.qty));
    final priceCtrl = TextEditingController(text: line.product.sellingPrice.toStringAsFixed(0));
    final gstCtrl = TextEditingController(
      text: line.product.gstRate.toStringAsFixed(line.product.gstRate % 1 == 0 ? 0 : 1),
    );

    final ok = await PosFormSheet.show<bool>(
      context,
      title: line.product.name,
      subtitle: 'Edit exact weight/qty, rate ₹ or custom GST %',
      icon: HugeIcons.strokeRoundedEdit02,
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Qty (${line.product.unit}) • Max ${formatQtyClean(line.product.stockQty)}',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Unit Price (₹)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: gstCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'GST Rate % (0 - 28)'),
          ),
        ],
      ),
      footerBuilder: (ctx, _) => Row(
        children: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: PosTheme.danger),
            onPressed: () {
              Navigator.pop(ctx, false);
              lines.removeWhere((x) => x.product.id == line.product.id);
              onLinesSynced(List.of(lines));
              update();
              if (lines.isEmpty && context.mounted) Navigator.of(context).pop();
            },
            icon: const AppIcon(HugeIcons.strokeRoundedDelete02, size: 18),
            label: const Text('Remove'),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Update Line'),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final nextQty = (double.tryParse(qtyCtrl.text.trim()) ?? line.qty)
        .clamp(0.001, line.product.stockQty);
    final nextPrice = double.tryParse(priceCtrl.text.trim()) ?? line.effectivePrice;
    final nextGst = (double.tryParse(gstCtrl.text.trim()) ?? line.product.gstRate).clamp(0.0, 28.0);
    final i = lines.indexWhere((x) => x.product.id == line.product.id);
    if (i >= 0) {
      lines[i] = CartLine(
        product: line.product.copyWith(sellingPrice: nextPrice, gstRate: nextGst),
        qty: double.parse(nextQty.toStringAsFixed(3)),
        discountPct: line.discountPct,
        customPrice: nextPrice,
      );
      onLinesSynced(List.of(lines));
      update();
    }
  }
}

class _CheckoutSheet extends StatelessWidget {
  const _CheckoutSheet({
    required this.posApi,
    required this.session,
    required this.initialCart,
    required this.catalogProducts,
    required this.speech,
    this.initialCustomerName,
    this.initialCustomerPhone,
    this.initialPaymentMode,
    this.initialDiscountType,
    this.initialDiscountValue,
    required this.onQtyChanged,
    required this.onLinesSynced,
    required this.onCompleted,
  });

  final PosApi posApi;
  final UserSession session;
  final List<CartLine> initialCart;
  final List<PosProduct> catalogProducts;
  final SpeechToText speech;
  final String? initialCustomerName;
  final String? initialCustomerPhone;
  final String? initialPaymentMode;
  final String? initialDiscountType;
  final double? initialDiscountValue;
  final void Function(String productId, double qty) onQtyChanged;
  final ValueChanged<List<CartLine>> onLinesSynced;
  final ValueChanged<PosInvoice> onCompleted;

  Widget _billRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: PosTheme.slate),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: valueColor ?? PosTheme.ink,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<_CheckoutSheetController>(
      global: false,
      init: _CheckoutSheetController(
        posApi: posApi,
        session: session,
        initialCart: initialCart,
        catalogProducts: catalogProducts,
        speech: speech,
        initialCustomerName: initialCustomerName,
        initialCustomerPhone: initialCustomerPhone,
        initialPaymentMode: initialPaymentMode,
        initialDiscountType: initialDiscountType,
        initialDiscountValue: initialDiscountValue,
        onQtyChanged: onQtyChanged,
        onLinesSynced: onLinesSynced,
        onCompleted: onCompleted,
      ),
      builder: (c) => _buildContent(context, c),
    );
  }

  Widget _buildContent(BuildContext context, _CheckoutSheetController c) {
    final store = session.store;
    final upiId = (store?.upiId ?? '').trim();
    final upiUri = upiId.isNotEmpty
        ? buildUpiLink(
            upiId: upiId,
            upiName: store?.upiName ?? store?.name ?? 'Store Payment',
            amount: c.grandTotal,
            invoiceNo: 'POS-${DateTime.now().millisecondsSinceEpoch % 10000}',
          )
        : '';

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      maxChildSize: 0.96,
      minChildSize: 0.6,
      builder: (_, ctrl) {
        return Container(
          decoration: const BoxDecoration(
            color: PosTheme.bg,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
                decoration: const BoxDecoration(
                  color: PosTheme.ink,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Row(
                  children: [
                    const AppIcon(
                      HugeIcons.strokeRoundedInvoice02,
                      color: Color(0xFF34D399),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'View & Bill (${c.lines.length} Items • ${formatInr(c.grandTotal)})',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Voice GST / Item Command',
                      onPressed: c.toggleVoiceInBill,
                      icon: CircleAvatar(
                        radius: 15,
                        backgroundColor:
                            c.listeningVoice ? PosTheme.danger : PosTheme.indigo,
                        child: AppIcon(
                          c.listeningVoice ? HugeIcons.strokeRoundedStop : HugeIcons.strokeRoundedMic01,
                          color: Colors.white,
                          size: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const AppIcon(HugeIcons.strokeRoundedCancel01, color: Colors.white70),
                    ),
                  ],
                ),
              ),
              if (c.voiceBarExpanded)
                Container(
                  color: c.listeningVoice
                      ? const Color(0xFFFFF1F2)
                      : const Color(0xFFEEF2FF),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: c.voiceBillCtrl,
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: Colors.white,
                                hintText: 'Speak or type: "5% gst add karo" or "12% gst"',
                                suffixIcon: IconButton(
                                  icon: const AppIcon(HugeIcons.strokeRoundedSent, color: PosTheme.indigo),
                                  onPressed: () {
                                    final t = c.voiceBillCtrl.text.trim();
                                    if (t.isNotEmpty) c.applyVoiceInBill(t);
                                  },
                                ),
                              ),
                              onSubmitted: (v) {
                                if (v.trim().isNotEmpty) c.applyVoiceInBill(v.trim());
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            icon: AppIcon(
                              c.listeningVoice ? HugeIcons.strokeRoundedStopCircle : HugeIcons.strokeRoundedMic01,
                              color: c.listeningVoice ? PosTheme.danger : PosTheme.indigo,
                            ),
                            onPressed: c.toggleVoiceInBill,
                          ),
                        ],
                      ),
                      if (c.voiceFeedback != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          c.voiceFeedback!,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: c.listeningVoice ? PosTheme.dangerDark : PosTheme.indigo,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  controller: ctrl,
                  padding: const EdgeInsets.all(14),
                  children: [
                    // Quick Voice + GST Merge Chips right at top of Bill
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ActionChip(
                              avatar: AppIcon(
                                c.listeningVoice ? HugeIcons.strokeRoundedStop : HugeIcons.strokeRoundedMic01,
                                size: 16,
                                color: Colors.white,
                              ),
                              backgroundColor: c.listeningVoice ? PosTheme.danger : PosTheme.indigo,
                              label: Text(
                                c.listeningVoice ? 'Listening...' : 'Voice GST / Edit',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              onPressed: c.toggleVoiceInBill,
                            ),
                            const SizedBox(width: 6),
                            ActionChip(
                              backgroundColor: PosTheme.emeraldSoft,
                              side: const BorderSide(color: PosTheme.primarySoft),
                              label: const Text(
                                '+5% GST Merge',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: PosTheme.primaryDark),
                              ),
                              onPressed: () {
                                c.applyGstToAllOrTarget(gstRate: 5, mergeAdd: true);
                                c.voiceFeedback = 'Merged +5% GST across bill items';
                                c.update();
                              },
                            ),
                            const SizedBox(width: 6),
                            for (final slab in [0.0, 5.0, 12.0, 18.0]) ...[
                              ActionChip(
                                backgroundColor: Colors.white,
                                label: Text(
                                  'All ${slab.toInt()}%',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                                onPressed: () => c.applyGstToAllOrTarget(gstRate: slab, mergeAdd: false),
                              ),
                              const SizedBox(width: 5),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // Tax Invoice vs Estimate Switch + Customer GSTIN
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'TAX_INVOICE', label: Text('Tax Invoice (Stock -)'), icon: AppIcon(HugeIcons.strokeRoundedReceiptDollar, size: 16)),
                          ButtonSegment(value: 'ESTIMATE', label: Text('Estimate / Quote'), icon: AppIcon(HugeIcons.strokeRoundedFile01, size: 16)),
                        ],
                        selected: {c.docType},
                        onSelectionChanged: (s) {
                          c.docType = s.first;
                          c.update();
                        },
                      ),
                    ),

                    // Cart Lines
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Column(
                        children: c.lines.map((l) {
                          return ListTile(
                            dense: true,
                            leading: ProductThumbnail(
                              serverUrl: session.serverUrl,
                              imageUrl: l.product.imageUrl,
                              size: 38,
                              borderRadius: 9,
                            ),
                            title: Text(
                              l.product.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Wrap(
                              spacing: 6,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                InkWell(
                                  onTap: () => c.editLineSheet(context, l),
                                  child: Text(
                                    '${formatInr(l.product.sellingPrice)} × ${formatQtyClean(l.qty)} ${l.product.unit} ✎',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                                InkWell(
                                  onTap: () {
                                    const slabs = [0.0, 5.0, 12.0, 18.0, 28.0];
                                    final idx = slabs.indexOf(l.product.gstRate);
                                    final nextRate = slabs[(idx < 0 ? 0 : idx + 1) % slabs.length];
                                    final i = c.lines.indexWhere((x) => x.product.id == l.product.id);
                                    if (i >= 0) {
                                      c.lines[i] = CartLine(
                                        product: l.product.copyWith(gstRate: nextRate),
                                        qty: l.qty,
                                        discountPct: l.discountPct,
                                      );
                                      onLinesSynced(List.of(c.lines));
                                      c.update();
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: PosTheme.emeraldSoft,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'GST ${l.product.gstRate.toStringAsFixed(l.product.gstRate % 1 == 0 ? 0 : 1)}% ↻',
                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: PosTheme.primary),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const AppIcon(HugeIcons.strokeRoundedRemoveCircle),
                                  iconSize: 20,
                                  onPressed: () {
                                    final next = l.qty - 1;
                                    onQtyChanged(l.product.id, next);
                                    if (next <= 0) {
                                      c.lines.removeWhere(
                                        (x) => x.product.id == l.product.id,
                                      );
                                    } else {
                                      final i = c.lines.indexWhere(
                                        (x) => x.product.id == l.product.id,
                                      );
                                      if (i >= 0) c.lines[i] = l.copyWith(qty: next);
                                    }
                                    c.update();
                                    if (c.lines.isEmpty) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                                ),
                                Text(
                                  formatInr(l.lineNet),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                                IconButton(
                                  icon: const AppIcon(HugeIcons.strokeRoundedAddCircle),
                                  iconSize: 20,
                                  onPressed: (isServiceUnitFlutter(l.product.unit) || l.qty + 1 <= l.product.stockQty)
                                      ? () {
                                          onQtyChanged(
                                            l.product.id,
                                            l.qty + 1,
                                          );
                                          final i = c.lines.indexWhere(
                                            (x) =>
                                                x.product.id == l.product.id,
                                          );
                                          if (i >= 0) {
                                            c.lines[i] = l.copyWith(
                                              qty: l.qty + 1,
                                            );
                                          }
                                          c.update();
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Customer & Discount (Adapted to Category Permissions)
                    Builder(
                      builder: (_) {
                        final feat =
                            session.store?.features ??
                            const CategoryFeaturesModel();
                        final orderModes = <String>[
                          'COUNTER',
                          if (feat.enableTablesKot) 'DINE_IN',
                          if (feat.enableOnlineOrders || feat.enableTablesKot)
                            'TAKEAWAY',
                          if (feat.enableOnlineOrders) ...[
                            'DELIVERY',
                            'SWIGGY',
                            'ZOMATO',
                          ],
                        ];
                        return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Column(
                        children: [
                          if (orderModes.length > 1)
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final m in orderModes)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      c.orderType = m;
                                      c.update();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: c.orderType == m ? PosTheme.ink : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: c.orderType == m ? PosTheme.ink : PosTheme.border,
                                        ),
                                      ),
                                      child: Text(
                                        m.replaceAll('_', ' '),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: c.orderType == m ? Colors.white : PosTheme.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          if (c.orderType == 'DINE_IN' && feat.enableTablesKot) ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: c.tableCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Table / Room / Bay No (e.g. T1, A2)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: c.nameCtrl,
                                  onChanged: (_) => c.update(),
                                  decoration: const InputDecoration(
                                    labelText: 'Customer Name',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: c.phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  onChanged: (_) => c.update(),
                                  decoration: const InputDecoration(
                                    labelText: 'Mobile (WhatsApp/Udhaar)',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: c.gstinCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Party GSTIN (Optional - B2B Invoice)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          Builder(
                            builder: (_) {
                              final allCust =
                                  posApi.offlineSync.snapshot?.customers ??
                                  const <PosCustomer>[];
                              if (allCust.isEmpty) return const SizedBox.shrink();
                              final phoneQ = c.phoneCtrl.text.trim().toLowerCase();
                              final nameQ = c.nameCtrl.text.trim().toLowerCase();
                              final exact = phoneQ.isNotEmpty
                                  ? allCust.where((cu) => cu.phone == phoneQ).firstOrNull
                                  : null;
                              final matches = allCust.where((cu) {
                                if (exact != null && cu.id == exact.id) return false;
                                if (phoneQ.length >= 2 &&
                                    cu.phone.toLowerCase().contains(phoneQ)) {
                                  return true;
                                }
                                if (nameQ.isNotEmpty &&
                                    nameQ != 'walk-in customer' &&
                                    cu.name.toLowerCase().contains(nameQ)) {
                                  return true;
                                }
                                return phoneQ.isEmpty &&
                                    (nameQ.isEmpty || nameQ == 'walk-in customer');
                              }).take(4).toList();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (exact != null) ...[
                                    const SizedBox(height: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: exact.balanceDue > 0
                                            ? PosTheme.amberSoft
                                            : PosTheme.emeraldSoft,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: exact.balanceDue > 0
                                              ? PosTheme.amber
                                              : PosTheme.primarySoft,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Saved: ${exact.name} (${exact.invoiceCount} bills)',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            exact.balanceDue > 0
                                                ? 'Prev Due: ${formatInr(exact.balanceDue)}'
                                                : 'No Pending Due',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: exact.balanceDue > 0
                                                  ? PosTheme.danger
                                                  : PosTheme.primary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (matches.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      height: 30,
                                      child: ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        itemCount: matches.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(width: 6),
                                        itemBuilder: (_, idx) {
                                          final cu = matches[idx];
                                          return ActionChip(
                                            visualDensity: VisualDensity.compact,
                                            label: Text(
                                              cu.balanceDue > 0
                                                  ? '${cu.name} (Due ${formatInr(cu.balanceDue)})'
                                                  : '${cu.name} • ${cu.phone}',
                                              style: const TextStyle(fontSize: 11),
                                            ),
                                            onPressed: () {
                                              c.nameCtrl.text = cu.name;
                                              c.phoneCtrl.text = cu.phone;
                                              c.update();
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                              );
                            },
                          ),
                          if (session.store?.features.enableCrmLoyalty ?? true) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: c.couponCtrl,
                                    textCapitalization: TextCapitalization.characters,
                                    decoration: const InputDecoration(
                                      labelText: 'Promo Coupon Code',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                OutlinedButton(
                                  onPressed: c.applyCoupon,
                                  child: Text(c.appliedCouponCode != null ? 'Applied ✓' : 'Apply'),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              SegmentedButton<String>(
                                segments: const [
                                  ButtonSegment(value: 'FLAT', label: Text('₹')),
                                  ButtonSegment(
                                    value: 'PERCENT',
                                    label: Text('%'),
                                  ),
                                ],
                                selected: {c.discountType},
                                onSelectionChanged: (v) {
                                  c.discountType = v.first;
                                  c.update();
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: c.discountCtrl,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => c.update(),
                                  decoration: const InputDecoration(
                                    labelText: 'Bill Discount',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                      },
                    ),

                    const SizedBox(height: 12),

                    // Payment Mode
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Payment Method',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              'CASH',
                              'UPI',
                              'CARD',
                              'SPLIT',
                              if (session.store?.features.enableCreditLedger ?? true)
                                'CREDIT',
                            ]
                                .map((m) {
                                  final selected = c.paymentMode == m;
                                  return ChoiceChip(
                                    label: Text(m == 'UPI' ? 'UPI QR' : m),
                                    selected: selected,
                                    selectedColor: PosTheme.primary,
                                    checkmarkColor: Colors.white,
                                    labelStyle: TextStyle(
                                      color:
                                          selected ? Colors.white : PosTheme.ink,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                    onSelected: (_) {
                                      c.paymentMode = m;
                                      c.update();
                                    },
                                  );
                                })
                                .toList(),
                          ),

                          if (c.paymentMode == 'UPI') ...[
                            const SizedBox(height: 12),
                            if (upiUri.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: PosTheme.emeraldSoft,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: PosTheme.emerald),
                                ),
                                child: Row(
                                  children: [
                                    QrImageView(
                                      data: upiUri,
                                      size: 96,
                                      backgroundColor: Colors.white,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Scan & Pay ${formatInr(c.grandTotal)}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              color: PosTheme.ink,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'UPI: $upiId',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: PosTheme.slate,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          const Text(
                                            'After GPay payment, tap Complete & Print below',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: PosTheme.emerald,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              const Text(
                                'Tip: Set your Store UPI ID in More → Store Settings to display live UPI QR.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: PosTheme.amber,
                                ),
                              ),
                          ],

                          if (c.paymentMode == 'SPLIT') ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: c.cashCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Cash ₹',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: TextField(
                                    controller: c.upiCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'UPI ₹',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: TextField(
                                    controller: c.cardCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Card ₹',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],

                          if (c.paymentMode == 'CREDIT') ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: c.creditPaidCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Paid Now (₹0 if full Udhaar)',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'Due Date (Auto Reminder):',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                                ...[3, 7, 15, 30].map((d) => ActionChip(
                                      label: Text('+${d}d', style: const TextStyle(fontSize: 10.5)),
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () {
                                        c.creditDueDate = DateTime.now().add(Duration(days: d));
                                        c.update();
                                      },
                                    )),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                                  onPressed: () async {
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: c.creditDueDate,
                                      firstDate: DateTime.now(),
                                      lastDate: DateTime.now().add(const Duration(days: 365)),
                                    );
                                    if (picked != null && !c.isClosed) {
                                      c.creditDueDate = picked;
                                      c.update();
                                    }
                                  },
                                  icon: const AppIcon(HugeIcons.strokeRoundedCalendar03, size: 14),
                                  label: Text(
                                    '${c.creditDueDate.day.toString().padLeft(2, '0')}/${c.creditDueDate.month.toString().padLeft(2, '0')}/${c.creditDueDate.year}',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Complete Bill & GST Summary Card
                    Builder(
                      builder: (_) {
                        final bt = c.billTotals;
                        final cgst = bt.taxAmount / 2;
                        return Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'BILL & TAX BREAKDOWN',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: PosTheme.muted,
                                  letterSpacing: 0.7,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _billRow('Items Subtotal', formatInr(bt.subtotal)),
                              if (bt.discountAmount > 0)
                                _billRow('Discount', '-${formatInr(bt.discountAmount)}', valueColor: PosTheme.primary),
                              _billRow('Taxable Amount', formatInr(bt.taxableValue)),
                              _billRow(
                                'GST Tax (CGST ${formatInr(cgst)} + SGST ${formatInr(cgst)})',
                                formatInr(bt.taxAmount),
                                valueColor: PosTheme.indigo,
                              ),
                              if (bt.roundOff.abs() > 0.001)
                                _billRow('Round Off', bt.roundOff.toStringAsFixed(2)),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'GRAND TOTAL',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: PosTheme.ink),
                                  ),
                                  Text(
                                    formatInr(bt.grandTotal),
                                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: PosTheme.primary),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),

                    if (c.error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          c.error!,
                          style: const TextStyle(
                            color: PosTheme.dangerDark,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: PosTheme.border)),
                ),
                child: Row(
                  children: [
                    if ((session.store?.features.enableTablesKot ?? false) ||
                        (session.store?.features.enableKdsKitchen ?? false)) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFEA580C),
                          side: const BorderSide(color: Color(0xFFFDBA74)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: c.firingKot || c.submitting ? null : c.fireKot,
                        icon: const AppIcon(HugeIcons.strokeRoundedChefHat, size: 18),
                        label: Text(c.firingKot ? '...' : 'KOT'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.emerald,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: c.submitting ? null : () => c.submitBill(context),
                        icon: const AppIcon(HugeIcons.strokeRoundedPrinter),
                        label: Text(
                          c.submitting
                              ? 'Generating Bill...'
                              : 'Complete & Print • ${formatInr(c.grandTotal)}',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

Color _foodTypeColor(String? foodType) {
  final t = (foodType ?? '').trim().toLowerCase();
  if (t.contains('non')) return const Color(0xFFDC2626);
  if (t.contains('egg')) return const Color(0xFFD97706);
  return const Color(0xFF15803D);
}

class _FoodDotBadge extends StatelessWidget {
  const _FoodDotBadge({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(3.5),
        border: Border.all(color: color, width: 1),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 5.5,
        height: 5.5,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}

class _MenuAddPill extends StatelessWidget {
  const _MenuAddPill({required this.out, required this.onTap});

  final bool out;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: out ? PosTheme.bg : const Color(0xFFF97316),
          borderRadius: BorderRadius.circular(99),
          boxShadow: out
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x28F97316),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!out) ...[
              const AppIcon(
                HugeIcons.strokeRoundedAddCircle,
                size: 13.5,
                color: Colors.white,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              out ? 'Out' : 'Add',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: out ? PosTheme.muted : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CartQtyCapsule extends StatelessWidget {
  const _CartQtyCapsule({
    required this.qtyText,
    required this.atMax,
    required this.onMinus,
    required this.onPlus,
  });

  final String qtyText;
  final bool atMax;
  final VoidCallback onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: atMax ? PosTheme.amber : const Color(0xFFF97316),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onMinus,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              child: AppIcon(
                HugeIcons.strokeRoundedRemove01,
                color: Colors.white,
                size: 13.5,
              ),
            ),
          ),
          Text(
            qtyText,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: onPlus,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              child: AppIcon(
                HugeIcons.strokeRoundedAdd01,
                color: atMax ? Colors.white38 : Colors.white,
                size: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}