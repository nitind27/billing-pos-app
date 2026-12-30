import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class StoreSettingsController extends GetxController {
  StoreSettingsController({
    required this.posApi,
    required this.session,
    required this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile> onStoreUpdated;

  // Store & UPI tab
  late final TextEditingController nameCtrl;
  late final TextEditingController phoneCtrl;
  late final TextEditingController altPhoneCtrl;
  late final TextEditingController addressCtrl;
  late final TextEditingController cityCtrl;
  late final TextEditingController stateCtrl;
  late final TextEditingController gstinCtrl;
  late final TextEditingController hsnCtrl;
  late final TextEditingController upiIdCtrl;
  late final TextEditingController upiNameCtrl;
  late final TextEditingController footerCtrl;

  late bool gstEnabled;
  late bool taxInclusive;
  late bool showUpiQrOnScanner;
  bool saving = false;

  // WhatsApp & SMS API tab
  bool loadingMsg = true;
  bool savingMsg = false;
  bool whatsappEnabled = false;
  String whatsappProvider = 'META_CLOUD';
  final TextEditingController waPhoneIdCtrl = TextEditingController();
  final TextEditingController waTokenCtrl = TextEditingController();
  final TextEditingController waWebhookCtrl = TextEditingController();
  String waTokenPreview = '';
  bool smsEnabled = false;
  String smsProvider = 'FAST2SMS';
  final TextEditingController smsKeyCtrl = TextEditingController();
  final TextEditingController smsSenderCtrl = TextEditingController();
  final TextEditingController smsTemplateCtrl = TextEditingController();
  final TextEditingController smsWebhookCtrl = TextEditingController();
  String smsKeyPreview = '';
  bool autoSendWa = false;
  bool autoSendSms = false;
  late final TextEditingController testPhoneCtrl;
  bool sendingTest = false;

  // Sent Logs tab
  List<Map<String, dynamic>> logs = [];
  bool loadingLogs = false;

  @override
  void onInit() {
    super.onInit();
    final s = session.store;
    nameCtrl = TextEditingController(text: s?.name ?? '');
    phoneCtrl = TextEditingController(text: s?.phone ?? '');
    altPhoneCtrl = TextEditingController(text: s?.altPhone ?? '');
    addressCtrl = TextEditingController(text: s?.address ?? '');
    cityCtrl = TextEditingController(text: s?.city ?? '');
    stateCtrl = TextEditingController(text: s?.state ?? '');
    gstinCtrl = TextEditingController(text: s?.gstin ?? '');
    hsnCtrl = TextEditingController(text: s?.defaultHsn ?? '');
    upiIdCtrl = TextEditingController(text: s?.upiId ?? '');
    upiNameCtrl = TextEditingController(text: s?.upiName ?? s?.name ?? '');
    footerCtrl = TextEditingController(text: s?.footerNote ?? '');
    testPhoneCtrl = TextEditingController(text: s?.phone ?? '');
    gstEnabled = s?.gstEnabled ?? true;
    taxInclusive = s?.taxInclusive ?? true;
    showUpiQrOnScanner = s?.showUpiQrOnScanner ?? false;

    loadMessaging();
    loadLogs();
  }

  @override
  void onClose() {
    nameCtrl.dispose();
    phoneCtrl.dispose();
    altPhoneCtrl.dispose();
    addressCtrl.dispose();
    cityCtrl.dispose();
    stateCtrl.dispose();
    gstinCtrl.dispose();
    hsnCtrl.dispose();
    upiIdCtrl.dispose();
    upiNameCtrl.dispose();
    footerCtrl.dispose();
    waPhoneIdCtrl.dispose();
    waTokenCtrl.dispose();
    waWebhookCtrl.dispose();
    smsKeyCtrl.dispose();
    smsSenderCtrl.dispose();
    smsTemplateCtrl.dispose();
    smsWebhookCtrl.dispose();
    testPhoneCtrl.dispose();
    super.onClose();
  }

  void setShowUpiQrOnScanner(bool v) {
    showUpiQrOnScanner = v;
    update();
  }

  void setGstEnabled(bool v) {
    gstEnabled = v;
    update();
  }

  void setTaxInclusive(bool v) {
    taxInclusive = v;
    update();
  }

  void setWhatsappEnabled(bool v) {
    whatsappEnabled = v;
    update();
  }

  void setWhatsappProvider(String? v) {
    whatsappProvider = v ?? 'META_CLOUD';
    update();
  }

  void setAutoSendWa(bool v) {
    autoSendWa = v;
    update();
  }

  void setSmsEnabled(bool v) {
    smsEnabled = v;
    update();
  }

  void setSmsProvider(String? v) {
    smsProvider = v ?? 'FAST2SMS';
    update();
  }

  void setAutoSendSms(bool v) {
    autoSendSms = v;
    update();
  }

  Future<void> loadMessaging() async {
    try {
      final c = await posApi.fetchMessagingConfig(session);
      if (isClosed) return;
      whatsappEnabled = c['whatsappEnabled'] == true;
      final wp = (c['whatsappProvider'] ?? 'META_CLOUD').toString();
      whatsappProvider = ['META_CLOUD', 'CUSTOM_WEBHOOK', 'WA_LINK'].contains(wp)
          ? wp
          : 'META_CLOUD';
      waPhoneIdCtrl.text = (c['whatsappPhoneId'] ?? '').toString();
      waTokenPreview = (c['whatsappTokenPreview'] ?? '').toString();
      waWebhookCtrl.text = (c['whatsappWebhookUrl'] ?? '').toString();
      smsEnabled = c['smsEnabled'] == true;
      final sp = (c['smsProvider'] ?? 'FAST2SMS').toString();
      smsProvider = ['FAST2SMS', 'MSG91', 'CUSTOM_WEBHOOK'].contains(sp)
          ? sp
          : 'FAST2SMS';
      smsKeyPreview = (c['smsApiKeyPreview'] ?? '').toString();
      smsSenderCtrl.text = (c['smsSenderId'] ?? '').toString();
      smsTemplateCtrl.text = (c['smsTemplateId'] ?? '').toString();
      smsWebhookCtrl.text = (c['smsWebhookUrl'] ?? '').toString();
      autoSendWa = c['autoSendInvoiceWhatsapp'] == true;
      autoSendSms = c['autoSendInvoiceSms'] == true;
      update();
    } catch (_) {
      // ignore offline
    } finally {
      if (!isClosed) {
        loadingMsg = false;
        update();
      }
    }
  }

  Future<void> loadLogs() async {
    loadingLogs = true;
    update();
    try {
      final items = await posApi.fetchMessageLogs(session);
      if (!isClosed) {
        logs = items;
        update();
      }
    } catch (_) {
      // ignore offline
    } finally {
      if (!isClosed) {
        loadingLogs = false;
        update();
      }
    }
  }

  Future<void> saveStore() async {
    saving = true;
    update();
    try {
      final updated = await posApi.updateStoreSettings(session, {
        'name': nameCtrl.text.trim(),
        'phone': phoneCtrl.text.trim(),
        'altPhone': altPhoneCtrl.text.trim(),
        'address': addressCtrl.text.trim(),
        'city': cityCtrl.text.trim(),
        'state': stateCtrl.text.trim(),
        'gstin': gstinCtrl.text.trim().toUpperCase(),
        'defaultHsn': hsnCtrl.text.trim().toUpperCase(),
        'upiId': upiIdCtrl.text.trim(),
        'upiName': upiNameCtrl.text.trim(),
        'footerNote': footerCtrl.text.trim(),
        'gstEnabled': gstEnabled,
        'taxInclusive': taxInclusive,
        'showUpiQrOnScanner': showUpiQrOnScanner,
      });
      onStoreUpdated(updated);
      if (!isClosed) {
        AppToast.success('Store & UPI settings saved!');
      }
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

  Future<void> saveMessaging() async {
    savingMsg = true;
    update();
    try {
      final payload = <String, dynamic>{
        'whatsappEnabled': whatsappEnabled,
        'whatsappProvider': whatsappProvider,
        'whatsappPhoneId': waPhoneIdCtrl.text.trim(),
        if (waTokenCtrl.text.trim().isNotEmpty) 'whatsappToken': waTokenCtrl.text.trim(),
        'whatsappWebhookUrl': waWebhookCtrl.text.trim(),
        'smsEnabled': smsEnabled,
        'smsProvider': smsProvider,
        if (smsKeyCtrl.text.trim().isNotEmpty) 'smsApiKey': smsKeyCtrl.text.trim(),
        'smsSenderId': smsSenderCtrl.text.trim(),
        'smsTemplateId': smsTemplateCtrl.text.trim(),
        'smsWebhookUrl': smsWebhookCtrl.text.trim(),
        'autoSendInvoiceWhatsapp': autoSendWa,
        'autoSendInvoiceSms': autoSendSms,
      };
      final saved = await posApi.saveMessagingConfig(session, payload);
      if (isClosed) return;
      waTokenCtrl.clear();
      smsKeyCtrl.clear();
      waTokenPreview = (saved['whatsappTokenPreview'] ?? waTokenPreview).toString();
      smsKeyPreview = (saved['smsApiKeyPreview'] ?? smsKeyPreview).toString();
      update();
      AppToast.success('WhatsApp & SMS API settings saved!');
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      if (!isClosed) {
        savingMsg = false;
        update();
      }
    }
  }

  Future<void> sendTest(String channel) async {
    if (testPhoneCtrl.text.trim().isEmpty) return;
    sendingTest = true;
    update();
    try {
      final res = await posApi.sendTestMessage(
        session,
        channel: channel,
        phone: testPhoneCtrl.text.trim(),
      );
      loadLogs();
      if (res['status'] == 'WA_LINK' && res['fallbackUrl'] != null) {
        final uri = Uri.tryParse(res['fallbackUrl'].toString());
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } else if (!isClosed) {
        AppToast.success(
          '$channel test message sent via ${res['provider'] ?? 'Gateway'}!',
        );
      }
    } on PosApiException catch (e) {
      loadLogs();
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      if (!isClosed) {
        sendingTest = false;
        update();
      }
    }
  }
}

class StoreSettingsScreen extends StatelessWidget {
  const StoreSettingsScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.onStoreUpdated,
    this.initialTab = 0,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile> onStoreUpdated;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<StoreSettingsController>(
      global: false,
      init: StoreSettingsController(
        posApi: posApi,
        session: session,
        onStoreUpdated: onStoreUpdated,
      ),
      builder: (c) => DefaultTabController(
        length: 3,
        initialIndex: initialTab,
        child: Scaffold(
          backgroundColor: PosTheme.bg,
          appBar: AppBar(
            title: const Text('Store, UPI, WhatsApp & SMS'),
            backgroundColor: PosTheme.ink,
            foregroundColor: Colors.white,
            bottom: const TabBar(
              indicatorColor: Color(0xFF34D399),
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              tabs: [
                Tab(text: 'Store & UPI'),
                Tab(text: 'WhatsApp / SMS'),
                Tab(text: 'Sent Logs'),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              // TAB 1: Store & UPI
              ListView(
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
                          controller: c.nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Store Name',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: c.phoneCtrl,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  labelText: 'Phone Number',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: c.altPhoneCtrl,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  labelText: 'Alt Phone',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: c.addressCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Address',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: c.cityCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'City',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: c.stateCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'State',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: c.gstinCtrl,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  labelText: 'GSTIN (optional)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: c.hsnCtrl,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  labelText: 'Default HSN/SAC',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: c.footerCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Invoice Footer / Terms Note',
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
                          controller: c.upiIdCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Personal / Business UPI ID *',
                            hintText: 'yourshop@okicici',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: c.upiNameCtrl,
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
                          value: c.showUpiQrOnScanner,
                          onChanged: c.setShowUpiQrOnScanner,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Enable GST Tax',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          value: c.gstEnabled,
                          onChanged: c.setGstEnabled,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Tax Inclusive Pricing',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                          value: c.taxInclusive,
                          onChanged: c.setTaxInclusive,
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
                    onPressed: c.saving ? null : c.saveStore,
                    icon: const AppIcon(HugeIcons.strokeRoundedFloppyDisk),
                    label: Text(
                      c.saving ? 'Saving...' : 'Save Store Settings',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ],
              ),

              // TAB 2: WhatsApp Business API & SMS Gateway
              c.loadingMsg
                  ? const Center(child: CircularProgressIndicator())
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
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'WhatsApp Business API',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Switch(
                                    value: c.whatsappEnabled,
                                    onChanged: c.setWhatsappEnabled,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                initialValue: c.whatsappProvider,
                                decoration: const InputDecoration(
                                  labelText: 'WhatsApp Provider',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'META_CLOUD',
                                    child: Text('Meta WhatsApp Cloud API'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'CUSTOM_WEBHOOK',
                                    child: Text('Interakt / WATI / AiSensy Webhook'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'WA_LINK',
                                    child: Text('Click-to-WhatsApp Link (No Key)'),
                                  ),
                                ],
                                onChanged: c.setWhatsappProvider,
                              ),
                              if (c.whatsappProvider == 'META_CLOUD') ...[
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.waPhoneIdCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Meta Phone Number ID',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ],
                              if (c.whatsappProvider == 'CUSTOM_WEBHOOK') ...[
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.waWebhookCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Webhook POST URL',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ],
                              if (c.whatsappProvider != 'WA_LINK') ...[
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.waTokenCtrl,
                                  obscureText: true,
                                  decoration: InputDecoration(
                                    labelText: c.waTokenPreview.isNotEmpty
                                        ? 'Access Token (Saved: ${c.waTokenPreview})'
                                        : 'Access Token / API Key',
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ],
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Auto-Send Invoice on WhatsApp',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                value: c.autoSendWa,
                                onChanged: c.setAutoSendWa,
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
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'SMS Gateway API',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Switch(
                                    value: c.smsEnabled,
                                    onChanged: c.setSmsEnabled,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                initialValue: c.smsProvider,
                                decoration: const InputDecoration(
                                  labelText: 'SMS Provider',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'FAST2SMS', child: Text('FAST2SMS')),
                                  DropdownMenuItem(value: 'MSG91', child: Text('MSG91')),
                                  DropdownMenuItem(
                                    value: 'CUSTOM_WEBHOOK',
                                    child: Text('Custom Webhook'),
                                  ),
                                ],
                                onChanged: c.setSmsProvider,
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: c.smsKeyCtrl,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: c.smsKeyPreview.isNotEmpty
                                      ? 'SMS API Key (Saved: ${c.smsKeyPreview})'
                                      : 'SMS API Key',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: c.smsSenderCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Sender ID',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: c.smsTemplateCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'DLT Template ID',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (c.smsProvider == 'CUSTOM_WEBHOOK') ...[
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.smsWebhookCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'SMS Webhook URL',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ],
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Auto-Send Invoice SMS',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                value: c.autoSendSms,
                                onChanged: c.setAutoSendSms,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.primary,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: c.savingMsg ? null : c.saveMessaging,
                          icon: const AppIcon(HugeIcons.strokeRoundedFloppyDisk),
                          label: Text(
                            c.savingMsg
                                ? 'Saving Gateway...'
                                : 'Save WhatsApp & SMS Settings',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: PosTheme.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Test WhatsApp / SMS Delivery',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: c.testPhoneCtrl,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  labelText: 'Recipient Mobile Number',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: c.sendingTest
                                          ? null
                                          : () => c.sendTest('WHATSAPP'),
                                      child: const Text('Test WhatsApp'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: c.sendingTest
                                          ? null
                                          : () => c.sendTest('SMS'),
                                      child: const Text('Test SMS'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

              // TAB 3: Sent Message Logs
              c.loadingLogs
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: c.loadLogs,
                      child: c.logs.isEmpty
                          ? ListView(
                              padding: const EdgeInsets.all(24),
                              children: const [
                                Text(
                                  'Abhi tak koi WhatsApp / SMS message log nahi hai.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: PosTheme.muted),
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.all(14),
                              itemCount: c.logs.length,
                              itemBuilder: (_, i) {
                                final l = c.logs[i];
                                final status = (l['status'] ?? '').toString();
                                final isOk = status == 'SENT' || status == 'WA_LINK';
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: PosTheme.border),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            '${l['channel']} · ${l['provider']}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const Spacer(),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isOk
                                                  ? PosTheme.emeraldSoft
                                                  : const Color(0xFFFFE4E6),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              status,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: isOk
                                                    ? PosTheme.emerald
                                                    : PosTheme.danger,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'To: ${l['recipientName'] ?? 'Customer'} (${l['recipientPhone'] ?? '-'})',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      if ((l['body'] ?? '').toString().isNotEmpty)
                                        Text(
                                          l['body'].toString(),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
