import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';
import '../widgets/pos_form_sheet.dart';

class RemindersController extends GetxController {
  RemindersController({
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  StoreRemindersPayload? payload;
  bool loading = true;
  String? error;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    loading = payload == null;
    error = null;
    update();
    try {
      final data = await posApi.fetchReminders(session);
      if (!isClosed) payload = data;
    } on PosApiException catch (e) {
      if (!isClosed) error = e.message;
    } catch (_) {
      if (!isClosed) error = 'Failed to load reminders & alerts.';
    } finally {
      loading = false;
      if (!isClosed) update();
    }
  }

  Future<void> openCreateReminderSheet(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final msgCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final type = 'CUSTOM'.obs;

    final ok = await PosFormSheet.show<bool>(
      context,
      title: 'Add Follow-up / Reminder',
      bodyBuilder: (ctx, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Obx(
            () => Wrap(
              spacing: 6,
              children: ['CUSTOM', 'PAYMENT_DUE', 'RESTOCK']
                  .map(
                    (t) => ChoiceChip(
                      label: Text(t, style: const TextStyle(fontSize: 11)),
                      selected: type.value == t,
                      onSelected: (_) => type.value = t,
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: titleCtrl,
            decoration: const InputDecoration(labelText: 'Reminder Title *'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: msgCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Message / Note *'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Contact Name'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save Reminder'),
          ),
        ],
      ),
    );
    if (ok != true ||
        titleCtrl.text.trim().isEmpty ||
        msgCtrl.text.trim().isEmpty) {
      return;
    }
    try {
      await posApi.createReminder(
        session,
        title: titleCtrl.text.trim(),
        message: msgCtrl.text.trim(),
        type: type.value,
        targetName: nameCtrl.text.trim(),
        targetPhone: phoneCtrl.text.trim(),
      );
      if (!isClosed) await load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    }
  }

  Future<void> setStatus(StoreReminderModel r, String status) async {
    try {
      await posApi.updateReminderStatus(
        session,
        id: r.id,
        status: status,
      );
      if (!isClosed) await load();
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.show(e.message);
      }
    }
  }

  Future<void> deleteReminder(String id) async {
    await posApi.deleteReminder(session, id);
    if (!isClosed) await load();
  }

  Future<void> sendWhatsApp({
    required String? phone,
    required String message,
  }) async {
    final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) return;
    final target = digits.length == 10 ? '91$digits' : digits;
    final url = Uri.parse(
      'https://wa.me/$target?text=${Uri.encodeComponent(message)}',
    );
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }
}

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({
    super.key,
    required this.posApi,
    required this.session,
  });

  final PosApi posApi;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<RemindersController>(
      global: false,
      init: RemindersController(posApi: posApi, session: session),
      builder: (c) {
        final payload = c.payload;
        final sub = payload?.subscriptionAlert;
        final isPlanUrgent =
            sub != null &&
            (sub.status != 'ACTIVE' ||
                (sub.daysLeft != null && sub.daysLeft! <= 7));

        return Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            title: const Text('Reminders & Platform Notices'),
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            actions: [
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedAdd01),
                tooltip: 'Add Reminder',
                onPressed: () => c.openCreateReminderSheet(context),
              ),
              IconButton(
                icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                onPressed: c.load,
              ),
            ],
          ),
          body: c.loading
              ? const Center(child: CircularProgressIndicator())
              : c.error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(c.error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: c.load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: c.load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      if (sub != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isPlanUrgent
                                ? PosTheme.amberSoft
                                : PosTheme.emeraldSoft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isPlanUrgent
                                  ? PosTheme.amber
                                  : PosTheme.emerald,
                            ),
                          ),
                          child: Row(
                            children: [
                              AppIcon(
                                isPlanUrgent
                                    ? HugeIcons.strokeRoundedAlert02
                                    : HugeIcons.strokeRoundedCheckmarkBadge01,
                                color: isPlanUrgent
                                    ? PosTheme.amber
                                    : PosTheme.emerald,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${sub.planName} Plan · ${sub.status}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      sub.daysLeft == null
                                          ? 'Active subscription'
                                          : sub.daysLeft! <= 0
                                          ? 'Subscription expired — contact Super Admin to renew.'
                                          : '${sub.daysLeft} day(s) remaining on current plan.',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: PosTheme.slate,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (payload != null) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _StockStatChip(
                                label: 'Low Stock',
                                count: payload.lowStockCount,
                                color: PosTheme.amber,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StockStatChip(
                                label: 'Expiring Soon',
                                count: payload.expiringSoonCount,
                                color: PosTheme.indigo,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _StockStatChip(
                                label: 'Expired',
                                count: payload.expiredCount,
                                color: PosTheme.danger,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Super Admin Notices & Store Tasks (${payload.reminders.length})',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  c.openCreateReminderSheet(context),
                              icon: const AppIcon(
                                HugeIcons.strokeRoundedAdd01,
                                size: 16,
                              ),
                              label: const Text('Add'),
                            ),
                          ],
                        ),
                        if (payload.reminders.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'No active notices or follow-ups.',
                                style: TextStyle(color: PosTheme.muted),
                              ),
                            ),
                          )
                        else
                          ...payload.reminders.map((r) {
                            final fromAdmin = r.createdBy == 'SUPER_ADMIN';
                            final done = r.status == 'DONE';
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: fromAdmin
                                                ? PosTheme.indigo.withValues(
                                                    alpha: 0.12,
                                                  )
                                                : PosTheme.emeraldSoft,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                          child: Text(
                                            fromAdmin ? 'SUPER ADMIN' : r.type,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: fromAdmin
                                                  ? PosTheme.indigo
                                                  : PosTheme.emerald,
                                            ),
                                          ),
                                        ),
                                        const Spacer(),
                                        if (!done)
                                          TextButton(
                                            onPressed: () =>
                                                c.setStatus(r, 'DONE'),
                                            child: const Text('Mark Done'),
                                          ),
                                        if (!fromAdmin)
                                          IconButton(
                                            icon: const AppIcon(
                                              HugeIcons.strokeRoundedDelete02,
                                              size: 18,
                                              color: PosTheme.danger,
                                            ),
                                            onPressed: () =>
                                                c.deleteReminder(r.id),
                                          ),
                                      ],
                                    ),
                                    Text(
                                      r.title,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13.5,
                                        decoration: done
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      r.message,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: PosTheme.slate,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        const SizedBox(height: 16),
                        Text(
                          'Udhaar Payment Due Reminders (${payload.dueCustomers.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (payload.dueCustomers.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'Zero pending Udhaar customer balances.',
                                style: TextStyle(color: PosTheme.muted),
                              ),
                            ),
                          )
                        else
                          ...payload.dueCustomers.map(
                            (dueCustomer) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                title: Text(
                                  dueCustomer.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                subtitle: Text(
                                  '${dueCustomer.phone ?? "No phone"} · Due: ${formatInr(dueCustomer.balanceDue)}',
                                ),
                                trailing:
                                    dueCustomer.phone != null &&
                                        dueCustomer.phone!.isNotEmpty
                                    ? IconButton(
                                        icon: const AppIcon(
                                          HugeIcons.strokeRoundedMessage02,
                                          color: PosTheme.emerald,
                                        ),
                                        tooltip: 'WhatsApp Udhaar Reminder',
                                        onPressed: () => c.sendWhatsApp(
                                          phone: dueCustomer.phone,
                                          message:
                                              'Namaste ${dueCustomer.name}, gentle payment reminder of ${formatInr(dueCustomer.balanceDue)} due at ${session.store?.name ?? "our store"}. Thank you!',
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _StockStatChip extends StatelessWidget {
  const _StockStatChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PosTheme.border),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: PosTheme.muted,
            ),
          ),
        ],
      ),
    );
  }
}
