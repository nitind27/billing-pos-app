import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/stock_export_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/barcode_label_sheet.dart';
import '../widgets/barcode_scan_modal.dart';
import '../widgets/product_thumbnail.dart';
import 'today_menu_screen.dart';

class StockManagerScreen extends StatefulWidget {
  const StockManagerScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<StockManagerScreen> createState() => _StockManagerScreenState();
}

class _StockManagerScreenState extends State<StockManagerScreen> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  List<PosProduct> _products = [];
  String _stockStatus = 'ALL';
  String _categoryFilter = 'ALL';
  int _totalUnits = 0;
  int _lowCount = 0;
  int _outCount = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.posApi.offlineSync.addListener(_syncFromCache);
    _syncFromCache();
    _load();
  }

  void _syncFromCache() {
    final cached = widget.posApi.offlineSync.snapshot?.products;
    if (cached == null || cached.isEmpty || !mounted) return;
    final map = {for (final p in cached) p.id: p};
    setState(() {
      if (_products.isEmpty) {
        _products = cached;
      } else {
        _products = _products.map((p) => map[p.id] ?? p).toList();
      }
      _totalUnits = cached.fold(0, (s, p) => s + p.stockQty.round());
      _lowCount = cached.where((p) => p.isLowStock).length;
      _outCount = cached.where((p) => p.isOutOfStock).length;
      _loading = false;
    });
  }

  @override
  void dispose() {
    widget.posApi.offlineSync.removeListener(_syncFromCache);
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      if (_products.isEmpty) _loading = true;
      _error = null;
    });
    try {
      final res = await widget.posApi.fetchProducts(
        widget.session,
        q: _searchCtrl.text,
        stockStatus: _stockStatus,
        limit: 100,
      );
      if (!mounted) return;
      setState(() {
        _products = res.products;
        _totalUnits = res.totalUnits;
        _lowCount = res.lowStockCount;
        _outCount = res.outOfStockCount;
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load stock.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _scanInStock() async {
    final code = await BarcodeScanModal.scanOnce(
      context,
      title: 'Scan Product for Stock',
      subtitle: 'Inward existing item or add new product',
    );
    if (code == null || !mounted) return;

    try {
      final res = await widget.posApi.lookupBarcode(widget.session, code);
      if (!mounted) return;
      if (res.inStoreProduct != null) {
        _showAdjustStockSheet(res.inStoreProduct!);
      } else {
        _showAddProductSheet(
          initialBarcode: code,
          suggestion: res.suggestion,
        );
      }
    } on PosApiException catch (e) {
      _showMsg(e.message, isError: true);
    } catch (_) {
      _showMsg('Barcode lookup failed.', isError: true);
    }
  }

  Future<void> _showPhotoPickerDialog(PosProduct product) async {
    final urlCtrl = TextEditingController(text: product.imageUrl ?? '');
    String? curUrl = product.imageUrl;
    var busy = false;
    String? note;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> runSaveUrl(String? next) async {
            final updated = await widget.posApi.updateProductImage(
              widget.session,
              productId: product.id,
              imageUrl: next,
            );
            curUrl = updated.imageUrl;
            _load();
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
                      serverUrl: widget.session.serverUrl,
                      imageUrl: curUrl,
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
                            onPressed: busy
                                ? null
                                : () async {
                                    setSheetState(() {
                                      busy = true;
                                      note = 'Searching image automatically...';
                                    });
                                    final found = await widget.posApi
                                        .searchProductImage(
                                          widget.session,
                                          barcode: product.barcode,
                                          query: product.name,
                                          productId: product.id,
                                        );
                                    if (!ctx.mounted) return;
                                    setSheetState(() {
                                      busy = false;
                                      if (found != null) {
                                        curUrl = found;
                                        urlCtrl.text = found;
                                        note = 'Auto-fetched & saved!';
                                        _load();
                                      } else {
                                        note =
                                            'Not found automatically. Choose file or paste URL.';
                                      }
                                    });
                                  },
                            icon: const Icon(Icons.auto_awesome, size: 15),
                            label: const Text('Auto Find', style: TextStyle(fontSize: 12)),
                          ),
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    final picked = await ImagePicker()
                                        .pickImage(
                                          source: ImageSource.gallery,
                                          imageQuality: 82,
                                        );
                                    if (picked == null) return;
                                    setSheetState(() {
                                      busy = true;
                                      note = 'Uploading file...';
                                    });
                                    try {
                                      final uploaded = await widget.posApi
                                          .uploadProductImageFile(
                                            widget.session,
                                            picked.path,
                                            barcode: product.barcode,
                                            name: product.name,
                                            productId: product.id,
                                          );
                                      if (ctx.mounted) {
                                        setSheetState(() {
                                          curUrl = uploaded;
                                          urlCtrl.text = uploaded;
                                          note = 'Photo uploaded & saved!';
                                        });
                                      }
                                      _load();
                                    } on PosApiException catch (e) {
                                      if (ctx.mounted) {
                                        setSheetState(() => note = e.message);
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setSheetState(() => busy = false);
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.photo_library_outlined, size: 15),
                            label: const Text('File', style: TextStyle(fontSize: 12)),
                          ),
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    final picked = await ImagePicker()
                                        .pickImage(
                                          source: ImageSource.camera,
                                          imageQuality: 82,
                                        );
                                    if (picked == null) return;
                                    setSheetState(() {
                                      busy = true;
                                      note = 'Uploading camera photo...';
                                    });
                                    try {
                                      final uploaded = await widget.posApi
                                          .uploadProductImageFile(
                                            widget.session,
                                            picked.path,
                                            barcode: product.barcode,
                                            name: product.name,
                                            productId: product.id,
                                          );
                                      if (ctx.mounted) {
                                        setSheetState(() {
                                          curUrl = uploaded;
                                          urlCtrl.text = uploaded;
                                          note = 'Photo uploaded & saved!';
                                        });
                                      }
                                      _load();
                                    } on PosApiException catch (e) {
                                      if (ctx.mounted) {
                                        setSheetState(() => note = e.message);
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setSheetState(() => busy = false);
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.camera_alt_outlined, size: 15),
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
                      onPressed: busy
                          ? null
                          : () async {
                              setSheetState(() {
                                busy = true;
                                note = 'Saving URL...';
                              });
                              try {
                                final raw = urlCtrl.text.trim();
                                if (raw.isEmpty) {
                                  await runSaveUrl(null);
                                  if (ctx.mounted) {
                                    setSheetState(() => note = 'Photo cleared.');
                                  }
                                } else {
                                  final cached = await widget.posApi
                                      .applyProductImageUrl(
                                        widget.session,
                                        raw,
                                        barcode: product.barcode,
                                        productId: product.id,
                                      );
                                  await runSaveUrl(cached);
                                  if (ctx.mounted) {
                                    setSheetState(() {
                                      urlCtrl.text = cached;
                                      note = 'Image URL saved!';
                                    });
                                  }
                                }
                              } on PosApiException catch (e) {
                                if (ctx.mounted) {
                                  setSheetState(() => note = e.message);
                                }
                              } finally {
                                if (ctx.mounted) setSheetState(() => busy = false);
                              }
                            },
                      child: const Text('Save'),
                    ),
                  ],
                ),
                if (note != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    note!,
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
        },
      ),
    );
  }

  void _showAdjustStockSheet(PosProduct product) {
    final qtyCtrl = TextEditingController(text: '10');
    final noteCtrl = TextEditingController();
    var mode = 'INWARD';
    var saving = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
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
                      serverUrl: widget.session.serverUrl,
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
                        _showPhotoPickerDialog(product);
                      },
                      icon: const Icon(Icons.add_a_photo_outlined, size: 20),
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
                  selected: {mode},
                  onSelectionChanged: (v) => setSheetState(() => mode = v.first),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [1, 10, 25, 50, 100]
                      .map(
                        (q) => ActionChip(
                          label: Text('×$q'),
                          onPressed: () =>
                              setSheetState(() => qtyCtrl.text = '$q'),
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
                        mode == 'INWARD' ? PosTheme.emerald : PosTheme.amber,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: saving
                      ? null
                      : () async {
                          final raw = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                          if (raw <= 0) return;
                          setSheetState(() => saving = true);
                          try {
                            final delta = mode == 'INWARD' ? raw : -raw;
                            final updated = await widget.posApi.adjustStock(
                              widget.session,
                              productId: product.id,
                              qtyDelta: delta,
                              type: mode,
                              note: noteCtrl.text.trim(),
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                            _showMsg(
                              '${updated.name}: Stock updated to ${formatQtyClean(updated.stockQty)} ${updated.unit}',
                            );
                            _load();
                          } on PosApiException catch (e) {
                            _showMsg(e.message, isError: true);
                          } finally {
                            if (ctx.mounted) setSheetState(() => saving = false);
                          }
                        },
                  child: Text(
                    saving
                        ? 'Saving...'
                        : mode == 'INWARD'
                        ? 'Save Stock Inward'
                        : 'Save Stock Reduction',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showHospitalityMenuSheet({PosProduct? editing, int initialTab = 0}) {
    final preset = VerticalCategoryPreset.forStore(widget.session.store);
    final isEdit = editing != null;
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final catCtrl = TextEditingController(
      text: editing?.category.isNotEmpty == true
          ? editing!.category
          : preset.categories.first,
    );
    final packCtrl = TextEditingController(text: editing?.packSize ?? '');
    final priceCtrl = TextEditingController(
      text: editing != null ? editing.sellingPrice.toStringAsFixed(0) : '',
    );
    final halfPriceCtrl = TextEditingController();
    final fullPriceCtrl = TextEditingController();
    final customThaliCtrl = TextEditingController();

    var tab = editing != null &&
            (editing.unit == 'thali' ||
                editing.unit == 'combo' ||
                (editing.packSize ?? '').toLowerCase().contains('thali'))
        ? 1
        : initialTab;
    var halfFullMode = false;
    var foodType = editing?.color?.isNotEmpty == true ? editing!.color! : 'Veg';
    var unit = editing?.unit ?? (tab == 1 ? 'thali' : 'pcs');
    var gstRate = editing?.gstRate ?? 5.0;
    var imageUrl = editing?.imageUrl ?? '';
    var imageBusy = false;
    var saving = false;
    String? formErr;
    final thaliSelectedItems = <String>[];
    if (editing?.packSize?.isNotEmpty == true && tab == 1) {
      thaliSelectedItems.addAll(
        editing!.packSize!
            .split('+')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty),
      );
    }

    const thaliQuickChips = [
      '4 Chapati',
      '2 Butter Roti',
      '2 Sabzi',
      'Paneer Sabzi',
      'Dal Fry',
      'Jeera Rice',
      'Papad & Salad',
      'Gulab Jamun',
      'Chaas',
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> runAutoImage() async {
            final nm = nameCtrl.text.trim();
            if (nm.isEmpty) {
              setSheetState(() => formErr = 'Pehle dish ka naam likhein.');
              return;
            }
            setSheetState(() {
              imageBusy = true;
              formErr = null;
            });
            try {
              final res = await widget.posApi.searchProductImageWithCandidates(
                widget.session,
                query: nm,
              );
              if (ctx.mounted && res.imageUrl != null) {
                setSheetState(() => imageUrl = res.imageUrl!);
              }
            } finally {
              if (ctx.mounted) setSheetState(() => imageBusy = false);
            }
          }

          Future<void> pickDishPhoto(ImageSource src) async {
            final picked = await ImagePicker().pickImage(source: src, imageQuality: 82);
            if (picked == null || !ctx.mounted) return;
            setSheetState(() => imageBusy = true);
            try {
              final uploaded = await widget.posApi.uploadProductImageFile(
                widget.session,
                picked.path,
                name: nameCtrl.text.trim(),
              );
              if (ctx.mounted) setSheetState(() => imageUrl = uploaded);
            } on PosApiException catch (e) {
              if (ctx.mounted) setSheetState(() => formErr = e.message);
            } finally {
              if (ctx.mounted) setSheetState(() => imageBusy = false);
            }
          }

          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.92,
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
                                isEdit ? 'Edit Menu Item' : 'Add Restaurant / Cafe Menu',
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                              ),
                              const Text(
                                'Single Dish (Chapati/Dal/Chai), Half-Full Plate ya Fixed Thali add karein',
                                style: TextStyle(fontSize: 11, color: PosTheme.muted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (!isEdit)
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              selected: tab == 0,
                              selectedColor: PosTheme.ink,
                              label: Center(
                                child: Text(
                                  'Single / Half-Full',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: tab == 0 ? Colors.white : PosTheme.ink,
                                  ),
                                ),
                              ),
                              onSelected: (_) => setSheetState(() {
                                tab = 0;
                                if (unit == 'thali') unit = 'pcs';
                              }),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              selected: tab == 1,
                              selectedColor: PosTheme.amber,
                              label: Center(
                                child: Text(
                                  'Fixed Thali / Combo',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: tab == 1 ? Colors.white : PosTheme.ink,
                                  ),
                                ),
                              ),
                              onSelected: (_) => setSheetState(() {
                                tab = 1;
                                halfFullMode = false;
                                unit = 'thali';
                                catCtrl.text = 'Fixed Thali & Combos';
                              }),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 10),

                    Row(
                      children: [
                        ProductThumbnail(
                          serverUrl: widget.session.serverUrl,
                          imageUrl: imageUrl,
                          size: 52,
                          borderRadius: 12,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                avatar: imageBusy
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.auto_awesome, size: 15),
                                label: const Text('Auto Photo', style: TextStyle(fontSize: 11)),
                                onPressed: imageBusy ? null : runAutoImage,
                              ),
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.photo_library_outlined, size: 15),
                                label: const Text('Gallery', style: TextStyle(fontSize: 11)),
                                onPressed: imageBusy ? null : () => pickDishPhoto(ImageSource.gallery),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: tab == 1
                            ? 'Thali / Combo Name * (e.g. Special Punjabi Thali)'
                            : 'Dish / Item Name * (e.g. Butter Chapati, Dal Fry, Chai)',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),

                    Wrap(
                      spacing: 6,
                      children: ['Veg', 'Non-Veg', 'Jain', 'Egg'].map((ft) {
                        final sel = foodType == ft;
                        return ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          selected: sel,
                          label: Text(
                            ft == 'Veg'
                                ? 'Veg'
                                : ft == 'Non-Veg'
                                ? 'Non-Veg'
                                : ft,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          onSelected: (_) => setSheetState(() => foodType = ft),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Menu Section / Category',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: PosTheme.slate),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () async {
                            final newCatCtrl = TextEditingController();
                            final added = await showDialog<String>(
                              context: ctx,
                              builder: (dCtx) => AlertDialog(
                                title: const Text('Add Menu Category', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                                content: TextField(
                                  controller: newCatCtrl,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Category Name (e.g. Gujarati Sabzi, Combos)',
                                  ),
                                ),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(dCtx, newCatCtrl.text.trim()),
                                    child: const Text('Save Category'),
                                  ),
                                ],
                              ),
                            );
                            if (added != null && added.isNotEmpty) {
                              await widget.posApi.addCustomCategory(widget.session, added).catchError((_) => <String>[]);
                              setSheetState(() => catCtrl.text = added);
                            }
                          },
                          icon: const Icon(Icons.add_circle_outline, size: 15),
                          label: const Text('+ Add Category', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: {
                          ...preset.categories,
                          ..._products
                              .map((p) => p.category.trim())
                              .where((c) => c.isNotEmpty),
                          if (catCtrl.text.trim().isNotEmpty) catCtrl.text.trim(),
                        }.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final allCats = {
                            ...preset.categories,
                            ..._products
                                .map((p) => p.category.trim())
                                .where((c) => c.isNotEmpty),
                            if (catCtrl.text.trim().isNotEmpty) catCtrl.text.trim(),
                          }.toList();
                          final c = allCats[idx];
                          final active = catCtrl.text.trim() == c;
                          return ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            selected: active,
                            label: Text(c, style: const TextStyle(fontSize: 11)),
                            onSelected: (_) => setSheetState(() {
                              catCtrl.text = c;
                              if (c.contains('Roti')) unit = 'pcs';
                              if (c.contains('Tea')) unit = 'cup';
                              if (c.contains('Dal') || c.contains('Sabzi')) unit = 'plate';
                              if (c.contains('Thali')) unit = 'thali';
                            }),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: catCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Category Name',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),

                    if (tab == 0) ...[
                      if (!isEdit)
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                selected: !halfFullMode,
                                label: const Center(child: Text('Single Rate (e.g. Roti ₹15)', style: TextStyle(fontSize: 11))),
                                onSelected: (_) => setSheetState(() => halfFullMode = false),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                selected: halfFullMode,
                                label: const Center(child: Text('Half + Full Dono (e.g. Dal)', style: TextStyle(fontSize: 11))),
                                onSelected: (_) => setSheetState(() => halfFullMode = true),
                              ),
                            ),
                          ],
                        ),
                      const SizedBox(height: 8),
                      if (halfFullMode && !isEdit) ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: halfPriceCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Half Plate Price ₹ *',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: fullPriceCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Full Plate Price ₹ *',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: priceCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Dish Rate / Price ₹ *',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: preset.unitPresets.contains(unit) ? unit : preset.unitPresets.first,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Serve Unit',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                                items: preset.unitPresets
                                    .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setSheetState(() => unit = v);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextField(
                        controller: packCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Portion / Note (Optional: e.g. 1 Piece, With Butter, 250ml)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: priceCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Fixed Thali Price ₹ *',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: ['thali', 'combo', 'plate', 'box'].contains(unit) ? unit : 'thali',
                              decoration: const InputDecoration(
                                labelText: 'Thali Unit',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                              items: const ['thali', 'combo', 'plate', 'box']
                                  .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setSheetState(() => unit = v);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PosTheme.amberSoft,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PosTheme.amber.withValues(alpha: 0.4)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Thali me kya-kya Sabji / Items aayenge (Jitni Sabji chahiye tap karein):',
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                ...thaliQuickChips,
                                ..._products
                                    .where((p) =>
                                        p.unit != 'thali' &&
                                        !thaliQuickChips.contains(p.name) &&
                                        (p.category.toLowerCase().contains('sabzi') ||
                                            p.category.toLowerCase().contains('sabji') ||
                                            p.category.toLowerCase().contains('dal') ||
                                            p.category.toLowerCase().contains('roti')))
                                    .take(10)
                                    .map((p) => p.name),
                              ].map((item) {
                                final picked = thaliSelectedItems.contains(item);
                                return FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  selected: picked,
                                  label: Text(item, style: const TextStyle(fontSize: 11)),
                                  onSelected: (v) => setSheetState(() {
                                    if (v) {
                                      thaliSelectedItems.add(item);
                                    } else {
                                      thaliSelectedItems.remove(item);
                                    }
                                    packCtrl.text = thaliSelectedItems.join(' + ');
                                  }),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: customThaliCtrl,
                                    decoration: const InputDecoration(
                                      hintText: 'Aur item likhein (e.g. 2 Butter Naan)',
                                      isDense: true,
                                      fillColor: Colors.white,
                                      filled: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                FilledButton.tonal(
                                  onPressed: () {
                                    final extra = customThaliCtrl.text.trim();
                                    if (extra.isEmpty) return;
                                    setSheetState(() {
                                      thaliSelectedItems.add(extra);
                                      packCtrl.text = thaliSelectedItems.join(' + ');
                                      customThaliCtrl.clear();
                                    });
                                  },
                                  child: const Text('+ Add'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: packCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Final Thali Included Items',
                                isDense: true,
                                fillColor: Colors.white,
                                filled: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text('GST %: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        const SizedBox(width: 6),
                        ...[0.0, 5.0, 12.0, 18.0].map((g) => Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                selected: gstRate == g,
                                label: Text('${g.toInt()}%', style: const TextStyle(fontSize: 11)),
                                onSelected: (_) => setSheetState(() => gstRate = g),
                              ),
                            )),
                      ],
                    ),

                    if (formErr != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        formErr!,
                        style: const TextStyle(color: PosTheme.danger, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: PosTheme.emerald,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: saving
                          ? null
                          : () async {
                              final baseName = nameCtrl.text.trim();
                              if (baseName.isEmpty) {
                                setSheetState(() => formErr = 'Dish ya Thali ka naam likhein.');
                                return;
                              }
                              setSheetState(() {
                                saving = true;
                                formErr = null;
                              });
                              try {
                                if (isEdit) {
                                  final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
                                  if (price <= 0) {
                                    setSheetState(() {
                                      saving = false;
                                      formErr = 'Valid price daalein.';
                                    });
                                    return;
                                  }
                                  final updated = await widget.posApi.updateProduct(
                                    widget.session,
                                    editing.id,
                                    {
                                      'name': baseName,
                                      'category': catCtrl.text.trim(),
                                      'packSize': packCtrl.text.trim(),
                                      'color': foodType,
                                      'unit': unit,
                                      'gstRate': gstRate,
                                      'mrp': price,
                                      'sellingPrice': price,
                                      if (imageUrl.trim().isNotEmpty) 'imageUrl': imageUrl.trim(),
                                    },
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  _showMsg('${updated.name} menu updated ✓');
                                  _load();
                                } else if (tab == 0 && halfFullMode) {
                                  final hp = double.tryParse(halfPriceCtrl.text.trim()) ?? 0;
                                  final fp = double.tryParse(fullPriceCtrl.text.trim()) ?? 0;
                                  if (hp <= 0 || fp <= 0) {
                                    setSheetState(() {
                                      saving = false;
                                      formErr = 'Half aur Full dono ka price daalein.';
                                    });
                                    return;
                                  }
                                  await widget.posApi.createProduct(widget.session, {
                                    'name': '$baseName (Half)',
                                    'category': catCtrl.text.trim(),
                                    'packSize': 'Half Plate',
                                    'color': foodType,
                                    'unit': 'half',
                                    'gstRate': gstRate,
                                    if (imageUrl.trim().isNotEmpty) 'imageUrl': imageUrl.trim(),
                                    'mrp': hp,
                                    'sellingPrice': hp,
                                    'stockQty': 999,
                                    'lowStockAt': 0,
                                  });
                                  await widget.posApi.createProduct(widget.session, {
                                    'name': '$baseName (Full)',
                                    'category': catCtrl.text.trim(),
                                    'packSize': 'Full Plate',
                                    'color': foodType,
                                    'unit': 'full',
                                    'gstRate': gstRate,
                                    if (imageUrl.trim().isNotEmpty) 'imageUrl': imageUrl.trim(),
                                    'mrp': fp,
                                    'sellingPrice': fp,
                                    'stockQty': 999,
                                    'lowStockAt': 0,
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  _showMsg('Added $baseName (Half & Full) to Menu ✓');
                                  _load();
                                } else {
                                  final price = double.tryParse(priceCtrl.text.trim()) ?? 0;
                                  if (price <= 0) {
                                    setSheetState(() {
                                      saving = false;
                                      formErr = 'Valid selling price ₹ daalein.';
                                    });
                                    return;
                                  }
                                  final created = await widget.posApi.createProduct(widget.session, {
                                    'name': baseName,
                                    'category': catCtrl.text.trim(),
                                    'packSize': packCtrl.text.trim(),
                                    'color': foodType,
                                    'unit': unit,
                                    'gstRate': gstRate,
                                    if (imageUrl.trim().isNotEmpty) 'imageUrl': imageUrl.trim(),
                                    'mrp': price,
                                    'sellingPrice': price,
                                    'stockQty': 999,
                                    'lowStockAt': 0,
                                  });
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  _showMsg('Added ${created.name} to Menu ✓');
                                  _load();
                                }
                              } on PosApiException catch (e) {
                                setSheetState(() => formErr = e.message);
                              } finally {
                                if (ctx.mounted) setSheetState(() => saving = false);
                              }
                            },
                      icon: const Icon(Icons.restaurant_menu_rounded),
                      label: Text(
                        saving
                            ? 'Saving...'
                            : isEdit
                            ? 'Update Menu Item'
                            : (tab == 0 && halfFullMode)
                            ? 'Add Half & Full Both'
                            : tab == 1
                            ? 'Save Fixed Thali'
                            : 'Save Dish to Menu',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showQuickStarterMenuSheet() {
    final existingNames = {
      for (final p in _products) p.name.trim().toLowerCase(),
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
    var busy = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final selectedCount = starters.where((s) => s['sel'] == true).length;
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
                        icon: const Icon(Icons.close_rounded),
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
                                value: item['sel'] == true,
                                onChanged: already
                                    ? null
                                    : (v) => setSheetState(() => item['sel'] = v == true),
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
                    onPressed: busy || selectedCount == 0
                        ? null
                        : () async {
                            setSheetState(() => busy = true);
                            var added = 0;
                            for (var i = 0; i < starters.length; i++) {
                              final item = starters[i];
                              final name = item['name'] as String;
                              if (item['sel'] != true || existingNames.contains(name.toLowerCase())) {
                                continue;
                              }
                              final price = double.tryParse(priceCtrls[i].text.trim()) ?? (item['price'] as double);
                              if (price <= 0) continue;
                              try {
                                await widget.posApi.createProduct(widget.session, {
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
                            _showMsg('Added $added menu items! Tables par order lene ke liye ready ✓');
                            _load();
                          },
                    icon: const Icon(Icons.bolt_rounded),
                    label: Text(
                      busy ? 'Adding Menu Items...' : 'Add $selectedCount Selected Dishes to Menu',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showAddProductSheet({
    String initialBarcode = '',
    Map<String, dynamic>? suggestion,
  }) {
    final preset = VerticalCategoryPreset.forStore(widget.session.store);
    if (preset.isHospitality && initialBarcode.trim().isEmpty && suggestion == null) {
      _showHospitalityMenuSheet();
      return;
    }
    final feat = widget.session.store?.features ?? const CategoryFeaturesModel();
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
    var imageUrl = (suggestion?['imageUrl'] ?? '').toString().trim();
    var imageBusy = false;
    var lookupBusy = false;
    List<String> candidates = [];
    String? imageNote = imageUrl.isNotEmpty
        ? 'Product photo ready!'
        : null;
    var unit = customUnits.contains(defaultUnit) ? defaultUnit : customUnits.first;
    var saving = false;
    String? formErr;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> runAutoFindImage() async {
            final bc = barcodeCtrl.text.trim();
            final nm = nameCtrl.text.trim();
            if (bc.isEmpty && nm.isEmpty) {
              setSheetState(() => imageNote = 'Enter product name or barcode first.');
              return;
            }
            setSheetState(() {
              imageBusy = true;
              imageNote = 'Finding original product photo...';
            });
            final res = await widget.posApi.searchProductImageWithCandidates(
              widget.session,
              barcode: bc,
              query: nm,
            );
            if (!ctx.mounted) return;
            setSheetState(() {
              imageBusy = false;
              candidates = res.candidates;
              if (res.imageUrl != null) {
                imageUrl = res.imageUrl!;
                imageUrlCtrl.text = res.imageUrl!;
                imageNote = 'Original product image found & cached!';
              } else {
                imageNote = nm.isEmpty
                    ? 'Enter Product Name above to auto-fetch photo, or Choose File / URL.'
                    : 'Not found automatically — Choose File, Camera, or paste URL.';
              }
            });
          }

          Future<void> runBarcodeLookup(String rawCode) async {
            final clean = rawCode.trim();
            if (clean.isEmpty) return;
            setSheetState(() {
              lookupBusy = true;
              formErr = null;
              imageNote = 'Looking up barcode & product photo...';
            });
            try {
              final res = await widget.posApi.lookupBarcode(
                widget.session,
                clean,
              );
              if (!ctx.mounted) return;
              if (res.inStoreProduct != null) {
                Navigator.pop(ctx);
                _showAdjustStockSheet(res.inStoreProduct!);
                return;
              }
              final sug = res.suggestion;
              setSheetState(() {
                lookupBusy = false;
                if (sug != null) {
                  final sName = (sug['name'] ?? '').toString().trim();
                  final sCat = (sug['category'] ?? '').toString().trim();
                  final sPack = (sug['packSize'] ?? '').toString().trim();
                  final sUnit = (sug['unit'] ?? '').toString().trim();
                  final sImg = (sug['imageUrl'] ?? '').toString().trim();
                  final sMrp = sug['mrp'] != null ? sug['mrp'].toString() : '';
                  if (sName.isNotEmpty) nameCtrl.text = sName;
                  if (sCat.isNotEmpty) categoryCtrl.text = sCat;
                  if (sPack.isNotEmpty) packCtrl.text = sPack;
                  if (sUnit.isNotEmpty) unit = sUnit;
                  if (sMrp.isNotEmpty) {
                    mrpCtrl.text = sMrp;
                    if (priceCtrl.text.trim().isEmpty) {
                      priceCtrl.text = sMrp;
                    }
                  }
                  if (sImg.isNotEmpty) {
                    imageUrl = sImg;
                    imageUrlCtrl.text = sImg;
                    imageNote = 'Auto-filled "${sName.isNotEmpty ? sName : clean}" + photo!';
                  } else {
                    imageNote = sName.isNotEmpty
                        ? 'Auto-filled "$sName" (photo optional).'
                        : 'Barcode scanned — enter product details (photo optional).';
                  }
                } else {
                  imageNote = 'Barcode $clean scanned — enter product details (photo optional).';
                }
              });
            } on PosApiException catch (e) {
              if (!ctx.mounted) return;
              setSheetState(() {
                lookupBusy = false;
                imageNote = e.message;
              });
            } catch (_) {
              if (!ctx.mounted) return;
              setSheetState(() {
                lookupBusy = false;
                imageNote = 'Lookup failed; enter details manually.';
              });
            }
          }

          Future<void> pickImage(ImageSource source) async {
            final picked = await ImagePicker().pickImage(
              source: source,
              imageQuality: 82,
            );
            if (picked == null || !ctx.mounted) return;
            setSheetState(() {
              imageBusy = true;
              imageNote = 'Uploading image...';
            });
            try {
              final uploaded = await widget.posApi.uploadProductImageFile(
                widget.session,
                picked.path,
                barcode: barcodeCtrl.text.trim(),
                name: nameCtrl.text.trim(),
              );
              if (ctx.mounted) {
                setSheetState(() {
                  imageUrl = uploaded;
                  imageUrlCtrl.text = uploaded;
                  imageNote = 'Photo uploaded & ready to save!';
                });
              }
            } on PosApiException catch (e) {
              if (ctx.mounted) setSheetState(() => imageNote = e.message);
            } finally {
              if (ctx.mounted) setSheetState(() => imageBusy = false);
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
                          icon: const Icon(Icons.close_rounded),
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
                            suffixIcon: lookupBusy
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
                                    icon: const Icon(
                                      Icons.manage_search_rounded,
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
                        icon: const Icon(Icons.auto_awesome_rounded, size: 16),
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
                              serverUrl: widget.session.serverUrl,
                              imageUrl: imageUrl,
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
                                        avatar: imageBusy
                                            ? const SizedBox(
                                                width: 14,
                                                height: 14,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : const Icon(
                                                Icons.auto_awesome,
                                                size: 15,
                                              ),
                                        label: const Text(
                                          'Auto Find',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: imageBusy
                                            ? null
                                            : runAutoFindImage,
                                      ),
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const Icon(
                                          Icons.photo_library_outlined,
                                          size: 15,
                                        ),
                                        label: const Text(
                                          'Choose File',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: imageBusy
                                            ? null
                                            : () => pickImage(
                                                ImageSource.gallery,
                                              ),
                                      ),
                                      ActionChip(
                                        visualDensity: VisualDensity.compact,
                                        avatar: const Icon(
                                          Icons.camera_alt_outlined,
                                          size: 15,
                                        ),
                                        label: const Text(
                                          'Camera',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                        onPressed: imageBusy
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
                                onChanged: (v) =>
                                    setSheetState(() => imageUrl = v.trim()),
                                decoration: const InputDecoration(
                                  labelText: 'Or Paste Image URL (https://...)',
                                  isDense: true,
                                  fillColor: Colors.white,
                                  filled: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            if (imageUrl.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Clear Image',
                                onPressed: () => setSheetState(() {
                                  imageUrl = '';
                                  imageUrlCtrl.clear();
                                  imageNote = null;
                                }),
                                icon: const Icon(
                                  Icons.clear_rounded,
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
                                final selected = imageUrl == cand;
                                return InkWell(
                                  onTap: imageBusy
                                      ? null
                                      : () async {
                                          setSheetState(() {
                                            imageBusy = true;
                                            imageUrl = cand;
                                            imageUrlCtrl.text = cand;
                                            imageNote = 'Caching selected photo...';
                                          });
                                          try {
                                            final saved = await widget.posApi
                                                .applyProductImageUrl(
                                                  widget.session,
                                                  cand,
                                                  barcode: barcodeCtrl.text.trim(),
                                                );
                                            if (ctx.mounted) {
                                              setSheetState(() {
                                                imageUrl = saved;
                                                imageUrlCtrl.text = saved;
                                                imageNote =
                                                    'Selected original photo ready!';
                                              });
                                            }
                                          } catch (_) {
                                            if (ctx.mounted) {
                                              setSheetState(() => imageNote =
                                                  'Selected URL preview.');
                                            }
                                          } finally {
                                            if (ctx.mounted) {
                                              setSheetState(
                                                () => imageBusy = false,
                                              );
                                            }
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
                                      serverUrl: widget.session.serverUrl,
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
                        if (imageNote != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            imageNote!,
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
                          onPressed: () => setSheetState(() => categoryCtrl.text = cat),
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
                              final selected = packCtrl.text.trim() == vp;
                              return ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(vp, style: const TextStyle(fontSize: 11)),
                                selected: selected,
                                onSelected: (_) => setSheetState(() {
                                  packCtrl.text = vp;
                                  if (vp.contains('Thali')) unit = 'thali';
                                  if (vp.contains('Combo')) unit = 'combo';
                                  if (vp.contains('Cup')) unit = 'cup';
                                  if (vp.contains('Plate')) unit = 'plate';
                                }),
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
                          initialValue: customUnits.contains(unit) ? unit : customUnits.first,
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
                            if (v != null) setSheetState(() => unit = v);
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
                  if (formErr != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      formErr!,
                      style: const TextStyle(color: PosTheme.danger, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.emerald,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: saving
                        ? null
                        : () async {
                            final name = nameCtrl.text.trim();
                            final price =
                                double.tryParse(priceCtrl.text.trim()) ?? 0;
                            if (name.isEmpty || price <= 0) {
                              setSheetState(
                                () => formErr =
                                    'Product name and valid selling price required.',
                              );
                              return;
                            }
                            setSheetState(() {
                              saving = true;
                              formErr = null;
                            });
                            try {
                              final created = await widget.posApi.createProduct(
                                widget.session,
                                {
                                  'name': name,
                                  'barcode': barcodeCtrl.text.trim(),
                                  'category': categoryCtrl.text.trim(),
                                  'packSize': packCtrl.text.trim(),
                                  if (preset.isCloth && sizeCtrl.text.trim().isNotEmpty)
                                    'size': sizeCtrl.text.trim(),
                                  if (preset.isCloth && colorCtrl.text.trim().isNotEmpty)
                                    'color': colorCtrl.text.trim(),
                                  'unit': unit,
                                  'lowStockAt':
                                      double.tryParse(lowStockCtrl.text.trim()) ?? 5,
                                  if (feat.hasExpiryBatch && expiryCtrl.text.trim().isNotEmpty)
                                    'expiryDate': expiryCtrl.text.trim(),
                                  if (imageUrl.trim().isNotEmpty)
                                    'imageUrl': imageUrl.trim(),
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
                              _showMsg('Added ${created.name} to store stock!');
                              _load();
                            } on PosApiException catch (e) {
                              setSheetState(() => formErr = e.message);
                            } finally {
                              if (ctx.mounted) setSheetState(() => saving = false);
                            }
                          },
                    child: Text(
                      saving ? 'Saving...' : 'Save New Product',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            ),
          );
        },
      ),
    );
  }

  void _openExportStockSheetModal() {
    final fullList =
        (widget.posApi.offlineSync.snapshot?.products.length ?? 0) >
                _products.length &&
            _searchCtrl.text.trim().isEmpty &&
            _stockStatus == 'ALL'
        ? widget.posApi.offlineSync.snapshot!.products
        : _products;
    if (fullList.isEmpty) {
      _showMsg('No stock items to export yet.', isError: true);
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
                    store: widget.session.store,
                    products: fullList,
                    shareOnly: true,
                  );
                },
                icon: const Icon(Icons.picture_as_pdf_rounded),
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
                    store: widget.session.store,
                    products: fullList,
                    shareOnly: false,
                  );
                },
                icon: const Icon(Icons.print_rounded),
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
                    widget.session.store,
                    fullList,
                  );
                  _showMsg(
                    savedPath != null
                        ? 'CSV Excel Sheet saved ($savedPath) & copied to clipboard ✓'
                        : 'CSV Excel Stock Sheet copied to clipboard ✓',
                  );
                },
                icon: const Icon(Icons.table_chart_rounded),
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

  void _showMsg(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? PosTheme.dangerDark : PosTheme.emerald,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final preset = VerticalCategoryPreset.forStore(widget.session.store);
    final isHosp = preset.isHospitality;
    final hospCats = [
      'ALL',
      ...{
        ...preset.categories,
        for (final p in _products)
          if (p.category.trim().isNotEmpty) p.category.trim(),
      },
    ];
    final visibleProducts = isHosp && _categoryFilter != 'ALL'
        ? _products.where((p) => p.category.trim() == _categoryFilter).toList()
        : _products;
    return Scaffold(
      backgroundColor: PosTheme.bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.primary,
        foregroundColor: Colors.white,
        onPressed: () => _showAddProductSheet(),
        icon: const Icon(Icons.add_rounded),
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
                        controller: _searchCtrl,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) {
                          _debounce?.cancel();
                          _debounce = Timer(
                            const Duration(milliseconds: 300),
                            _load,
                          );
                        },
                        onSubmitted: (val) async {
                          final clean = val.trim();
                          if (!isHosp && clean.length >= 6 && RegExp(r'\d').hasMatch(clean)) {
                            try {
                              final res = await widget.posApi.lookupBarcode(
                                widget.session,
                                clean,
                              );
                              if (!mounted) return;
                              if (res.inStoreProduct != null) {
                                _showAdjustStockSheet(res.inStoreProduct!);
                                return;
                              }
                              _showAddProductSheet(
                                initialBarcode: clean,
                                suggestion: res.suggestion,
                              );
                            } catch (_) {
                              _load();
                            }
                          } else {
                            _load();
                          }
                        },
                        decoration: InputDecoration(
                          hintText: isHosp
                              ? 'Search dish, Fixed Thali, category...'
                              : 'Search stock item or barcode...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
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
                              posApi: widget.posApi,
                              session: widget.session,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.qr_code_2_rounded, size: 18),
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
                        onPressed: _scanInStock,
                        icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                        label: const Text('Scan'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                    if (!isHosp) ...[
                        _FilterChip(
                          'ALL ($_totalUnits u)',
                          _stockStatus == 'ALL',
                          () {
                            setState(() => _stockStatus = 'ALL');
                            _load();
                          },
                        ),
                        const SizedBox(width: 6),
                        _FilterChip(
                          'Low ($_lowCount)',
                          _stockStatus == 'LOW_STOCK',
                          () {
                            setState(() => _stockStatus = 'LOW_STOCK');
                            _load();
                          },
                        ),
                        const SizedBox(width: 6),
                        _FilterChip(
                          'Out ($_outCount)',
                          _stockStatus == 'OUT_OF_STOCK',
                          () {
                            setState(() => _stockStatus = 'OUT_OF_STOCK');
                            _load();
                          },
                        ),
                        const SizedBox(width: 8),
                      ] else ...[
                        ActionChip(
                          avatar: const Icon(
                            Icons.bolt_rounded,
                            size: 16,
                            color: PosTheme.amber,
                          ),
                          backgroundColor: PosTheme.amberSoft,
                          label: const Text(
                            'Quick Starter Menu',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: PosTheme.ink,
                            ),
                          ),
                          onPressed: _showQuickStarterMenuSheet,
                        ),
                        const SizedBox(width: 6),
                        ...hospCats.map((cat) {
                          final sel = _categoryFilter == cat;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: _FilterChip(
                              cat == 'ALL' ? 'All (${_products.length})' : cat,
                              sel,
                              () => setState(() => _categoryFilter = cat),
                            ),
                          );
                        }),
                      ],
                      ActionChip(
                        avatar: const Icon(
                          Icons.download_rounded,
                          size: 16,
                          color: PosTheme.emerald,
                        ),
                        label: Text(
                          isHosp ? 'Export Menu' : 'Export Sheet',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: PosTheme.emerald,
                          ),
                        ),
                        onPressed: _openExportStockSheetModal,
                      ),
                    if (!isHosp) ...[
                        const SizedBox(width: 6),
                        ActionChip(
                          avatar: const Icon(
                            Icons.qr_code_2_rounded,
                            size: 16,
                            color: PosTheme.ink,
                          ),
                          label: const Text(
                            'Make Barcode',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: PosTheme.ink,
                            ),
                          ),
                          onPressed: () => BarcodeLabelSheet.show(
                            context,
                            store: widget.session.store,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(color: PosTheme.primary),
                    )
                  : _error != null
                  ? Center(child: Text(_error!))
                  : visibleProducts.isEmpty && isHosp
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.restaurant_menu_rounded, size: 46, color: PosTheme.amber),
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
                                  onPressed: _showQuickStarterMenuSheet,
                                  icon: const Icon(Icons.bolt_rounded, size: 18),
                                  label: const Text('1-Tap Starter Menu'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: () => _showHospitalityMenuSheet(),
                                  icon: const Icon(Icons.add_rounded, size: 18),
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
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Row(
                            children: [
                              InkWell(
                                onTap: () => _showPhotoPickerDialog(p),
                                borderRadius: BorderRadius.circular(10),
                                child: ProductThumbnail(
                                  serverUrl: widget.session.serverUrl,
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
                                      icon: const Icon(Icons.edit_outlined, size: 19, color: PosTheme.ink),
                                      onPressed: () => _showHospitalityMenuSheet(editing: p),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete Dish',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(Icons.delete_outline_rounded, size: 19, color: PosTheme.danger),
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
                                          await widget.posApi.deleteProduct(widget.session, p.id);
                                          _showMsg('Removed ${p.name}');
                                          _load();
                                        } on PosApiException catch (e) {
                                          _showMsg(e.message, isError: true);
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
                                            store: widget.session.store,
                                            product: p,
                                          ),
                                          icon: const Icon(
                                            Icons.qr_code_2_rounded,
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
                                              _showAdjustStockSheet(p),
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

class _FilterChip extends StatelessWidget {
  const _FilterChip(this.label, this.selected, this.onTap);
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          color: selected ? Colors.white : PosTheme.ink,
        ),
      ),
      selected: selected,
      selectedColor: PosTheme.ink,
      onSelected: (_) => onTap(),
    );
  }
}
