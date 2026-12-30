import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/product_thumbnail.dart';

class HospitalityMenuFormScreen extends StatefulWidget {
  const HospitalityMenuFormScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.existingProducts,
    this.editing,
    this.initialTab = 0,
  });

  final PosApi posApi;
  final UserSession session;
  final List<PosProduct> existingProducts;
  final PosProduct? editing;
  final int initialTab;

  @override
  State<HospitalityMenuFormScreen> createState() =>
      _HospitalityMenuFormScreenState();
}

class _HospitalityMenuFormScreenState extends State<HospitalityMenuFormScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _catCtrl;
  late final TextEditingController _packCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _halfPriceCtrl;
  late final TextEditingController _fullPriceCtrl;
  late final TextEditingController _customThaliCtrl;
  late final TextEditingController _menuSearchCtrl;

  late int _tab;
  bool _halfFullMode = false;
  bool _showMore = false;
  late String _foodType;
  late String _unit;
  late double _gstRate;
  late String _imageUrl;
  bool _imageBusy = false;
  bool _saving = false;
  String? _formErr;
  final List<String> _thaliSelectedItems = [];
  final List<String> _addedCategories = [];

  static const _thaliQuickChips = [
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

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    final preset = VerticalCategoryPreset.forStore(widget.session.store);
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _catCtrl = TextEditingController(
      text: e?.category.isNotEmpty == true ? e!.category : preset.categories.first,
    );
    _packCtrl = TextEditingController(text: e?.packSize ?? '');
    _priceCtrl = TextEditingController(
      text: e != null ? e.sellingPrice.toStringAsFixed(0) : '',
    );
    _halfPriceCtrl = TextEditingController();
    _fullPriceCtrl = TextEditingController();
    _customThaliCtrl = TextEditingController();
    _menuSearchCtrl = TextEditingController();

    _tab = (e != null &&
            (e.unit == 'thali' ||
                e.unit == 'combo' ||
                (e.packSize ?? '').toLowerCase().contains('thali')))
        ? 1
        : widget.initialTab;
    _foodType = (e?.color?.isNotEmpty == true ? e!.color! : 'Veg');
    _unit = e?.unit ?? (_tab == 1 ? 'thali' : 'plate');
    _gstRate = e?.gstRate ?? 5.0;
    _imageUrl = e?.imageUrl ?? '';

    if (e?.packSize?.isNotEmpty == true && _tab == 1) {
      _thaliSelectedItems.addAll(
        e!.packSize!
            .split('+')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty),
      );
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _catCtrl.dispose();
    _packCtrl.dispose();
    _priceCtrl.dispose();
    _halfPriceCtrl.dispose();
    _fullPriceCtrl.dispose();
    _customThaliCtrl.dispose();
    _menuSearchCtrl.dispose();
    super.dispose();
  }

  void _syncThaliPack() {
    _packCtrl.text = _thaliSelectedItems.join(' + ');
  }

  void _addThaliItem(String item) {
    final value = item.trim();
    if (value.isEmpty) return;
    setState(() {
      if (!_thaliSelectedItems.contains(value)) {
        _thaliSelectedItems.add(value);
      }
      _syncThaliPack();
    });
  }

  Future<void> _runAutoImage() async {
    final nm = _nameCtrl.text.trim();
    if (nm.isEmpty) {
      setState(() => _formErr = 'Pehle dish ya thali ka naam likhein.');
      return;
    }
    setState(() {
      _imageBusy = true;
      _formErr = null;
    });
    try {
      final res = await widget.posApi.searchProductImageWithCandidates(
        widget.session,
        query: nm,
      );
      if (mounted && res.imageUrl != null) {
        setState(() => _imageUrl = res.imageUrl!);
      }
    } finally {
      if (mounted) setState(() => _imageBusy = false);
    }
  }

  Future<void> _pickDishPhoto(ImageSource src) async {
    final picked = await ImagePicker().pickImage(source: src, imageQuality: 82);
    if (picked == null || !mounted) return;
    setState(() {
      _imageBusy = true;
      _formErr = null;
    });
    try {
      final uploaded = await widget.posApi.uploadProductImageFile(
        widget.session,
        picked.path,
        name: _nameCtrl.text.trim(),
      );
      if (mounted) setState(() => _imageUrl = uploaded);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _formErr = e.message);
    } finally {
      if (mounted) setState(() => _imageBusy = false);
    }
  }

  Future<void> _openAddCategoryDialog() async {
    final addCtrl = TextEditingController();
    final added = await showDialog<String>(
      context: context,
      builder: (dctx) => AlertDialog(
        title: const Text(
          'Add Category',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: addCtrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            hintText: 'e.g. Sabzi, Lassi, Combos',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dctx, addCtrl.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    addCtrl.dispose();
    if (added == null || added.isEmpty || !mounted) return;
    setState(() {
      if (!_addedCategories.contains(added)) {
        _addedCategories.add(added);
      }
      _catCtrl.text = added;
    });
    try {
      await widget.posApi.addCustomCategory(widget.session, added);
    } catch (_) {}
  }

  Future<void> _save() async {
    final baseName = _nameCtrl.text.trim();
    if (baseName.isEmpty) {
      setState(() => _formErr = 'Dish ya Thali ka naam likhein.');
      return;
    }
    if (_tab == 1 && _thaliSelectedItems.isEmpty && _packCtrl.text.trim().isEmpty) {
      setState(() => _formErr = 'Thali me kam se kam ek item add karein.');
      return;
    }
    if (_tab == 1) _syncThaliPack();

    setState(() {
      _saving = true;
      _formErr = null;
    });

    try {
      final e = widget.editing;
      final cat = _catCtrl.text.trim().isEmpty ? 'Main Course' : _catCtrl.text.trim();
      if (e != null) {
        final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
        if (price <= 0) {
          setState(() {
            _saving = false;
            _formErr = 'Valid selling price ₹ daalein.';
          });
          return;
        }
        final updated = await widget.posApi.updateProduct(
          widget.session,
          e.id,
          {
            'name': baseName,
            'category': cat,
            'packSize': _packCtrl.text.trim(),
            'color': _foodType,
            'unit': _unit,
            'gstRate': _gstRate,
            'mrp': price,
            'sellingPrice': price,
            if (_imageUrl.trim().isNotEmpty) 'imageUrl': _imageUrl.trim(),
          },
        );
        if (!mounted) return;
        AppToast.success('${updated.name} updated ✓');
        Navigator.pop(context, true);
      } else if (_tab == 0 && _halfFullMode) {
        final hp = double.tryParse(_halfPriceCtrl.text.trim()) ?? 0;
        final fp = double.tryParse(_fullPriceCtrl.text.trim()) ?? 0;
        if (hp <= 0 || fp <= 0) {
          setState(() {
            _saving = false;
            _formErr = 'Half aur Full dono ka price daalein.';
          });
          return;
        }
        await widget.posApi.createProduct(widget.session, {
          'name': '$baseName (Half)',
          'category': cat,
          'packSize': 'Half Plate',
          'color': _foodType,
          'unit': 'half',
          'gstRate': _gstRate,
          if (_imageUrl.trim().isNotEmpty) 'imageUrl': _imageUrl.trim(),
          'mrp': hp,
          'sellingPrice': hp,
          'stockQty': 999,
          'lowStockAt': 0,
        });
        await widget.posApi.createProduct(widget.session, {
          'name': '$baseName (Full)',
          'category': cat,
          'packSize': 'Full Plate',
          'color': _foodType,
          'unit': 'full',
          'gstRate': _gstRate,
          if (_imageUrl.trim().isNotEmpty) 'imageUrl': _imageUrl.trim(),
          'mrp': fp,
          'sellingPrice': fp,
          'stockQty': 999,
          'lowStockAt': 0,
        });
        if (!mounted) return;
        AppToast.success('Added $baseName (Half & Full) to Menu ✓');
        Navigator.pop(context, true);
      } else {
        final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;
        if (price <= 0) {
          setState(() {
            _saving = false;
            _formErr = 'Valid selling price ₹ daalein.';
          });
          return;
        }
        final created = await widget.posApi.createProduct(widget.session, {
          'name': baseName,
          'category': cat,
          'packSize': _packCtrl.text.trim(),
          'color': _foodType,
          'unit': _unit,
          'gstRate': _gstRate,
          if (_imageUrl.trim().isNotEmpty) 'imageUrl': _imageUrl.trim(),
          'mrp': price,
          'sellingPrice': price,
          'stockQty': 999,
          'lowStockAt': 0,
        });
        if (!mounted) return;
        AppToast.success('Added ${created.name} to Menu ✓');
        Navigator.pop(context, true);
      }
    } on PosApiException catch (ex) {
      if (mounted) {
        setState(() {
          _saving = false;
          _formErr = ex.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _formErr = 'Menu item save nahi ho paya. Dobara try karein.';
        });
      }
    }
  }

  InputDecoration _field(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.editing != null;
    final preset = VerticalCategoryPreset.forStore(widget.session.store);
    final allCats = {
      ...preset.categories,
      ..._addedCategories,
      ...widget.existingProducts
          .map((p) => p.category.trim())
          .where((c) => c.isNotEmpty),
      if (_catCtrl.text.trim().isNotEmpty) _catCtrl.text.trim(),
    }.toList();

    final menuQuery = _menuSearchCtrl.text.trim().toLowerCase();
    final menuChoices = widget.existingProducts
        .where((p) => p.unit != 'thali' && p.unit != 'combo')
        .where((p) =>
            menuQuery.isEmpty ||
            p.name.toLowerCase().contains(menuQuery) ||
            p.category.toLowerCase().contains(menuQuery))
        .take(12)
        .toList();

    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          isEdit
              ? 'Edit Menu Item'
              : (_tab == 1 ? 'Add Thali / Combo' : 'Add Dish'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        children: [
          if (!isEdit)
            Row(
              children: [
                Expanded(
                  child: _TypeCard(
                    title: 'Single Dish',
                    subtitle: 'Chai, roti, sabzi, drink',
                    selected: _tab == 0,
                    onTap: () => setState(() {
                      _tab = 0;
                      if (_unit == 'thali' || _unit == 'combo') _unit = 'plate';
                    }),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _TypeCard(
                    title: 'Thali / Combo',
                    subtitle: 'Fix items + extra add',
                    selected: _tab == 1,
                    onTap: () => setState(() {
                      _tab = 1;
                      _halfFullMode = false;
                      _unit = 'thali';
                      if (_catCtrl.text.trim().isEmpty) _catCtrl.text = 'Thali';
                    }),
                  ),
                ),
              ],
            ),
          if (!isEdit) const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE8EDF3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _tab == 1 ? 'Thali details' : 'Dish details',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  _tab == 1
                      ? 'Naam, price likhein. Neeche items add karein.'
                      : 'Sirf naam, price aur category. Photo optional hai.',
                  style: const TextStyle(fontSize: 12, color: PosTheme.muted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: _field(
                    _tab == 1 ? 'Thali name *' : 'Dish name *',
                    hint: _tab == 1 ? 'e.g. Special Thali' : 'e.g. Masala Chai',
                  ),
                ),
                const SizedBox(height: 10),
                if (_tab == 0 && _halfFullMode && !isEdit)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _halfPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: _field('Half price ₹ *'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _fullPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: _field('Full price ₹ *'),
                        ),
                      ),
                    ],
                  )
                else
                  TextField(
                    controller: _priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: _field(
                      _tab == 1 ? 'Thali price ₹ *' : 'Selling price ₹ *',
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(_catCtrl.text.trim()),
                        initialValue: allCats.contains(_catCtrl.text.trim())
                            ? _catCtrl.text.trim()
                            : (allCats.isEmpty ? null : allCats.first),
                        isExpanded: true,
                        decoration: _field('Category *'),
                        items: allCats
                            .map(
                              (c) => DropdownMenuItem(value: c, child: Text(c)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _catCtrl.text = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: _openAddCategoryDialog,
                        child: const Text('New'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Diet',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PosTheme.slate),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _DietTile(label: 'Veg', selected: _foodType == 'Veg', color: const Color(0xFF16A34A), onTap: () => setState(() => _foodType = 'Veg')),
                    const SizedBox(width: 6),
                    _DietTile(label: 'Jain', selected: _foodType == 'Jain', color: const Color(0xFF0D9488), onTap: () => setState(() => _foodType = 'Jain')),
                    const SizedBox(width: 6),
                    _DietTile(label: 'Egg', selected: _foodType == 'Egg', color: const Color(0xFFD97706), onTap: () => setState(() => _foodType = 'Egg')),
                    const SizedBox(width: 6),
                    _DietTile(label: 'Non-Veg', selected: _foodType == 'Non-Veg', color: const Color(0xFFDC2626), onTap: () => setState(() => _foodType = 'Non-Veg')),
                  ],
                ),
              ],
            ),
          ),
          if (_tab == 1) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE8EDF3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Thali items (${_thaliSelectedItems.length})',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Jo add hoga woh neeche list me dikhega. Extra item bhi add kar sakte ho.',
                    style: TextStyle(fontSize: 12, color: PosTheme.muted),
                  ),
                  const SizedBox(height: 10),
                  if (_thaliSelectedItems.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        'Abhi koi item nahi hai. Quick add, menu, ya extra item se add karein.',
                        style: TextStyle(fontSize: 12, color: PosTheme.muted),
                      ),
                    )
                  else
                    ..._thaliSelectedItems.asMap().entries.map((entry) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PosTheme.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 22,
                              height: 22,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: PosTheme.ink,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                '${entry.key + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                entry.value,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                setState(() {
                                  _thaliSelectedItems.removeAt(entry.key);
                                  _syncThaliPack();
                                });
                              },
                              icon: const AppIcon(
                                HugeIcons.strokeRoundedCancel01,
                                size: 16,
                                color: PosTheme.danger,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  const SizedBox(height: 8),
                  const Text(
                    'Quick add',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: PosTheme.slate),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _thaliQuickChips.map((item) {
                      final picked = _thaliSelectedItems.contains(item);
                      return ActionChip(
                        label: Text(picked ? item : '+ $item'),
                        onPressed: picked
                            ? () {
                                setState(() {
                                  _thaliSelectedItems.remove(item);
                                  _syncThaliPack();
                                });
                              }
                            : () => _addThaliItem(item),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _menuSearchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: _field('Add from menu', hint: 'Search dish name'),
                  ),
                  const SizedBox(height: 8),
                  ...menuChoices.map((p) {
                    final picked = _thaliSelectedItems.contains(p.name);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      subtitle: Text('${p.category}  ·  ${formatInr(p.sellingPrice)}', style: const TextStyle(fontSize: 11)),
                      trailing: TextButton(
                        onPressed: picked
                            ? null
                            : () => _addThaliItem(p.name),
                        child: Text(picked ? 'Added' : 'Add'),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _customThaliCtrl,
                          decoration: _field('Extra item', hint: 'e.g. 2 Butter Naan'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () {
                          _addThaliItem(_customThaliCtrl.text);
                          _customThaliCtrl.clear();
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE8EDF3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    ProductThumbnail(
                      serverUrl: widget.session.serverUrl,
                      imageUrl: _imageUrl,
                      size: 56,
                      borderRadius: 12,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Photo optional',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (_imageBusy)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _imageBusy ? null : _runAutoImage,
                      child: const Text('Auto Photo'),
                    ),
                    OutlinedButton(
                      onPressed: _imageBusy ? null : () => _pickDishPhoto(ImageSource.gallery),
                      child: const Text('Gallery'),
                    ),
                    OutlinedButton(
                      onPressed: _imageBusy ? null : () => _pickDishPhoto(ImageSource.camera),
                      child: const Text('Camera'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => setState(() => _showMore = !_showMore),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Text(
                          _showMore ? 'Hide extra options' : 'More options (GST, unit, half/full)',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                        const Spacer(),
                        AppIcon(
                          _showMore
                              ? HugeIcons.strokeRoundedArrowUp01
                              : HugeIcons.strokeRoundedArrowDown01,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_showMore) ...[
                  if (!isEdit && _tab == 0)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Half & Full alag price',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                      value: _halfFullMode,
                      onChanged: (v) => setState(() => _halfFullMode = v),
                    ),
                  if (_tab == 0 && !_halfFullMode) ...[
                    const SizedBox(height: 6),
                    TextField(
                      controller: _packCtrl,
                      decoration: _field('Size / note', hint: 'e.g. 250ml'),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: const ['plate', 'pcs', 'cup', 'glass', 'bowl', 'half', 'full']
                          .map(
                            (u) => ChoiceChip(
                              label: Text(u),
                              selected: _unit == u,
                              onSelected: (_) => setState(() => _unit = u),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: const [0.0, 5.0, 12.0, 18.0]
                        .map(
                          (g) => ChoiceChip(
                            label: Text('${g.toInt()}% GST'),
                            selected: _gstRate == g,
                            onSelected: (_) => setState(() => _gstRate = g),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
          if (_formErr != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _formErr!,
                style: const TextStyle(
                  color: PosTheme.danger,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          color: Colors.white,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: PosTheme.emerald,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _saving ? null : _save,
            child: Text(
              _saving
                  ? 'Saving...'
                  : isEdit
                  ? 'Update Item'
                  : (_tab == 1 ? 'Save Thali' : 'Save Dish'),
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
            ),
          ),
        ),
      ),
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? PosTheme.ink : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? PosTheme.ink : PosTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
                color: selected ? Colors.white : PosTheme.ink,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: selected ? Colors.white70 : PosTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DietTile extends StatelessWidget {
  const _DietTile({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? color : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? color : PosTheme.border),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : PosTheme.ink,
            ),
          ),
        ),
      ),
    );
  }
}
