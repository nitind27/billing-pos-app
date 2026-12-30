import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../services/staff_access_store.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_filter_bar.dart';
import '../widgets/pos_form_sheet.dart';

class StaffManagementController extends GetxController {
  StaffManagementController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  List<StaffMemberModel> staff = [];
  String roleFilter = 'ALL';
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

  void setRoleFilter(String r) {
    roleFilter = r;
    update();
  }

  void showStaffFormModal(BuildContext context, {StaffMemberModel? editing}) {
    final isEdit = editing != null;
    final isOwnerTarget = editing?.role == 'STORE_OWNER';
    final isSelfTarget = editing?.id == session.userId;

    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final emailCtrl = TextEditingController(text: editing?.email ?? '');
    final passCtrl = TextEditingController();
    final labelCtrl = TextEditingController(
      text: editing?.scannerStation?.label ?? '',
    );
    final preset = VerticalCategoryPreset.forStore(session.store);
    final role = (editing?.role ?? (preset.isHospitality ? 'WAITER' : 'CASHIER')).obs;
    final isActive = (editing?.isActive ?? true).obs;
    final assignScanner = (editing?.scannerStation != null || !preset.isHospitality).obs;
    final rotateCode = false.obs;
    final saving = false.obs;
    final err = RxnString();
    final initialAccess = editing?.menuAccess ??
        StaffAccessStore.fromStore(session.store, editing?.id ?? '') ??
        StaffMenuKeys.defaultsForRole(role.value, hospitality: preset.isHospitality);
    final menuAccess = initialAccess.toList().obs;

    PosFormSheet.show<void>(
      context,
      title: isEdit
          ? 'Edit Staff: ${editing.name}'
          : preset.isHospitality
          ? 'Add Cafe / Restaurant Staff'
          : 'Add Staff + Mobile Scanner',
      subtitle: isEdit
          ? 'Naam, Role, Active status, Password ya Scanner update karein'
          : preset.isHospitality
          ? 'Add Waiter (Order Taker), Chef (Kitchen Cook), Cashier or Manager'
          : 'Create Cashier, Manager or Scanner Staff account',
      icon: isEdit
          ? HugeIcons.strokeRoundedUserEdit01
          : HugeIcons.strokeRoundedUserAdd01,
      bodyBuilder: (ctx, _) => Obx(
        () => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: nameCtrl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full Name *'),
            ),
            const SizedBox(height: 12),
            if (!isEdit) ...[
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Login Email *'),
              ),
              const SizedBox(height: 12),
            ] else ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: PosTheme.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: PosTheme.border),
                ),
                child: Row(
                  children: [
                    const AppIcon(HugeIcons.strokeRoundedMail01, size: 16, color: PosTheme.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        editing.email,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: PosTheme.slate,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: passCtrl,
              obscureText: true,
              decoration: InputDecoration(
                labelText: isEdit
                    ? 'New Password (Optional, min 6 chars)'
                    : 'Password (min 6 chars) *',
              ),
            ),
            if (!isOwnerTarget) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: const [
                  'WAITER',
                  'CHEF',
                  'CASHIER',
                  'SCANNER_STAFF',
                  'MANAGER',
                ].contains(role.value)
                    ? role.value
                    : 'CASHIER',
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Staff Role & Access',
                ),
                items: [
                  if (preset.isHospitality || role.value == 'WAITER')
                    const DropdownMenuItem(
                      value: 'WAITER',
                      child: Text('Waiter / Captain (Table Booking + KOT Order)'),
                    ),
                  if (preset.isHospitality || role.value == 'CHEF')
                    const DropdownMenuItem(
                      value: 'CHEF',
                      child: Text('Chef / Cook (Live Kitchen KDS Orders)'),
                    ),
                  DropdownMenuItem(
                    value: 'CASHIER',
                    child: Text(
                      preset.isHospitality
                          ? 'Cashier (Tables + POS Bill + Payment)'
                          : 'Cashier (Billing + Bills + Scan)',
                    ),
                  ),
                  if (!preset.isHospitality || role.value == 'SCANNER_STAFF')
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
                    menuAccess.assignAll(
                      StaffMenuKeys.defaultsForRole(
                        v,
                        hospitality: preset.isHospitality,
                      ),
                    );
                    if (!isEdit && (v == 'WAITER' || v == 'CHEF')) {
                      assignScanner.value = false;
                    }
                  }
                },
              ),
              const SizedBox(height: 14),
              const Text(
                'Menu Access',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Staff ko jo screens dikhani hain unhe select karein. Ye access save rehta hai.',
                style: TextStyle(fontSize: 11.5, color: PosTheme.muted),
              ),
              const SizedBox(height: 8),
              ...StaffMenuKeys.optionsFor(hospitality: preset.isHospitality).map((opt) {
                final selected = menuAccess.contains(opt.key);
                return CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: selected,
                  onChanged: (v) {
                    if (v == true) {
                      if (!menuAccess.contains(opt.key)) menuAccess.add(opt.key);
                    } else {
                      menuAccess.remove(opt.key);
                    }
                  },
                  title: Text(
                    opt.label,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(opt.hint, style: const TextStyle(fontSize: 11)),
                );
              }),
            ],
            if (isEdit && !isOwnerTarget && !isSelfTarget) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Staff Account Active',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  isActive.value
                      ? 'Login aur app access enabled hai'
                      : 'Paused — staff login nahi kar payega',
                  style: const TextStyle(fontSize: 11),
                ),
                value: isActive.value,
                onChanged: (v) => isActive.value = v,
              ),
            ],
            if (!preset.isHospitality || editing?.scannerStation != null) ...[
              const SizedBox(height: 6),
              if (editing == null || editing.scannerStation == null)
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
              if (assignScanner.value || editing?.scannerStation != null) ...[
                const SizedBox(height: 6),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Scanner Label (optional)',
                    hintText: 'e.g. Counter 2 / Floor Scanner',
                  ),
                ),
              ],
              if (editing != null && editing.scannerStation != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'Generate New Pairing Code / QR',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  value: rotateCode.value,
                  onChanged: (v) => rotateCode.value = v ?? false,
                ),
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
                  if (nameCtrl.text.trim().isEmpty) {
                    err.value = 'Staff ka naam daalein.';
                    return;
                  }
                  if (!isOwnerTarget && menuAccess.isEmpty) {
                    err.value = 'Kam se kam ek menu access select karein.';
                    return;
                  }
                  if (!isEdit &&
                      (emailCtrl.text.trim().isEmpty || passCtrl.text.length < 6)) {
                    err.value = 'Name, email, and 6+ char password required.';
                    return;
                  }
                  if (isEdit &&
                      passCtrl.text.trim().isNotEmpty &&
                      passCtrl.text.trim().length < 6) {
                    err.value = 'New password must be at least 6 characters.';
                    return;
                  }
                  saving.value = true;
                  err.value = null;
                  try {
                    if (isEdit) {
                      await posApi.updateStaff(session, editing.id, {
                        'name': nameCtrl.text.trim(),
                        if (!isOwnerTarget) 'role': role.value,
                        if (!isOwnerTarget && !isSelfTarget) 'isActive': isActive.value,
                        if (passCtrl.text.trim().isNotEmpty) 'password': passCtrl.text.trim(),
                        if (editing.scannerStation == null && assignScanner.value)
                          'assignScanner': true,
                        if (labelCtrl.text.trim().isNotEmpty)
                          'scannerLabel': labelCtrl.text.trim(),
                        if (rotateCode.value) 'rotateScannerCode': true,
                        if (!isOwnerTarget) 'permissions': menuAccess.toList(),
                        if (!isOwnerTarget) 'menuAccess': menuAccess.toList(),
                      });
                      if (!isOwnerTarget) {
                        await StaffAccessStore.persist(
                          posApi: posApi,
                          session: session,
                          staffId: editing.id,
                          menus: menuAccess.toList(),
                        );
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      AppToast.success('${nameCtrl.text.trim()} updated ✓');
                      if (!isClosed) await load();
                    } else {
                      final created = await posApi.createStaff(session, {
                        'name': nameCtrl.text.trim(),
                        'email': emailCtrl.text.trim(),
                        'password': passCtrl.text,
                        'role': role.value,
                        'assignScanner': assignScanner.value,
                        'scannerLabel': labelCtrl.text.trim(),
                        'permissions': menuAccess.toList(),
                        'menuAccess': menuAccess.toList(),
                      });
                      await StaffAccessStore.persist(
                        posApi: posApi,
                        session: session,
                        staffId: created.id,
                        menus: menuAccess.toList(),
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      AppToast.success('${created.name} added ✓');
                      if (!isClosed) await load();
                      if (!isClosed &&
                          context.mounted &&
                          created.scannerStation != null) {
                        showQrDialog(context, created);
                      }
                    }
                  } on PosApiException catch (e) {
                    err.value = e.message;
                  } finally {
                    saving.value = false;
                  }
                },
          child: Text(
            saving.value
                ? 'Saving...'
                : isEdit
                ? 'Update Staff Member'
                : 'Save Staff Member',
          ),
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

  Future<void> confirmAndDeleteStaff(
    BuildContext context,
    StaffMemberModel member,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${member.name}?'),
        content: Text(
          '${member.email} (${member.role}) ka staff access aur linked scanner remove ho jayega.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PosTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await posApi.deleteStaff(session, member.id);
      AppToast.success('${member.name} removed');
      if (!isClosed) await load();
    }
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

  Color _roleColor(String role) {
    switch (role.toUpperCase()) {
      case 'STORE_OWNER':
        return PosTheme.ink;
      case 'MANAGER':
        return PosTheme.indigo;
      case 'WAITER':
        return const Color(0xFFD97706);
      case 'CHEF':
        return const Color(0xFFEA580C);
      case 'SCANNER_STAFF':
        return const Color(0xFF0284C7);
      default:
        return PosTheme.emerald;
    }
  }

  String _staffAccessSummary(StaffMemberModel m) {
    final preset = VerticalCategoryPreset.forStore(session.store);
    final menus = m.menuAccess ??
        StaffAccessStore.fromStore(session.store, m.id) ??
        StaffMenuKeys.defaultsForRole(m.role, hospitality: preset.isHospitality);
    final labels = StaffMenuKeys.optionsFor(hospitality: preset.isHospitality)
        .where((o) => menus.contains(o.key))
        .map((o) => o.label)
        .toList();
    if (labels.isEmpty) return _roleAccessSummary(m.role);
    return labels.join(' · ');
  }

  String _roleAccessSummary(String role) {
    switch (role.toUpperCase()) {
      case 'STORE_OWNER':
        return 'Full Store Control & Settings';
      case 'MANAGER':
        return 'All Operations, Reports & Stock';
      case 'WAITER':
        return 'Tables Booking & KOT Orders';
      case 'CHEF':
        return 'Kitchen Display (Menu Only, No Prices)';
      case 'SCANNER_STAFF':
        return 'Wireless Barcode Scan & Stock';
      default:
        return 'Counter Billing, Tables & Payment';
    }
  }

  String _roleLabel(String role) {
    switch (role.toUpperCase()) {
      case 'STORE_OWNER':
        return 'Owner';
      case 'MANAGER':
        return 'Manager';
      case 'WAITER':
        return 'Waiter';
      case 'CHEF':
        return 'Chef';
      case 'SCANNER_STAFF':
        return 'Scanner';
      default:
        return 'Cashier';
    }
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<StaffManagementController>(
      global: false,
      init: StaffManagementController(posApi: posApi, session: session),
      builder: (c) {
        final activeCount = c.staff.where((s) => s.isActive).length;
        final scannerCount = c.staff.where((s) => s.scannerStation != null).length;
        final filtered = c.roleFilter == 'ALL'
            ? c.staff
            : c.staff.where((m) => m.role == c.roleFilter).toList();
        final preset = VerticalCategoryPreset.forStore(session.store);

        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Staff & Scanners',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                ),
                Text(
                  'Team access, roles aur pairing',
                  style: TextStyle(fontSize: 11, color: Color(0xFFA7F3D0), fontWeight: FontWeight.w600),
                ),
              ],
            ),
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            elevation: 0,
            actions: [
              IconButton(
                onPressed: c.load,
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            backgroundColor: PosTheme.emerald,
            foregroundColor: Colors.white,
            onPressed: () => c.showStaffFormModal(context),
            icon: const AppIcon(HugeIcons.strokeRoundedUserAdd01),
            label: const Text(
              'Add Staff',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          body: RefreshIndicator(
            onRefresh: c.load,
            child: c.loading
                ? const Center(
                    child: CircularProgressIndicator(color: PosTheme.primary),
                  )
                : c.error != null
                ? ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: PosTheme.danger),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.error!,
                                style: const TextStyle(
                                  color: PosTheme.danger,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                c.error = null;
                                c.update();
                              },
                              icon: const AppIcon(
                                HugeIcons.strokeRoundedCancel01,
                                color: PosTheme.danger,
                                size: 18,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 96),
                    children: [
                      Row(
                        children: [
                          Expanded(child: _StatTile(label: 'Team', value: '${c.staff.length}', color: PosTheme.ink)),
                          const SizedBox(width: 8),
                          Expanded(child: _StatTile(label: 'Active', value: '$activeCount', color: PosTheme.emerald)),
                          const SizedBox(width: 8),
                          Expanded(child: _StatTile(label: 'Scanners', value: '$scannerCount', color: const Color(0xFF0284C7))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Filter by role',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: PosTheme.muted),
                      ),
                      const SizedBox(height: 6),
                      PosFilterBar<String>(
                        height: 36,
                        activeColor: PosTheme.ink,
                        selected: c.roleFilter,
                        options: [
                          PosFilterOption(
                            value: 'ALL',
                            label: 'All',
                            count: c.staff.length,
                          ),
                          if (preset.isHospitality) ...[
                            PosFilterOption(
                              value: 'WAITER',
                              label: 'Waiter',
                              count: c.staff.where((s) => s.role == 'WAITER').length,
                              dotColor: const Color(0xFFD97706),
                            ),
                            PosFilterOption(
                              value: 'CHEF',
                              label: 'Chef',
                              count: c.staff.where((s) => s.role == 'CHEF').length,
                              dotColor: const Color(0xFFEA580C),
                            ),
                          ],
                          PosFilterOption(
                            value: 'CASHIER',
                            label: 'Cashier',
                            count: c.staff.where((s) => s.role == 'CASHIER').length,
                            dotColor: PosTheme.emerald,
                          ),
                          PosFilterOption(
                            value: 'MANAGER',
                            label: 'Manager',
                            count: c.staff.where((s) => s.role == 'MANAGER').length,
                            dotColor: PosTheme.indigo,
                          ),
                          if (!preset.isHospitality)
                            PosFilterOption(
                              value: 'SCANNER_STAFF',
                              label: 'Scanner',
                              count: c.staff.where((s) => s.role == 'SCANNER_STAFF').length,
                              dotColor: const Color(0xFF0284C7),
                            ),
                        ],
                        onSelected: c.setRoleFilter,
                      ),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: const Center(
                            child: Text(
                              'Is role me abhi koi staff add nahi hai.',
                              style: TextStyle(color: PosTheme.muted, fontSize: 13),
                            ),
                          ),
                        )
                      else
                        ...filtered.map((m) {
                          final st = m.scannerStation;
                          final isOwner = m.role == 'STORE_OWNER';
                          final roleClr = _roleColor(m.role);
                          final initials = m.name.trim().isNotEmpty
                              ? m.name.trim().substring(0, 1).toUpperCase()
                              : 'S';

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: m.isActive
                                    ? const Color(0xFFE8EDF3)
                                    : PosTheme.danger.withValues(alpha: 0.35),
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x0A0F172A),
                                  blurRadius: 14,
                                  offset: Offset(0, 5),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 46,
                                        height: 46,
                                        decoration: BoxDecoration(
                                          color: roleClr.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          initials,
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w900,
                                            color: roleClr,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    m.name,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontWeight: FontWeight.w900,
                                                      fontSize: 15,
                                                      color: PosTheme.ink,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: roleClr.withValues(alpha: 0.12),
                                                    borderRadius: BorderRadius.circular(99),
                                                  ),
                                                  child: Text(
                                                    _roleLabel(m.role),
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight: FontWeight.w800,
                                                      color: roleClr,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              m.email,
                                              style: const TextStyle(
                                                color: PosTheme.slate,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _staffAccessSummary(m),
                                              style: const TextStyle(
                                                color: PosTheme.muted,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: m.isActive ? PosTheme.emeraldSoft : const Color(0xFFFEE2E2),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          m.isActive ? 'Active' : 'Paused',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: m.isActive ? PosTheme.emerald : PosTheme.danger,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: st != null
                                      ? Row(
                                          children: [
                                            AppIcon(
                                              HugeIcons.strokeRoundedQrCodeScan,
                                              size: 16,
                                              color: st.phoneConnected ? PosTheme.emerald : PosTheme.slate,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                '${st.label} · ${st.code}',
                                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                            TextButton(
                                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                              onPressed: () => c.showQrDialog(context, m),
                                              child: const Text('Pair QR', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                            ),
                                          ],
                                        )
                                      : Row(
                                          children: [
                                            const AppIcon(
                                              HugeIcons.strokeRoundedSmartPhone01,
                                              size: 16,
                                              color: PosTheme.muted,
                                            ),
                                            const SizedBox(width: 8),
                                            const Expanded(
                                              child: Text(
                                                'App login only · scanner linked nahi hai',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: PosTheme.muted,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            TextButton(
                                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                              onPressed: () => c.assignScannerToStaff(m),
                                              child: const Text('+ Scanner', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                                            ),
                                          ],
                                        ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.tonalIcon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(0xFFEEF2F6),
                                            foregroundColor: PosTheme.ink,
                                            visualDensity: VisualDensity.compact,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                          ),
                                          onPressed: () => c.showStaffFormModal(context, editing: m),
                                          icon: const AppIcon(HugeIcons.strokeRoundedEdit02, size: 15, color: PosTheme.ink),
                                          label: const Text('Edit', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                                        ),
                                      ),
                                      if (!isOwner && m.id != session.userId) ...[
                                        const SizedBox(width: 8),
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            visualDensity: VisualDensity.compact,
                                            foregroundColor: PosTheme.danger,
                                            side: BorderSide(color: PosTheme.danger.withValues(alpha: 0.35)),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                          ),
                                          onPressed: () => c.confirmAndDeleteStaff(context, m),
                                          child: const AppIcon(
                                            HugeIcons.strokeRoundedDelete02,
                                            size: 16,
                                            color: PosTheme.danger,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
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
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8EDF3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: PosTheme.muted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color),
          ),
        ],
      ),
    );
  }
}
