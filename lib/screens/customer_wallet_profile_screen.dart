import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/brand_config.dart';
import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/customer_avatar.dart';

class CustomerWalletController extends GetxController {
  CustomerWalletController({
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;

  List<CustomerKhataStoreCard> khata = [];
  List<StoreReminderModel> reminders = [];
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = khata.isEmpty;
    error = null;
    update();
    try {
      final res = await customerApi.fetchBillsAndKhata(session);
      if (isClosed) return;
      onSessionUpdated(session.copyWith(summary: res.summary));
      khata = res.khataStores;
      reminders = res.reminders;
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to load Khata & loyalty.';
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  void showPayDueDialog(BuildContext context, CustomerKhataStoreCard card) {
    final upiId = card.upiId ?? '';
    final upiUri =
        'upi://pay?pa=${Uri.encodeComponent(upiId)}&pn=${Uri.encodeComponent(card.upiName ?? card.storeName)}&am=${card.balanceDue.toStringAsFixed(2)}&cu=INR&tn=${Uri.encodeComponent("Khata Payment - ${session.customer.phone}")}';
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
              launchUrl(
                Uri.parse(upiUri),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('Open UPI App'),
          ),
        ],
      ),
    );
  }
}

class CustomerWalletScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GetBuilder<CustomerWalletController>(
      global: false,
      init: CustomerWalletController(
        customerApi: customerApi,
        session: session,
        onSessionUpdated: onSessionUpdated,
      ),
      builder: (c) {
        if (c.loading) return const Center(child: CircularProgressIndicator());
        if (c.error != null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(c.error!),
                const SizedBox(height: 8),
                FilledButton(onPressed: c.load, child: const Text('Retry')),
              ],
            ),
          );
        }

        final s = session.summary;
        return RefreshIndicator(
          onRefresh: c.load,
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
                      color: s.totalBalanceDue > 0
                          ? PosTheme.danger
                          : PosTheme.emerald,
                    ),
                  ),
                ],
              ),
              if (c.reminders.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Store Notices for You (${c.reminders.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                ...c.reminders.map(
                  (r) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    color: PosTheme.amberSoft,
                    child: ListTile(
                      leading: const AppIcon(
                        HugeIcons.strokeRoundedNotification02,
                        color: PosTheme.amber,
                      ),
                      title: Text(
                        '${r.storeName ?? "Store"}: ${r.title}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        r.message,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                'Store-wise Loyalty & Credit Book (${c.khata.length})',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 8),
              if (c.khata.isEmpty)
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
                ...c.khata.map(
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
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: PosTheme.slate,
                            ),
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
                                    onPressed: () =>
                                        c.showPayDueDialog(context, card),
                                    icon: const AppIcon(
                                      HugeIcons.strokeRoundedQrCode,
                                      size: 16,
                                    ),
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
      },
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

class CustomerProfileController extends GetxController {
  CustomerProfileController({
    required this.customerApi,
    required this.session,
    required this.onSessionUpdated,
  });

  final CustomerApi customerApi;
  final CustomerSession session;
  final ValueChanged<CustomerSession> onSessionUpdated;

  late final TextEditingController nameCtrl;
  late final TextEditingController emailCtrl;
  late final TextEditingController cityCtrl;
  late final TextEditingController addrCtrl;
  final passCtrl = TextEditingController();
  String? photoUrl;
  bool saving = false;

  @override
  void onInit() {
    super.onInit();
    final cust = session.customer;
    nameCtrl = TextEditingController(text: cust.name);
    emailCtrl = TextEditingController(text: cust.email ?? '');
    cityCtrl = TextEditingController(text: cust.city ?? '');
    addrCtrl = TextEditingController(text: cust.address ?? '');
    photoUrl = cust.photoUrl;
  }

  @override
  void onClose() {
    nameCtrl.dispose();
    emailCtrl.dispose();
    cityCtrl.dispose();
    addrCtrl.dispose();
    passCtrl.dispose();
    super.onClose();
  }

  Future<void> pickPhoto() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 420,
      maxHeight: 420,
      imageQuality: 75,
    );
    if (file == null || isClosed) return;
    final bytes = await file.readAsBytes();
    if (isClosed) return;
    final b64 = base64Encode(bytes);
    photoUrl = 'data:image/jpeg;base64,$b64';
    update();
  }

  Future<void> save() async {
    saving = true;
    update();
    try {
      final updated = await customerApi.updateProfile(
        session,
        name: nameCtrl.text.trim(),
        email: emailCtrl.text.trim(),
        city: cityCtrl.text.trim(),
        address: addrCtrl.text.trim(),
        photoUrl: photoUrl,
        newPassword:
            passCtrl.text.trim().isNotEmpty ? passCtrl.text.trim() : null,
      );
      if (isClosed) return;
      passCtrl.clear();
      onSessionUpdated(updated);
      AppToast.success('Profile saved cleanly!');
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
}

class CustomerProfileScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final cust = session.customer;
    return GetBuilder<CustomerProfileController>(
      global: false,
      init: CustomerProfileController(
        customerApi: customerApi,
        session: session,
        onSessionUpdated: onSessionUpdated,
      ),
      builder: (c) => ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: c.pickPhoto,
                    child: Stack(
                      children: [
                        CustomerAvatar(
                          name: c.nameCtrl.text,
                          serverUrl: session.serverUrl,
                          photoUrl: c.photoUrl,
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
                            child: const AppIcon(
                              HugeIcons.strokeRoundedCamera01,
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
                          cust.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          'Contact No: ${cust.phone}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: PosTheme.emerald,
                          ),
                        ),
                        TextButton(
                          onPressed: c.pickPhoto,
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
                    controller: c.nameCtrl,
                    decoration: const InputDecoration(labelText: 'Full Name *'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: c.emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email (Optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: c.cityCtrl,
                    decoration: const InputDecoration(labelText: 'City'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: c.addrCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Default Delivery Address',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: c.passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Set New Password (optional, min 6 chars)',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.primary,
                    ),
                    onPressed: c.saving ? null : c.save,
                    child: Text(
                      c.saving ? 'Saving...' : 'Save Profile Changes',
                    ),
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
            onPressed: onLogout,
            icon: const AppIcon(HugeIcons.strokeRoundedLogout01),
            label: const Text('Sign Out from Customer Panel'),
          ),
        ],
      ),
    );
  }
}
