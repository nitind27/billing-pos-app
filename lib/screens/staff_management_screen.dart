import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_form_sheet.dart';

class StaffManagementScreen extends StatefulWidget {
  const StaffManagementScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  State<StaffManagementScreen> createState() => _StaffManagementScreenState();
}

class _StaffManagementScreenState extends State<StaffManagementScreen> {
  List<StaffMemberModel> _staff = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.posApi.fetchStaff(widget.session);
      if (mounted) setState(() => _staff = list);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Failed to load staff.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showAddStaffModal() {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final labelCtrl = TextEditingController();
    final preset = VerticalCategoryPreset.forStore(widget.session.store);
    var role = preset.isHospitality ? 'WAITER' : 'CASHIER';
    var assignScanner = !preset.isHospitality;
    var saving = false;
    String? err;

    PosFormSheet.show<void>(
      context,
      title: preset.isHospitality
          ? 'Add Cafe / Restaurant Staff'
          : 'Add Staff + Mobile Scanner',
      subtitle: preset.isHospitality
          ? 'Add Waiter (Order Taker), Chef (Kitchen Cook), Cashier or Manager'
          : 'Create Cashier, Manager or Scanner Staff account',
      icon: Icons.person_add_alt_1_rounded,
      bodyBuilder: (ctx, setSheetState) => Column(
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
            decoration: const InputDecoration(labelText: 'Password (min 6 chars) *'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: role,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Staff Role & Access'),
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
                setSheetState(() {
                  role = v;
                  if (v == 'WAITER' || v == 'CHEF') assignScanner = false;
                });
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
            value: assignScanner,
            onChanged: (v) => setSheetState(() => assignScanner = v),
          ),
          if (assignScanner) ...[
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
          if (err != null) ...[
            const SizedBox(height: 10),
            Text(
              err!,
              style: const TextStyle(color: PosTheme.danger, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
      footerBuilder: (ctx, setSheetState) => FilledButton(
        style: FilledButton.styleFrom(backgroundColor: PosTheme.emerald),
        onPressed: saving
            ? null
            : () async {
                if (nameCtrl.text.trim().isEmpty ||
                    emailCtrl.text.trim().isEmpty ||
                    passCtrl.text.length < 6) {
                  setSheetState(
                    () => err = 'Name, email, and 6+ char password required.',
                  );
                  return;
                }
                setSheetState(() {
                  saving = true;
                  err = null;
                });
                try {
                  final created = await widget.posApi.createStaff(
                    widget.session,
                    {
                      'name': nameCtrl.text.trim(),
                      'email': emailCtrl.text.trim(),
                      'password': passCtrl.text,
                      'role': role,
                      'assignScanner': assignScanner,
                      'scannerLabel': labelCtrl.text.trim(),
                    },
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                  await _load();
                  if (mounted && created.scannerStation != null) {
                    _showQrDialog(created);
                  }
                } on PosApiException catch (e) {
                  setSheetState(() => err = e.message);
                } finally {
                  if (ctx.mounted) setSheetState(() => saving = false);
                }
              },
        child: Text(saving ? 'Creating...' : 'Save Staff Member'),
      ),
    );
  }

  void _showQrDialog(StaffMemberModel member) {
    final st = member.scannerStation;
    if (st == null) return;
    final payload = jsonEncode({
      't': 'BILLIN_SCANNER',
      'u': widget.session.serverUrl,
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
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Copied code ${st.code}')),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        title: const Text('Staff & Scanners'),
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: PosTheme.emerald,
        foregroundColor: Colors.white,
        onPressed: _showAddStaffModal,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add Staff'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: PosTheme.primary),
              )
            : _error != null
            ? Center(child: Text(_error!))
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                itemCount: _staff.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, idx) {
                  final m = _staff[idx];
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
                                          borderRadius: BorderRadius.circular(12),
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
                            if (!isOwner && m.id != widget.session.userId)
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: PosTheme.danger,
                                ),
                                onPressed: () async {
                                  await widget.posApi.deleteStaff(
                                    widget.session,
                                    m.id,
                                  );
                                  _load();
                                },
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
                                    Icon(
                                      Icons.qr_code_scanner_rounded,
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
                                      onPressed: () => _showQrDialog(m),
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
                                      onPressed: () async {
                                        await widget.posApi.updateStaff(
                                          widget.session,
                                          m.id,
                                          {
                                            'assignScanner': true,
                                            'scannerLabel': '${m.name} Scanner',
                                          },
                                        );
                                        _load();
                                      },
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
    );
  }
}
