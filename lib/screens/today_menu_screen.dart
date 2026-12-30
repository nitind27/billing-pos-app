import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class TodayMenuController extends GetxController
    with GetSingleTickerProviderStateMixin {
  TodayMenuController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  late final TabController tabCtrl;
  final noteCtrl = TextEditingController();
  final searchCtrl = TextEditingController();

  List<PosProduct> products = [];
  Set<String> selectedIds = {};
  String mode = 'SELECTED';
  String catFilter = 'ALL';
  String fixedMenuUrl = '';
  String storeName = 'Restaurant';
  bool loading = true;
  bool saving = false;
  bool cloudSynced = false;

  @override
  void onInit() {
    super.onInit();
    tabCtrl = TabController(length: 2, vsync: this);
    storeName = session.store?.name ?? 'Restaurant';
    final storeId = session.store?.id ?? session.storeId ?? '';
    final base = session.serverUrl.replaceAll(RegExp(r'/+$'), '');
    fixedMenuUrl = '$base/menu/$storeId';
    load();
  }

  @override
  void onClose() {
    tabCtrl.dispose();
    noteCtrl.dispose();
    searchCtrl.dispose();
    super.onClose();
  }

  String get _prefsKey =>
      'today_menu_${session.store?.id ?? session.storeId ?? "default"}';

  void setMode(String value) {
    mode = value;
    update();
  }

  void setCatFilter(String value) {
    catFilter = value;
    update();
  }

  void selectAll() {
    mode = 'SELECTED';
    selectedIds = products.map((p) => p.id).toSet();
    update();
  }

  void clearSelection() {
    mode = 'SELECTED';
    selectedIds.clear();
    update();
  }

  void toggleProduct(String id, bool selected) {
    mode = 'SELECTED';
    if (selected) {
      selectedIds.add(id);
    } else {
      selectedIds.remove(id);
    }
    update();
  }

  Future<void> load() async {
    loading = true;
    update();
    try {
      final res = await posApi.fetchTodayMenu(session);
      if (isClosed) return;
      products = res.products;
      selectedIds = res.todayMenuIds.toSet();
      mode = res.todayMenuMode;
      noteCtrl.text = res.todayMenuNote;
      fixedMenuUrl = res.fixedMenuUrl;
      storeName = res.storeName;
      cloudSynced = true;
      update();
    } catch (_) {
      // Fallback gracefully to catalog + local prefs
      try {
        final prodsRes = await posApi.fetchProducts(
          session,
          limit: 250,
        );
        final prefs = await SharedPreferences.getInstance();
        final cached = prefs.getString(_prefsKey);
        Set<String> ids = {};
        String nextMode = 'SELECTED';
        String note = '';
        if (cached != null) {
          final m = jsonDecode(cached) as Map<String, dynamic>;
          ids = (m['ids'] is List ? m['ids'] as List : const [])
              .map((e) => e.toString())
              .toSet();
          nextMode = (m['mode'] ?? 'SELECTED').toString();
          note = (m['note'] ?? '').toString();
        }
        if (isClosed) return;
        products = prodsRes.products;
        selectedIds = ids;
        mode = nextMode;
        noteCtrl.text = note;
        cloudSynced = false;
        update();
      } catch (_) {
        // ignore
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> save() async {
    saving = true;
    update();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'ids': selectedIds.toList(),
          'mode': mode,
          'note': noteCtrl.text.trim(),
        }),
      );
      await posApi.saveTodayMenu(
        session,
        todayMenuIds: selectedIds.toList(),
        todayMenuMode: mode,
        todayMenuNote: noteCtrl.text.trim(),
      );
      if (isClosed) return;
      cloudSynced = true;
      update();
      AppToast.success(
        "Today's Menu saved! Same Fixed QR scan karne par aaj ka menu dikhega.",
      );
    } on PosApiException catch (e) {
      AppToast.error(e.message);
    } finally {
      if (!isClosed) {
        saving = false;
        update();
      }
    }
  }

  Future<void> printFixedQrPoster() async {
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
                storeName,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 22,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 16),
              pw.BarcodeWidget(
                barcode: pw.Barcode.qrCode(),
                data: fixedMenuUrl,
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
                fixedMenuUrl,
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey600),
              ),
            ],
          ),
        ),
      ),
    );
    await Printing.layoutPdf(
      name: '${storeName.replaceAll(" ", "_")}_Fixed_Menu_QR',
      onLayout: (_) => doc.save(),
    );
  }
}

