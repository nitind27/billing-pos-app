import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class RecipesController extends GetxController {
  RecipesController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  List<Map<String, dynamic>> recipes = [];
  List<Map<String, dynamic>> products = [];
  bool loading = true;
  String? error;

  String? finishedId;
  String? rawId;
  final TextEditingController qtyCtrl = TextEditingController(text: '0.100');
  String unit = 'kg';
  bool saving = false;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  @override
  void onClose() {
    qtyCtrl.dispose();
    super.onClose();
  }

  void setFinishedId(String? id) {
    finishedId = id;
    update();
  }

  void setRawId(String? id) {
    rawId = id;
    update();
  }

  void setUnit(String newUnit) {
    unit = newUnit;
    update();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    update();
    try {
      final data = await posApi.fetchRecipes(session);
      if (isClosed) return;
      recipes = data.recipes;
      products = data.products;
      if (finishedId == null && products.isNotEmpty) {
        finishedId = products.first['id']?.toString();
      }
      if (rawId == null && products.length > 1) {
        rawId = products[1]['id']?.toString();
      } else if (rawId == null && products.isNotEmpty) {
        rawId = products.first['id']?.toString();
      }
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to load recipes & BOM.';
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> saveRecipe() async {
    if (finishedId == null || rawId == null) return;
    final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) {
      AppToast.error('Valid ingredient qty enter karein.');
      return;
    }
    saving = true;
    update();
    try {
      await posApi.saveRecipe(
        session,
        finishedProductId: finishedId!,
        rawProductId: rawId!,
        rawQtyPerUnit: qty,
        unit: unit,
      );
      if (!isClosed) {
        AppToast.success('Recipe / Raw Material link saved!');
      }
      await load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      if (!isClosed) {
        saving = false;
        update();
      }
    }
  }

  Future<void> deleteRecipe(String id) async {
    await posApi.deleteRecipe(session, id);
    await load();
  }
}

class RecipesScreen extends StatelessWidget {
  const RecipesScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    final feat = session.store?.features ?? const CategoryFeaturesModel();
    if (!feat.enableRecipes) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Recipes & BOM'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Recipes & BOM module is disabled for this store by Super Admin.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return GetBuilder<RecipesController>(
      global: false,
      init: RecipesController(posApi: posApi, session: session),
      builder: (c) => Scaffold(
        backgroundColor: PosTheme.bg,
        appBar: AppBar(
          title: const Text('Recipes & BOM Costing'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
          actions: [
            IconButton(
              icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
              onPressed: c.load,
            ),
          ],
        ),
        body: c.loading
            ? const Center(child: CircularProgressIndicator())
            : c.error != null
            ? Center(child: Text(c.error!))
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: PosTheme.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Map Dish to Raw Ingredient',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: c.finishedId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Finished Dish / Menu Item',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: c.products
                              .map(
                                (p) => DropdownMenuItem<String>(
                                  value: p['id'].toString(),
                                  child: Text(
                                    '${p['name']} (${formatInr(toDouble(p['sellingPrice']))})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: c.setFinishedId,
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: c.rawId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Raw Material / Ingredient',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: c.products
                              .map(
                                (p) => DropdownMenuItem<String>(
                                  value: p['id'].toString(),
                                  child: Text(
                                    '${p['name']} (${toDouble(p['stockQty'])} ${p['unit']})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: c.setRawId,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: c.qtyCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Qty per 1 Dish',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: c.unit,
                                decoration: const InputDecoration(
                                  labelText: 'Unit',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: ['kg', 'gm', 'ltr', 'ml', 'pcs']
                                    .map(
                                      (u) => DropdownMenuItem(
                                        value: u,
                                        child: Text(u),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) => c.setUnit(v ?? 'kg'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: c.saving ? null : c.saveRecipe,
                          icon: const AppIcon(HugeIcons.strokeRoundedLink02),
                          label: Text(
                            c.saving ? 'Saving...' : 'Save Recipe Link',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'LINKED RECIPES (${c.recipes.length})',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: PosTheme.muted,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (c.recipes.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: const Text(
                        'Abhi koi dish-to-ingredient recipe link add nahi hai.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: PosTheme.muted),
                      ),
                    )
                  else
                    ...c.recipes.map((r) {
                      final rawQty = toDouble(r['rawQtyPerUnit']);
                      final rawCost = toDouble(r['rawCostPrice']);
                      final ingCost = rawQty * rawCost;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: PosTheme.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (r['finishedProductName'] ?? '').toString(),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Uses $rawQty ${r['unit']} of ${r['rawProductName']} • Cost: ${formatInr(ingCost)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: PosTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const AppIcon(
                                HugeIcons.strokeRoundedDelete02,
                                color: PosTheme.danger,
                              ),
                              onPressed: () =>
                                  c.deleteRecipe(r['id'].toString()),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
      ),
    );
  }
}
