import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class StoreSettingsScreen extends StatefulWidget {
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
  State<StoreSettingsScreen> createState() => _StoreSettingsScreenState();
}

class _StoreSettingsScreenState extends State<StoreSettingsScreen> {
  // Store & UPI tab
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _altPhoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _stateCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _hsnCtrl;
  late final TextEditingController _upiIdCtrl;
  late final TextEditingController _upiNameCtrl;
  late final TextEditingController _footerCtrl;

  late bool _gstEnabled;
  late bool _taxInclusive;
  late bool _showUpiQrOnScanner;
  bool _saving = false;

  // WhatsApp & SMS API tab
  bool _loadingMsg = true;
  bool _savingMsg = false;
  bool _whatsappEnabled = false;
  String _whatsappProvider = 'META_CLOUD';
  final TextEditingController _waPhoneIdCtrl = TextEditingController();
  final TextEditingController _waTokenCtrl = TextEditingController();
  final TextEditingController _waWebhookCtrl = TextEditingController();
  String _waTokenPreview = '';
  bool _smsEnabled = false;
  String _smsProvider = 'FAST2SMS';
  final TextEditingController _smsKeyCtrl = TextEditingController();
  final TextEditingController _smsSenderCtrl = TextEditingController();
  final TextEditingController _smsTemplateCtrl = TextEditingController();
  final TextEditingController _smsWebhookCtrl = TextEditingController();
  String _smsKeyPreview = '';
  bool _autoSendWa = false;
  bool _autoSendSms = false;
  late final TextEditingController _testPhoneCtrl;
  bool _sendingTest = false;

  // Sent Logs tab
  List<Map<String, dynamic>> _logs = [];
  bool _loadingLogs = false;

