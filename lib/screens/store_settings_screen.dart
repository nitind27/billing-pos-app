import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class StoreSettingsScreen extends StatefulWidget {
  const StoreSettingsScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile> onStoreUpdated;

  @override
  State<StoreSettingsScreen> createState() => _StoreSettingsScreenState();
}

class _StoreSettingsScreenState extends State<StoreSettingsScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _upiIdCtrl;
  late final TextEditingController _upiNameCtrl;
  late final TextEditingController _footerCtrl;

  late bool _gstEnabled;
  late bool _taxInclusive;
  late bool _showUpiQrOnScanner;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final s = widget.session.store;
    _nameCtrl = TextEditingController(text: s?.name ?? '');
    _phoneCtrl = TextEditingController(text: s?.phone ?? '');
    _addressCtrl = TextEditingController(text: s?.address ?? '');
    _gstinCtrl = TextEditingController(text: s?.gstin ?? '');
    _upiIdCtrl = TextEditingController(text: s?.upiId ?? '');
    _upiNameCtrl = TextEditingController(text: s?.upiName ?? s?.name ?? '');
    _footerCtrl = TextEditingController(text: s?.footerNote ?? '');
    _gstEnabled = s?.gstEnabled ?? true;
    _taxInclusive = s?.taxInclusive ?? true;
    _showUpiQrOnScanner = s?.showUpiQrOnScanner ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _gstinCtrl.dispose();
    _upiIdCtrl.dispose();
    _upiNameCtrl.dispose();
    _footerCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = await widget.posApi.updateStoreSettings(widget.session, {
        'name': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'gstin': _gstinCtrl.text.trim().toUpperCase(),
        'upiId': _upiIdCtrl.text.trim(),
        'upiName': _upiNameCtrl.text.trim(),
        'footerNote': _footerCtrl.text.trim(),
        'gstEnabled': _gstEnabled,
        'taxInclusive': _taxInclusive,
        'showUpiQrOnScanner': _showUpiQrOnScanner,
      });
      widget.onStoreUpdated(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Store & UPI settings saved!'),
            backgroundColor: PosTheme.emerald,
          ),
        );
        Navigator.pop(context);
      }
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
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        title: const Text('Store & UPI Settings'),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
      ),
      body: ListView(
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
                  'Store & Invoice Profile',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Store Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Number',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _addressCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Address',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _gstinCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'GSTIN (optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _footerCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Invoice Footer Note',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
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
                  'Personal Store UPI ID & Mobile QR',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _upiIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Personal / Business UPI ID *',
                    hintText: 'yourshop@okicici',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _upiNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Payee Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Show Store UPI Payment QR on Mobile Scanner App',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Auto-opens Store UPI QR with timer on scanner when Billing selects UPI QR',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _showUpiQrOnScanner,
                  onChanged: (v) => setState(() => _showUpiQrOnScanner = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Enable GST Tax',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  value: _gstEnabled,
                  onChanged: (v) => setState(() => _gstEnabled = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Tax Inclusive Pricing',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  value: _taxInclusive,
                  onChanged: (v) => setState(() => _taxInclusive = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: PosTheme.emerald,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_rounded),
            label: Text(
              _saving ? 'Saving...' : 'Save Store Settings',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}
