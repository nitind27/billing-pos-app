import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  List<Map<String, dynamic>> _recipes = [];
  List<Map<String, dynamic>> _products = [];
  bool _loading = true;
  String? _error;

  String? _finishedId;
  String? _rawId;
  final TextEditingController _qtyCtrl = TextEditingController(text: '0.100');
  String _unit = 'kg';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.posApi.fetchRecipes(widget.session);
      if (!mounted) return;
      setState(() {
        _recipes = data.recipes;
        _products = data.products;
        if (_finishedId == null && _products.isNotEmpty) {
          _finishedId = _products.first['id']?.toString();
        }
        if (_rawId == null && _products.length > 1) {
          _rawId = _products[1]['id']?.toString();
        } else if (_rawId == null && _products.isNotEmpty) {
          _rawId = _products.first['id']?.toString();
        }
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load recipes & BOM.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveRecipe() async {
    if (_finishedId == null || _rawId == null) return;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0;
    if (qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Valid ingredient qty enter karein.'), backgroundColor: PosTheme.danger),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.posApi.saveRecipe(
        widget.session,
        finishedProductId: _finishedId!,
        rawProductId: _rawId!,
        rawQtyPerUnit: qty,
        unit: _unit,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recipe / Raw Material link saved!'), backgroundColor: PosTheme.emerald),
        );
      }
      await _load();
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final feat = widget.session.store?.features ?? const CategoryFeaturesModel();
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
            child: Text('Recipes & BOM module is disabled for this store by Super Admin.',
                textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        title: const Text('Recipes & BOM Costing'),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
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
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _finishedId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Finished Dish / Menu Item',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _products
                            .map((p) => DropdownMenuItem<String>(
                                  value: p['id'].toString(),
                                  child: Text('${p['name']} (${formatInr(toDouble(p['sellingPrice']))})',
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _finishedId = v),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: _rawId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Raw Material / Ingredient',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _products
                            .map((p) => DropdownMenuItem<String>(
                                  value: p['id'].toString(),
                                  child: Text('${p['name']} (${toDouble(p['stockQty'])} ${p['unit']})',
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) => setState(() => _rawId = v),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _qtyCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                              initialValue: _unit,
                              decoration: const InputDecoration(
                                labelText: 'Unit',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: ['kg', 'gm', 'ltr', 'ml', 'pcs']
                                  .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                                  .toList(),
                              onChanged: (v) => setState(() => _unit = v ?? 'kg'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _saving ? null : _saveRecipe,
                        icon: const Icon(Icons.add_link_rounded),
                        label: Text(_saving ? 'Saving...' : 'Save Recipe Link'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'LINKED RECIPES (${_recipes.length})',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: PosTheme.muted,
                    letterSpacing: 0.8,
                  ),
                ),
                const SizedBox(height: 8),
                if (_recipes.isEmpty)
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
                  ..._recipes.map((r) {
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
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Uses $rawQty ${r['unit']} of ${r['rawProductName']} • Cost: ${formatInr(ingCost)}',
                                  style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, color: PosTheme.danger),
                            onPressed: () async {
                              await widget.posApi.deleteRecipe(widget.session, r['id'].toString());
                              _load();
                            },
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
    );
  }
}
