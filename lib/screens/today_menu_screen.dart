import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class TodayMenuScreen extends StatefulWidget {
  const TodayMenuScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<TodayMenuScreen> createState() => _TodayMenuScreenState();
}

class _TodayMenuScreenState extends State<TodayMenuScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _noteCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();

  List<PosProduct> _products = [];
  Set<String> _selectedIds = {};
  String _mode = 'SELECTED';
  String _catFilter = 'ALL';
  String _fixedMenuUrl = '';
  String _storeName = 'Restaurant';
  bool _loading = true;
  bool _saving = false;
  bool _cloudSynced = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _storeName = widget.session.store?.name ?? 'Restaurant';
    final storeId = widget.session.store?.id ?? widget.session.storeId ?? '';
    final base = widget.session.serverUrl.replaceAll(RegExp(r'/+$'), '');
    _fixedMenuUrl = '$base/menu/$storeId';
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _noteCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String get _prefsKey =>
      'today_menu_${widget.session.store?.id ?? widget.session.storeId ?? "default"}';

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.posApi.fetchTodayMenu(widget.session);
      if (!mounted) return;
      setState(() {
        _products = res.products;
        _selectedIds = res.todayMenuIds.toSet();
        _mode = res.todayMenuMode;
        _noteCtrl.text = res.todayMenuNote;
        _fixedMenuUrl = res.fixedMenuUrl;
        _storeName = res.storeName;
        _cloudSynced = true;
      });
    } catch (_) {
      // Fallback gracefully to catalog + local prefs
      try {
        final prodsRes = await widget.posApi.fetchProducts(
          widget.session,
          limit: 250,
        );
        final prefs = await SharedPreferences.getInstance();
        final cached = prefs.getString(_prefsKey);
        Set<String> ids = {};
        String mode = 'SELECTED';
        String note = '';
        if (cached != null) {
          final m = jsonDecode(cached) as Map<String, dynamic>;
          ids = (m['ids'] is List ? m['ids'] as List : const [])
              .map((e) => e.toString())
              .toSet();
          mode = (m['mode'] ?? 'SELECTED').toString();
          note = (m['note'] ?? '').toString();
        }
        if (!mounted) return;
        setState(() {
          _products = prodsRes.products;
          _selectedIds = ids;
          _mode = mode;
          _noteCtrl.text = note;
          _cloudSynced = false;
        });
      } catch (_) {
        // ignore
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'ids': _selectedIds.toList(),
          'mode': _mode,
          'note': _noteCtrl.text.trim(),
        }),
      );
      await widget.posApi.saveTodayMenu(
        widget.session,
        todayMenuIds: _selectedIds.toList(),
        todayMenuMode: _mode,
        todayMenuNote: _noteCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() => _cloudSynced = true);
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "Today's Menu saved! Same Fixed QR scan karne par aaj ka menu dikhega.",
          ),
          backgroundColor: PosTheme.emerald,
        ),
      );
    } on PosApiException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printFixedQrPoster() async {
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.all(20),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(width: 2, color: PdfColors.black),
            borderRadius: pw.BorderRadius.circular(14),
          ),
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                decoration: pw.BoxDecoration(
                  color: PdfColors.green800,
                  borderRadius: pw.BorderRadius.circular(20),
                ),
                child: pw.Text(
                  "SCAN FOR TODAY'S SPECIAL MENU",
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Text(
                _storeName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 16),
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: _fixedMenuUrl,
                width: 200,
                height: 200,
              ),
              pw.SizedBox(height: 14),
              pw.Text(
                'Point your phone camera to see daily fresh menu, Fixed Thalis & prices.',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
              ),
              pw.SizedBox(height: 8),
              pw.Text(
                _fixedMenuUrl,
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
              ),
            ],
          ),
        ),
      ),
    );
    await Printing.layoutPdf(
      name: '${_storeName.replaceAll(" ", "_")}_Fixed_Menu_QR',
      onLayout: (_) => doc.save(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cats = [
      'ALL',
      ...{
        for (final p in _products)
          if (p.category.trim().isNotEmpty) p.category.trim(),
      },
    ];
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _products.where((p) {
      if (_catFilter != 'ALL' && p.category.trim() != _catFilter) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q) ||
          (p.packSize ?? '').toLowerCase().contains(q);
    }).toList();

    final customerPreviewItems = _mode == 'ALL'
        ? _products
        : _products.where((p) => _selectedIds.contains(p.id)).toList();

    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text("Today's Menu & Fixed QR"),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_2_rounded),
            tooltip: 'Print Fixed QR',
            onPressed: _printFixedQrPoster,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _load,
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: PosTheme.primaryBright,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: [
            Tab(text: "Build Today's Menu (${customerPreviewItems.length})"),
            const Tab(text: 'Fixed QR & Scan Preview'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabCtrl,
              children: [
                // Tab 1: Builder
                Column(
                  children: [
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!_cloudSynced)
                            Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: PosTheme.amberSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Saved locally — deploy latest Web POS API to sync live QR online.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: PosTheme.amber,
                                ),
                              ),
                            ),
                          TextField(
                            controller: _noteCtrl,
                            decoration: const InputDecoration(
                              labelText:
                                  "Today's Special / Timing Note (e.g. Gujarati Thali ₹160)",
                              prefixIcon: Icon(Icons.auto_awesome_rounded, size: 18),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ChoiceChip(
                                  selected: _mode == 'SELECTED',
                                  selectedColor: PosTheme.primary,
                                  label: Center(
                                    child: Text(
                                      'Selected (${_selectedIds.length})',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: _mode == 'SELECTED'
                                            ? Colors.white
                                            : PosTheme.ink,
                                      ),
                                    ),
                                  ),
                                  onSelected: (_) =>
                                      setState(() => _mode = 'SELECTED'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ChoiceChip(
                                  selected: _mode == 'ALL',
                                  selectedColor: PosTheme.ink,
                                  label: Center(
                                    child: Text(
                                      'Full Menu (${_products.length})',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: _mode == 'ALL'
                                            ? Colors.white
                                            : PosTheme.ink,
                                      ),
                                    ),
                                  ),
                                  onSelected: (_) =>
                                      setState(() => _mode = 'ALL'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    hintText: 'Search dish or Fixed Thali...',
                                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                onPressed: () => setState(() {
                                  _mode = 'SELECTED';
                                  _selectedIds = _products.map((p) => p.id).toSet();
                                }),
                                child: const Text('All'),
                              ),
                              TextButton(
                                onPressed: () => setState(() {
                                  _mode = 'SELECTED';
                                  _selectedIds.clear();
                                }),
                                child: const Text('Clear'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 32,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: cats.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 6),
                              itemBuilder: (_, i) {
                                final c = cats[i];
                                return ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  selected: _catFilter == c,
                                  label: Text(c, style: const TextStyle(fontSize: 11)),
                                  onSelected: (_) => setState(() => _catFilter = c),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 80),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, i) {
                          final p = filtered[i];
                          final onToday =
                              _mode == 'ALL' || _selectedIds.contains(p.id);
                          return Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: onToday ? PosTheme.emerald : PosTheme.border,
                              ),
                            ),
                            child: SwitchListTile(
                              dense: true,
                              value: onToday,
                              activeThumbColor: PosTheme.emerald,
                              title: Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                '${p.category} · ${formatInr(p.sellingPrice)} / ${p.unit}${p.packSize?.isNotEmpty == true ? " · ${p.packSize}" : ""}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: PosTheme.muted,
                                ),
                              ),
                              onChanged: (v) {
                                setState(() {
                                  _mode = 'SELECTED';
                                  if (v) {
                                    _selectedIds.add(p.id);
                                  } else {
                                    _selectedIds.remove(p.id);
                                  }
                                });
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.emerald,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          onPressed: _saving ? null : _save,
                          icon: const Icon(Icons.check_circle_rounded),
                          label: Text(
                            _saving
                                ? 'Saving Today Menu...'
                                : "Save Today's Menu (${customerPreviewItems.length} Dishes)",
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Tab 2: Fixed QR + Live Preview
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: PosTheme.ink, width: 1.5),
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: PosTheme.emeraldSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'FIXED TABLE / COUNTER QR (PRINT ONCE)',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: PosTheme.emerald,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _storeName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: PosTheme.border),
                            ),
                            child: QrImageView(
                              data: _fixedMenuUrl,
                              size: 200,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SelectableText(
                            _fixedMenuUrl,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: PosTheme.slate,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Yeh QR fix hai — ek baar print kar ke table par rakh dein. Roz jo menu save karenge scan karte hi wahi dikhega!',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11.5, color: PosTheme.muted),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: PosTheme.ink,
                                  ),
                                  onPressed: _printFixedQrPoster,
                                  icon: const Icon(Icons.print_rounded, size: 18),
                                  label: const Text('Print QR'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: _fixedMenuUrl),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Fixed Menu QR Link copied!'),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.copy_rounded, size: 18),
                                  label: const Text('Copy Link'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final uri = Uri.tryParse(_fixedMenuUrl);
                                if (uri != null) {
                                  await launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              },
                              icon: const Icon(Icons.open_in_new_rounded, size: 17),
                              label: const Text('Open Customer Scan Page in Browser'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      "CUSTOMER SCAN PREVIEW (${customerPreviewItems.length} DISHES TODAY)",
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: PosTheme.slate,
                      ),
                    ),
                    if (_noteCtrl.text.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PosTheme.amberSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '✨ ${_noteCtrl.text.trim()}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    ...customerPreviewItems.map(
                      (p) => Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PosTheme.border),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  Text(
                                    '${p.category}${p.packSize?.isNotEmpty == true ? " · ${p.packSize}" : ""}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: PosTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              '${formatInr(p.sellingPrice)} / ${p.unit}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: PosTheme.emerald,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
