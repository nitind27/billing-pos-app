import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/brand_config.dart';
import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/customer_avatar.dart';

class CustomerWalletScreen extends StatefulWidget {
  const CustomerWalletScreen({
    super.key,
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;

  @override
  State<CustomerWalletScreen> createState() => _CustomerWalletScreenState();
}

class _CustomerWalletScreenState extends State<CustomerWalletScreen> {
  List<CustomerKhataStoreCard> _khata = [];
  List<StoreReminderModel> _reminders = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _khata.isEmpty;
      _error = null;
    });
    try {
      final res = await widget.customerApi.fetchBillsAndKhata(widget.session);
      if (!mounted) return;
      widget.onSessionUpdated(widget.session.copyWith(summary: res.summary));
      setState(() {
        _khata = res.khataStores;
        _reminders = res.reminders;
      });
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load Khata & loyalty.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showPayDueDialog(CustomerKhataStoreCard card) {
    final upiId = card.upiId ?? '';
    final upiUri =
        'upi://pay?pa=${Uri.encodeComponent(upiId)}&pn=${Uri.encodeComponent(card.upiName ?? card.storeName)}&am=${card.balanceDue.toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent("Khata Payment - ${widget.session.customer.phone}")}';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pay Due • ${card.storeName}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(data: upiUri, size: 190, backgroundColor: Colors.white),
            const SizedBox(height: 8),
            Text(
              'Balance Due: ${formatInr(card.balanceDue)}',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
            ),
            Text('UPI ID: $upiId', style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(upiUri), mode: LaunchMode.externalApplication);
            },
            child: const Text('Open UPI App'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 8),
            FilledButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }

    final s = widget.session.summary;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: _WalletTile(
                  label: 'Total Loyalty Points',
                  value: '${s.totalLoyaltyPoints} pts',
                  color: PosTheme.indigo,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _WalletTile(
                  label: 'Total Khata Due',
                  value: formatInr(s.totalBalanceDue),
                  color: s.totalBalanceDue > 0 ? PosTheme.danger : PosTheme.emerald,
                ),
              ),
            ],
          ),
          if (_reminders.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Store Notices for You (${_reminders.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            const SizedBox(height: 6),
            ..._reminders.map(
              (r) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                color: PosTheme.amberSoft,
                child: ListTile(
                  leading: const Icon(Icons.notifications_active_rounded, color: PosTheme.amber),
                  title: Text(
                    '${r.storeName ?? "Store"}: ${r.title}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                  subtitle: Text(r.message, style: const TextStyle(fontSize: 12)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            'Store-wise Loyalty & Credit Book (${_khata.length})',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
          ),
          const SizedBox(height: 8),
          if (_khata.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No store accounts yet. Place an order or give your contact number at checkout!',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: PosTheme.muted),
                ),
              ),
            )
          else
            ..._khata.map(
              (card) => Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              card.storeName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: PosTheme.indigo.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${card.loyaltyPoints} pts',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: PosTheme.indigo,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${card.visitCount} visits • Total Billed ${formatInr(card.totalBilled)} • Paid ${formatInr(card.totalPaid)}',
                        style: const TextStyle(fontSize: 11.5, color: PosTheme.slate),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Text(
                              card.balanceDue > 0
                                  ? 'Due: ${formatInr(card.balanceDue)}'
                                  : 'No Pending Due',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: card.balanceDue > 0
                                    ? PosTheme.danger
                                    : PosTheme.emerald,
                              ),
                            ),
                            if (card.balanceDue > 0 &&
                                card.upiId != null &&
                                card.upiId!.isNotEmpty)
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: PosTheme.primary,
                                ),
                                onPressed: () => _showPayDueDialog(card),
                                icon: const Icon(Icons.qr_code_rounded, size: 16),
                                label: const Text('Pay Due UPI'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _WalletTile extends StatelessWidget {
  const _WalletTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PosTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: PosTheme.muted),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({
    super.key,
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
    required this.onLogout,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;
  final VoidCallback onLogout;

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  late TextEditingController _nameCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _cityCtrl;
  late TextEditingController _addrCtrl;
  final _passCtrl = TextEditingController();
  String? _photoUrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.session.customer;
    _nameCtrl = TextEditingController(text: c.name);
    _emailCtrl = TextEditingController(text: c.email ?? '');
    _cityCtrl = TextEditingController(text: c.city ?? '');
    _addrCtrl = TextEditingController(text: c.address ?? '');
    _photoUrl = c.photoUrl;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _cityCtrl.dispose();
    _addrCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 420,
      maxHeight: 420,
      imageQuality: 75,
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    final b64 = base64Encode(bytes);
    setState(() => _photoUrl = 'data:image/jpeg;base64,$b64');
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final updated = await widget.customerApi.updateProfile(
        widget.session,
        name: _nameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        city: _cityCtrl.text.trim(),
        address: _addrCtrl.text.trim(),
        photoUrl: _photoUrl,
        newPassword: _passCtrl.text.trim().isNotEmpty ? _passCtrl.text.trim() : null,
      );
      if (!mounted) return;
      _passCtrl.clear();
      widget.onSessionUpdated(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile saved cleanly!'),
          backgroundColor: PosTheme.emerald,
        ),
      );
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
    final c = widget.session.customer;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _pickPhoto,
                  child: Stack(
                    children: [
                      CustomerAvatar(
                        name: _nameCtrl.text,
                        serverUrl: widget.session.serverUrl,
                        photoUrl: _photoUrl,
                        radius: 32,
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: PosTheme.ink,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.camera_alt_rounded,
                            color: Colors.white,
                            size: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        'Contact No: ${c.phone}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: PosTheme.emerald,
                        ),
                      ),
                      TextButton(
                        onPressed: _pickPhoto,
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: const Text('Change Profile Photo'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'My Contact & Delivery Details',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full Name *'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email (Optional)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _cityCtrl,
                  decoration: const InputDecoration(labelText: 'City'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _addrCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Default Delivery Address'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Set New Password (optional, min 6 chars)',
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save Profile Changes'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const SupportContactCard(),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: PosTheme.danger,
            side: const BorderSide(color: PosTheme.danger),
          ),
          onPressed: widget.onLogout,
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Sign Out from Customer Panel'),
        ),
      ],
    );
  }
}