class TodayMenuScreen extends StatelessWidget {
  const TodayMenuScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<TodayMenuController>(
      global: false,
      init: TodayMenuController(posApi: posApi, session: session),
      builder: (c) {
        final cats = [
          'ALL',
          ...{
            for (final p in c.products)
              if (p.category.trim().isNotEmpty) p.category.trim(),
          },
        ];
        final q = c.searchCtrl.text.trim().toLowerCase();
        final filtered = c.products.where((p) {
          if (c.catFilter != 'ALL' && p.category.trim() != c.catFilter) return false;
          if (q.isEmpty) return true;
          return p.name.toLowerCase().contains(q) ||
              p.category.toLowerCase().contains(q) ||
              (p.packSize ?? '').toLowerCase().contains(q);
        }).toList();

        final customerPreviewItems = c.mode == 'ALL'
            ? c.products
            : c.products.where((p) => c.selectedIds.contains(p.id)).toList();

        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            title: const Text("Today's Menu & Fixed QR"),
            actions: [
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedQrCode),
                tooltip: 'Print Fixed QR',
                onPressed: c.printFixedQrPoster,
              ),
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                onPressed: c.load,
              ),
            ],
            bottom: TabBar(
              controller: c.tabCtrl,
              indicatorColor: PosTheme.primaryBright,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              tabs: [
                Tab(text: "Build Today's Menu (${customerPreviewItems.length})"),
                const Tab(text: 'Fixed QR & Scan Preview'),
              ],
            ),
          ),
          body: c.loading
              ? const Center(child: CircularProgressIndicator())
              : TabBarView(
                  controller: c.tabCtrl,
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
                              if (!c.cloudSynced)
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
                                controller: c.noteCtrl,
                                decoration: const InputDecoration(
                                  labelText:
                                      "Today's Special / Timing Note (e.g. Gujarati Thali ₹160)",
                                  prefixIcon: AppIcon(HugeIcons.strokeRoundedSparkles, size: 18),
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: ChoiceChip(
                                      selected: c.mode == 'SELECTED',
                                      selectedColor: PosTheme.primary,
                                      checkmarkColor: Colors.white,
                                      label: Center(
                                        child: Text(
                                          'Selected (${c.selectedIds.length})',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: c.mode == 'SELECTED'
                                                ? Colors.white
                                                : PosTheme.ink,
                                          ),
                                        ),
                                      ),
                                      onSelected: (_) => c.setMode('SELECTED'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ChoiceChip(
                                      selected: c.mode == 'ALL',
                                      selectedColor: PosTheme.ink,
                                      checkmarkColor: Colors.white,
                                      label: Center(
                                        child: Text(
                                          'Full Menu (${c.products.length})',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: c.mode == 'ALL'
                                                ? Colors.white
                                                : PosTheme.ink,
                                          ),
                                        ),
                                      ),
                                      onSelected: (_) => c.setMode('ALL'),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: c.searchCtrl,
                                      onChanged: (_) => c.update(),
                                      decoration: const InputDecoration(
                                        hintText: 'Search dish or Fixed Thali...',
                                        prefixIcon: AppIcon(
                                          HugeIcons.strokeRoundedSearch01,
                                          size: 18,
                                        ),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  TextButton(
                                    onPressed: c.selectAll,
                                    child: const Text('All'),
                                  ),
                                  TextButton(
                                    onPressed: c.clearSelection,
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
                                    final cat = cats[i];
                                    return ChoiceChip(
                                      visualDensity: VisualDensity.compact,
                                      selected: c.catFilter == cat,
                                      label: Text(cat, style: const TextStyle(fontSize: 11)),
                                      onSelected: (_) => c.setCatFilter(cat),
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
                                  c.mode == 'ALL' || c.selectedIds.contains(p.id);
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
                                  onChanged: (v) => c.toggleProduct(p.id, v),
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
                              onPressed: c.saving ? null : c.save,
                              icon: const AppIcon(HugeIcons.strokeRoundedCheckmarkCircle02),
                              label: Text(
                                c.saving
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
                                c.storeName,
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
                                  data: c.fixedMenuUrl,
                                  size: 200,
                                  backgroundColor: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SelectableText(
                                c.fixedMenuUrl,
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
                                      onPressed: c.printFixedQrPoster,
                                      icon: const AppIcon(
                                        HugeIcons.strokeRoundedPrinter,
                                        size: 18,
                                      ),
                                      label: const Text('Print QR'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () {
                                        Clipboard.setData(
                                          ClipboardData(text: c.fixedMenuUrl),
                                        );
                                        AppToast.show('Fixed Menu QR Link copied!');
                                      },
                                      icon: const AppIcon(
                                        HugeIcons.strokeRoundedCopy01,
                                        size: 18,
                                      ),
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
                                    final uri = Uri.tryParse(c.fixedMenuUrl);
                                    if (uri != null) {
                                      await launchUrl(
                                        uri,
                                        mode: LaunchMode.externalApplication,
                                      );
                                    }
                                  },
                                  icon: const AppIcon(
                                    HugeIcons.strokeRoundedLinkSquare02,
                                    size: 17,
                                  ),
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
                        if (c.noteCtrl.text.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: PosTheme.amberSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '✨ ${c.noteCtrl.text.trim()}',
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
      },
    );
  }
}