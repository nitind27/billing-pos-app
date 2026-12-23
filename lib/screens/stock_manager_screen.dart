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

  void _showAddProductSheet({
    String initialBarcode = '',
    Map<String, dynamic>? suggestion,
  }) {
    final barcodeCtrl = TextEditingController(text: initialBarcode);
    final nameCtrl = TextEditingController(
      text: (suggestion?['name'] ?? '').toString(),
    );
    final categoryCtrl = TextEditingController(
      text: (suggestion?['category'] ?? 'General').toString(),
    );
    final packCtrl = TextEditingController(
      text: (suggestion?['packSize'] ?? '').toString(),
    );
    final mrpCtrl = TextEditingController(
      text: suggestion?['mrp'] != null ? suggestion!['mrp'].toString() : '',
    );
    final priceCtrl = TextEditingController(
      text: suggestion?['mrp'] != null ? suggestion!['mrp'].toString() : '',
    );
    final stockCtrl = TextEditingController(text: '20');
    final imageUrlCtrl = TextEditingController(
      text: (suggestion?['imageUrl'] ?? '').toString(),
    );
    var imageUrl = (suggestion?['imageUrl'] ?? '').toString().trim();
    var imageBusy = false;
    var autoTriggered = false;
    List<String> candidates = [];
    Timer? nameDebounce;
    String? imageNote = imageUrl.isNotEmpty
        ? 'Original product photo loaded!'
        : null;
    var unit = (suggestion?['unit'] ?? 'pcs').toString();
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

          if (!autoTriggered &&
              imageUrl.isEmpty &&
              (initialBarcode.trim().isNotEmpty ||
                  nameCtrl.text.trim().isNotEmpty)) {
            autoTriggered = true;
            Future.microtask(runAutoFindImage);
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
                        const Text(
                          'Add New Product to Stock',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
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
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: barcodeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Barcode (EAN-13 / Code128)',
                            isDense: true,
                            border: OutlineInputBorder(),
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
                                    'Product Photo (Auto / File / URL)',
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
                    onChanged: (v) {
                      nameDebounce?.cancel();
                      if (imageUrl.isEmpty && v.trim().length >= 3) {
                        nameDebounce = Timer(
                          const Duration(milliseconds: 650),
                          () {
                            if (ctx.mounted && imageUrl.isEmpty) {
                              runAutoFindImage();
                            }
                          },
                        );
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Product Name * (Auto-finds photo as you type)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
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
                          decoration: const InputDecoration(
                            labelText: 'Pack / Size',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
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
                          decoration: const InputDecoration(
                            labelText: 'Selling Price ₹ *',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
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
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue:
                              ['pcs', 'kg', 'g', 'ltr', 'ml', 'box', 'pack']
                                      .contains(unit)
                                  ? unit
                                  : 'pcs',
                          decoration: const InputDecoration(
                            labelText: 'Unit',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            'pcs',
                            'kg',
                            'g',
                            'ltr',
                            'ml',
                            'box',
                            'pack',
                          ]
                              .map(
                                (u) => DropdownMenuItem(value: u, child: Text(u)),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) unit = v;
                          },
                        ),
                      ),
                    ],
                  ),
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
                                  'unit': unit,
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
    return Scaffold(
      backgroundColor: PosTheme.bg,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.primary,
        foregroundColor: Colors.white,
        onPressed: () => _showAddProductSheet(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add Product'),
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
                        onChanged: (_) {
                          _debounce?.cancel();
                          _debounce = Timer(
                            const Duration(milliseconds: 300),
                            _load,
                          );
                        },
                        decoration: InputDecoration(
                          hintText: 'Search stock item or barcode...',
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
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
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
                      ActionChip(
                        avatar: const Icon(
                          Icons.download_rounded,
                          size: 16,
                          color: PosTheme.emerald,
                        ),
                        label: const Text(
                          'Export Sheet',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: PosTheme.emerald,
                          ),
                        ),
                        onPressed: _openExportStockSheetModal,
                      ),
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
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 84),
                      itemCount: _products.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final p = _products[idx];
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
                                      '${p.barcode}  •  ${formatInr(p.sellingPrice)}  •  ${p.category}',
                                      style: const TextStyle(
                                        color: PosTheme.muted,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