  @override
  void initState() {
    super.initState();
    final s = widget.session.store;
    _nameCtrl = TextEditingController(text: s?.name ?? '');
    _phoneCtrl = TextEditingController(text: s?.phone ?? '');
    _altPhoneCtrl = TextEditingController(text: s?.altPhone ?? '');
    _addressCtrl = TextEditingController(text: s?.address ?? '');
    _cityCtrl = TextEditingController(text: s?.city ?? '');
    _stateCtrl = TextEditingController(text: s?.state ?? '');
    _gstinCtrl = TextEditingController(text: s?.gstin ?? '');
    _hsnCtrl = TextEditingController(text: s?.defaultHsn ?? '');
    _upiIdCtrl = TextEditingController(text: s?.upiId ?? '');
    _upiNameCtrl = TextEditingController(text: s?.upiName ?? s?.name ?? '');
    _footerCtrl = TextEditingController(text: s?.footerNote ?? '');
    _testPhoneCtrl = TextEditingController(text: s?.phone ?? '');
    _gstEnabled = s?.gstEnabled ?? true;
    _taxInclusive = s?.taxInclusive ?? true;
    _showUpiQrOnScanner = s?.showUpiQrOnScanner ?? false;

    _loadMessaging();
    _loadLogs();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _altPhoneCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _gstinCtrl.dispose();
    _hsnCtrl.dispose();
    _upiIdCtrl.dispose();
    _upiNameCtrl.dispose();
    _footerCtrl.dispose();
    _waPhoneIdCtrl.dispose();
    _waTokenCtrl.dispose();
    _waWebhookCtrl.dispose();
    _smsKeyCtrl.dispose();
    _smsSenderCtrl.dispose();
    _smsTemplateCtrl.dispose();
    _smsWebhookCtrl.dispose();
    _testPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMessaging() async {
    try {
      final c = await widget.posApi.fetchMessagingConfig(widget.session);
      if (!mounted) return;
      setState(() {
        _whatsappEnabled = c['whatsappEnabled'] == true;
        final wp = (c['whatsappProvider'] ?? 'META_CLOUD').toString();
        _whatsappProvider = ['META_CLOUD', 'CUSTOM_WEBHOOK', 'WA_LINK'].contains(wp)
            ? wp
            : 'META_CLOUD';
        _waPhoneIdCtrl.text = (c['whatsappPhoneId'] ?? '').toString();
        _waTokenPreview = (c['whatsappTokenPreview'] ?? '').toString();
        _waWebhookCtrl.text = (c['whatsappWebhookUrl'] ?? '').toString();
        _smsEnabled = c['smsEnabled'] == true;
        final sp = (c['smsProvider'] ?? 'FAST2SMS').toString();
        _smsProvider = ['FAST2SMS', 'MSG91', 'CUSTOM_WEBHOOK'].contains(sp)
            ? sp
            : 'FAST2SMS';
        _smsKeyPreview = (c['smsApiKeyPreview'] ?? '').toString();
        _smsSenderCtrl.text = (c['smsSenderId'] ?? '').toString();
        _smsTemplateCtrl.text = (c['smsTemplateId'] ?? '').toString();
        _smsWebhookCtrl.text = (c['smsWebhookUrl'] ?? '').toString();
        _autoSendWa = c['autoSendInvoiceWhatsapp'] == true;
        _autoSendSms = c['autoSendInvoiceSms'] == true;
      });
    } catch (_) {
      // ignore offline
    } finally {
      if (mounted) setState(() => _loadingMsg = false);
    }
  }

  Future<void> _loadLogs() async {
    setState(() => _loadingLogs = true);
    try {
      final items = await widget.posApi.fetchMessageLogs(widget.session);
      if (mounted) setState(() => _logs = items);
    } catch (_) {
      // ignore offline
    } finally {
      if (mounted) setState(() => _loadingLogs = false);
    }
  }

  Future<void> _saveStore() async {
    setState(() => _saving = true);
    try {
      final updated = await widget.posApi.updateStoreSettings(widget.session, {
        'name': _nameCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'altPhone': _altPhoneCtrl.text.trim(),
        'address': _addressCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'state': _stateCtrl.text.trim(),
        'gstin': _gstinCtrl.text.trim().toUpperCase(),
        'defaultHsn': _hsnCtrl.text.trim().toUpperCase(),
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

  Future<void> _saveMessaging() async {
    setState(() => _savingMsg = true);
    try {
      final payload = <String, dynamic>{
        'whatsappEnabled': _whatsappEnabled,
        'whatsappProvider': _whatsappProvider,
        'whatsappPhoneId': _waPhoneIdCtrl.text.trim(),
        if (_waTokenCtrl.text.trim().isNotEmpty) 'whatsappToken': _waTokenCtrl.text.trim(),
        'whatsappWebhookUrl': _waWebhookCtrl.text.trim(),
        'smsEnabled': _smsEnabled,
        'smsProvider': _smsProvider,
        if (_smsKeyCtrl.text.trim().isNotEmpty) 'smsApiKey': _smsKeyCtrl.text.trim(),
        'smsSenderId': _smsSenderCtrl.text.trim(),
        'smsTemplateId': _smsTemplateCtrl.text.trim(),
        'smsWebhookUrl': _smsWebhookCtrl.text.trim(),
        'autoSendInvoiceWhatsapp': _autoSendWa,
        'autoSendInvoiceSms': _autoSendSms,
      };
      final saved = await widget.posApi.saveMessagingConfig(widget.session, payload);
      if (!mounted) return;
      setState(() {
        _waTokenCtrl.clear();
        _smsKeyCtrl.clear();
        _waTokenPreview = (saved['whatsappTokenPreview'] ?? _waTokenPreview).toString();
        _smsKeyPreview = (saved['smsApiKeyPreview'] ?? _smsKeyPreview).toString();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('WhatsApp & SMS API settings saved!'),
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
      if (mounted) setState(() => _savingMsg = false);
    }
  }

  Future<void> _sendTest(String channel) async {
    if (_testPhoneCtrl.text.trim().isEmpty) return;
    setState(() => _sendingTest = true);
    try {
      final res = await widget.posApi.sendTestMessage(
        widget.session,
        channel: channel,
        phone: _testPhoneCtrl.text.trim(),
      );
      _loadLogs();
      if (res['status'] == 'WA_LINK' && res['fallbackUrl'] != null) {
        final uri = Uri.tryParse(res['fallbackUrl'].toString());
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$channel test message sent via ${res['provider'] ?? 'Gateway'}!'),
            backgroundColor: PosTheme.emerald,
          ),
        );
      }
    } on PosApiException catch (e) {
      _loadLogs();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab,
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
                        controller: _nameCtrl,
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
                              controller: _phoneCtrl,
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
                              controller: _altPhoneCtrl,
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
                        controller: _addressCtrl,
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
                              controller: _cityCtrl,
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
                              controller: _stateCtrl,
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
                              controller: _gstinCtrl,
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
                              controller: _hsnCtrl,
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
                        controller: _footerCtrl,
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
                  onPressed: _saving ? null : _saveStore,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(
                    _saving ? 'Saving...' : 'Save Store Settings',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ],
            ),

            // TAB 2: WhatsApp Business API & SMS Gateway
            _loadingMsg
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
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                ),
                                Switch(
                                  value: _whatsappEnabled,
                                  onChanged: (v) => setState(() => _whatsappEnabled = v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              initialValue: _whatsappProvider,
                              decoration: const InputDecoration(
                                labelText: 'WhatsApp Provider',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'META_CLOUD', child: Text('Meta WhatsApp Cloud API')),
                                DropdownMenuItem(value: 'CUSTOM_WEBHOOK', child: Text('Interakt / WATI / AiSensy Webhook')),
                                DropdownMenuItem(value: 'WA_LINK', child: Text('Click-to-WhatsApp Link (No Key)')),
                              ],
                              onChanged: (v) => setState(() => _whatsappProvider = v ?? 'META_CLOUD'),
                            ),
                            if (_whatsappProvider == 'META_CLOUD') ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _waPhoneIdCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Meta Phone Number ID',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                            if (_whatsappProvider == 'CUSTOM_WEBHOOK') ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _waWebhookCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Webhook POST URL',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                            if (_whatsappProvider != 'WA_LINK') ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _waTokenCtrl,
                                obscureText: true,
                                decoration: InputDecoration(
                                  labelText: _waTokenPreview.isNotEmpty
                                      ? 'Access Token (Saved: $_waTokenPreview)'
                                      : 'Access Token / API Key',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Auto-Send Invoice on WhatsApp',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              value: _autoSendWa,
                              onChanged: (v) => setState(() => _autoSendWa = v),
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
                                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                ),
                                Switch(
                                  value: _smsEnabled,
                                  onChanged: (v) => setState(() => _smsEnabled = v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              initialValue: _smsProvider,
                              decoration: const InputDecoration(
                                labelText: 'SMS Provider',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(value: 'FAST2SMS', child: Text('FAST2SMS')),
                                DropdownMenuItem(value: 'MSG91', child: Text('MSG91')),
                                DropdownMenuItem(value: 'CUSTOM_WEBHOOK', child: Text('Custom Webhook')),
                              ],
                              onChanged: (v) => setState(() => _smsProvider = v ?? 'FAST2SMS'),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _smsKeyCtrl,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: _smsKeyPreview.isNotEmpty
                                    ? 'SMS API Key (Saved: $_smsKeyPreview)'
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
                                    controller: _smsSenderCtrl,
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
                                    controller: _smsTemplateCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'DLT Template ID',
                                      border: OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_smsProvider == 'CUSTOM_WEBHOOK') ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _smsWebhookCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'SMS Webhook URL',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ],
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Auto-Send Invoice SMS',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                              value: _autoSendSms,
                              onChanged: (v) => setState(() => _autoSendSms = v),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: PosTheme.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _savingMsg ? null : _saveMessaging,
                        icon: const Icon(Icons.save_rounded),
                        label: Text(_savingMsg ? 'Saving Gateway...' : 'Save WhatsApp & SMS Settings',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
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
                            const Text('Test WhatsApp / SMS Delivery', style: TextStyle(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _testPhoneCtrl,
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
                                    onPressed: _sendingTest ? null : () => _sendTest('WHATSAPP'),
                                    child: const Text('Test WhatsApp'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: _sendingTest ? null : () => _sendTest('SMS'),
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
            _loadingLogs
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _loadLogs,
                    child: _logs.isEmpty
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
                            itemCount: _logs.length,
                            itemBuilder: (_, i) {
                              final l = _logs[i];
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
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                                        ),
                                        const Spacer(),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: isOk ? PosTheme.emeraldSoft : const Color(0xFFFFE4E6),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            status,
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              color: isOk ? PosTheme.emerald : PosTheme.danger,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'To: ${l['recipientName'] ?? 'Customer'} (${l['recipientPhone'] ?? '-'})',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                    ),
                                    if ((l['body'] ?? '').toString().isNotEmpty)
                                      Text(
                                        l['body'].toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, color: PosTheme.muted),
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
    );
  }
}
