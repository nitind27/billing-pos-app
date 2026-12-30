import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';

class StaffManagementController extends GetxController {
  StaffManagementController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  List<StaffMemberModel> staff = [];
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    update();
    try {
      final list = await posApi.fetchStaff(session);
      if (!isClosed) staff = list;
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to load staff.';
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }

  void showAddStaffModal(BuildContext context) {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    final preset = VerticalCategoryPreset.forStore(session.store);
    final role = (preset.isHospitality ? 'WAITER' : 'CASHIER').obs;
    final assignScanner = (!preset.isHospitality).obs;
    final saving = false.obs;
    final err = RxnString();

    PosFormSheet.show<void>(
      context,
      title: preset.isHospitality
          ? 'Add Cafe / Restaurant Staff'
          : 'Add Staff + Mobile Scanner',
      subtitle: preset.isHospitality
          ? 'Add Waiter (Order Taker), Chef (Kitchen Cook), Cashier or Manager'
          : 'Create Cashier, Manager or Scanner Staff account',
      icon: HugeIcons.strokeRoundedUserAdd01,
      bodyBuilder: (ctx, _) => Obx(
        () => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Full Name *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Login Email *'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password (min 6 chars) *',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: role.value,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Staff Role & Access',
              ),
              items: [
                if (preset.isHospitality) ...[
                  const DropdownMenuItem(
                    value: 'WAITER',
                    child: Text('Waiter / Captain (Table Booking + KOT Order)'),
                  ),
                  const DropdownMenuItem(
                    value: 'CHEF',
                    child: Text('Chef / Cook (Live Kitchen KDS Orders)'),
                  ),
                ],
                DropdownMenuItem(
                  value: 'CASHIER',
                  child: Text(
                    preset.isHospitality
                        ? 'Cashier (Tables + POS Bill + Payment)'
                        : 'Cashier (Billing + Bills + Scan)',
                  ),
                ),
                if (!preset.isHospitality)
                  const DropdownMenuItem(
                    value: 'SCANNER_STAFF',
                    child: Text('Scanner Staff (PC Scanner + Stock)'),
                  ),
                const DropdownMenuItem(
                  value: 'MANAGER',
                  child: Text('Outlet Manager (All Panels & Reports)'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  role.value = v;
                  if (v == 'WAITER' || v == 'CHEF') {
                    assignScanner.value = false;
                  }
                }
              },
            ),
            if (!preset.isHospitality) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Assign Mobile Scanner & Pair QR',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Creates a linked PC scanner station & QR code for this staff',
                  style: TextStyle(fontSize: 11),
                ),
                value: assignScanner.value,
                onChanged: (v) => assignScanner.value = v,
              ),
              if (assignScanner.value) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Scanner Label (optional)',
                    hintText: 'e.g. Counter 2 / Floor Scanner',
                  ),
                ),
              ],
            ],
            if (err.value != null) ...[
              const SizedBox(height: 10),
              Text(
                err.value!,
                style: const TextStyle(
                  color: PosTheme.danger,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      footerBuilder: (ctx, _) => Obx(
        () => FilledButton(
          style: FilledButton.styleFrom(backgroundColor: PosTheme.emerald),
          onPressed: saving.value
              ? null
              : () async {
                  if (nameCtrl.text.trim().isEmpty ||
                      emailCtrl.text.trim().isEmpty ||
                      passCtrl.text.length < 6) {
                    err.value = 'Name, email, and 6+ char password required.';
                    return;
                  }
                  saving.value = true;
                  err.value = null;
                  try {
                    final created = await posApi.createStaff(session, {
                      'name': nameCtrl.text.trim(),
                      'email': emailCtrl.text.trim(),
                      'password': passCtrl.text,
                      'role': role.value,
                      'assignScanner': assignScanner.value,
                      'scannerLabel': labelCtrl.text.trim(),
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (!isClosed) await load();
                    if (!isClosed &&
                        context.mounted &&
                        created.scannerStation != null) {
                      showQrDialog(context, created);
                    }
                  } on PosApiException catch (e) {
                    err.value = e.message;
                  } finally {
                    saving.value = false;
                  }
                },
          child: Text(saving.value ? 'Creating...' : 'Save Staff Member'),
        ),
      ),
    );
  }

  void showQrDialog(BuildContext context, StaffMemberModel member) {
    final st = member.scannerStation;
    if (st == null) return;
    final payload = jsonEncode({
      't': 'BILLIN_SCANNER',
      'u': session.serverUrl,
      'c': st.code,
      'k': st.secretToken,
    });

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${member.name} — Scanner QR'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: payload,
              size: 190,
              backgroundColor: Colors.white,
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: st.code));
                AppToast.show('Copied code ${st.code}');
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: PosTheme.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: PosTheme.border),
                ),
                child: Text(
                  'Pair Code: ${st.code}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                    letterSpacing: 2,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Or staff can sign in with ${member.email} to get POS + Scanner automatically.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> deleteStaff(String id) async {
    await posApi.deleteStaff(session, id);
    if (!isClosed) await load();
  }

  Future<void> assignScannerToStaff(StaffMemberModel m) async {
    await posApi.updateStaff(session, m.id, {
      'assignScanner': true,
      'scannerLabel': '${m.name} Scanner',
    });
    if (!isClosed) await load();
  }
}

class StaffManagementScreen extends StatelessWidget {
  const StaffManagementScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<StaffManagementController>(
      global: false,
      init: StaffManagementController(posApi: posApi, session: session),
      builder: (c) => Scaffold(
        backgroundColor: PosTheme.bg,
        appBar: AppBar(
          title: const Text('Staff & Scanners'),
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
        ),
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: PosTheme.emerald,
          foregroundColor: Colors.white,
          onPressed: () => c.showAddStaffModal(context),
          icon: const AppIcon(HugeIcons.strokeRoundedUserAdd01),
          label: const Text('Add Staff'),
        ),
        body: RefreshIndicator(
          onRefresh: c.load,
          child: c.loading
              ? const Center(
                  child: CircularProgressIndicator(color: PosTheme.primary),
                )
              : c.error != null
              ? Center(child: Text(c.error!))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                  itemCount: c.staff.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final m = c.staff[idx];
                    final st = m.scannerStation;
                    final isOwner = m.role == 'STORE_OWNER';
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          m.name,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: PosTheme.bg,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Text(
                                            m.role,
                                            style: const TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: PosTheme.slate,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      m.email,
                                      style: const TextStyle(
                                        color: PosTheme.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isOwner && m.id != session.userId)
                                IconButton(
                                  icon: const AppIcon(
                                    HugeIcons.strokeRoundedDelete02,
                                    color: PosTheme.danger,
                                  ),
                                  onPressed: () => c.deleteStaff(m.id),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: PosTheme.bg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: st != null
                                ? Row(
                                    children: [
                                      AppIcon(
                                        HugeIcons.strokeRoundedQrCodeScan,
                                        size: 18,
                                        color: st.phoneConnected
                                            ? PosTheme.emerald
                                            : PosTheme.slate,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${st.label} • Code: ${st.code}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      FilledButton.tonal(
                                        onPressed: () =>
                                            c.showQrDialog(context, m),
                                        child: const Text(
                                          'Pair QR',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  )
                                : Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'No mobile scanner linked',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            c.assignScannerToStaff(m),
                                        child: const Text('+ Add Scanner'),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
