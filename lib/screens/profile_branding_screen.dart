import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';

class ProfileBrandingScreen extends StatefulWidget {
  const ProfileBrandingScreen({
    super.key,
    required this.posApi,
    required this.session,
    required this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile> onStoreUpdated;

  @override
  State<ProfileBrandingScreen> createState() => _ProfileBrandingScreenState();
}

class _ProfileBrandingScreenState extends State<ProfileBrandingScreen> {
  final _userNameCtrl = TextEditingController();
  final _userPhoneCtrl = TextEditingController();
  final _curPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  final _storeNameCtrl = TextEditingController();
  final _taglineCtrl = TextEditingController();
  final _logoUrlCtrl = TextEditingController();
  final _prefixCtrl = TextEditingController();
  final _sigCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();

  List<BusinessCategoryModel> _categories = [];
  String _selectedCatCode = 'GENERAL';
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _userNameCtrl.dispose();
    _userPhoneCtrl.dispose();
    _curPassCtrl.dispose();
    _newPassCtrl.dispose();
    _storeNameCtrl.dispose();
    _taglineCtrl.dispose();
    _logoUrlCtrl.dispose();
    _prefixCtrl.dispose();
    _sigCtrl.dispose();
    _upiCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.posApi.fetchProfile(widget.session),
        widget.posApi.fetchStoreBranding(widget.session),
      ]);
      if (!mounted) return;
      final profile = results[0] as Map<String, dynamic>;
      final storeData = results[1]
          as ({StoreProfile store, List<BusinessCategoryModel> categories});
      final st = storeData.store;
      _userNameCtrl.text = (profile['name'] ?? widget.session.name).toString();
      _userPhoneCtrl.text = (profile['phone'] ?? '').toString();
      _storeNameCtrl.text = st.name;
      _taglineCtrl.text = st.tagline ?? '';
      _logoUrlCtrl.text = st.logoUrl ?? '';
      _prefixCtrl.text = st.invoicePrefix;
      _sigCtrl.text = st.signatureText ?? '';
      _upiCtrl.text = st.upiId ?? '';
      _categories = storeData.categories;
      _selectedCatCode = st.businessCategoryCode ?? st.category;
    } on PosApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: PosTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickLogoFile() async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (xfile == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final url = await widget.posApi.uploadProductImageFile(
        widget.session,
        xfile.path,
        name: '${_storeNameCtrl.text.trim()}_logo',
      );
      if (mounted) setState(() => _logoUrlCtrl.text = url);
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

  Future<void> _saveAll() async {
    setState(() => _saving = true);
    try {
      await widget.posApi.updateProfile(
        widget.session,
        name: _userNameCtrl.text.trim(),
        phone: _userPhoneCtrl.text.trim(),
        currentPassword: _curPassCtrl.text,
        newPassword: _newPassCtrl.text,
      );
      final updatedStore = await widget.posApi.updateStoreBranding(widget.session, {
        'name': _storeNameCtrl.text.trim(),
        'tagline': _taglineCtrl.text.trim(),
        'logoUrl': _logoUrlCtrl.text.trim(),
        'invoicePrefix': _prefixCtrl.text.trim().toUpperCase(),
        'signatureText': _sigCtrl.text.trim(),
        'upiId': _upiCtrl.text.trim(),
        'businessCategoryCode': _selectedCatCode,
      });
      widget.onStoreUpdated(updatedStore);
      if (!mounted) return;
      _curPassCtrl.clear();
      _newPassCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile & Bill Branding saved!'),
          backgroundColor: PosTheme.primary,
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
    return Scaffold(
      backgroundColor: PosTheme.bg,
      appBar: AppBar(
        backgroundColor: PosTheme.ink,
        foregroundColor: Colors.white,
        title: const Text('My Profile & Bill Branding'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: PosTheme.primary))
          : ListView(
              padding: const EdgeInsets.all(14),
              children: [
                _sectionCard('Store Logo & Bill Header', [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _logoUrlCtrl,
                          decoration: const InputDecoration(labelText: 'Store Logo URL', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(
                        onPressed: _saving ? null : _pickLogoFile,
                        icon: const Icon(Icons.upload_rounded),
                        label: const Text('Gallery'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _storeNameCtrl,
                    decoration: const InputDecoration(labelText: 'Shop Name on Bill *', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _taglineCtrl,
                    decoration: const InputDecoration(labelText: 'Bill Tagline / Slogan', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _prefixCtrl,
                          decoration: const InputDecoration(labelText: 'Invoice Prefix', border: OutlineInputBorder()),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _sigCtrl,
                          decoration: const InputDecoration(labelText: 'Signature Text', border: OutlineInputBorder()),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _upiCtrl,
                    decoration: const InputDecoration(labelText: 'Personal UPI ID (For QR)', border: OutlineInputBorder()),
                  ),
                  if (_categories.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _categories.any((c) => c.code == _selectedCatCode)
                          ? _selectedCatCode
                          : _categories.first.code,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Business Type / Market Category', border: OutlineInputBorder()),
                      items: _categories
                          .map((c) => DropdownMenuItem(value: c.code, child: Text(c.name, overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedCatCode = v);
                      },
                    ),
                  ],
                ]),
                const SizedBox(height: 12),
                _sectionCard('My Account & Password', [
                  TextField(
                    controller: _userNameCtrl,
                    decoration: const InputDecoration(labelText: 'Your Name', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _userPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _curPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'Current Password (only to change)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _newPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'New Password (optional)', border: OutlineInputBorder()),
                  ),
                ]),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: PosTheme.primary),
                    onPressed: _saving ? null : _saveAll,
                    child: Text(_saving ? 'Saving...' : 'Save Profile & Bill Branding', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _sectionCard(String title, List<Widget> children) {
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
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const Divider(height: 16),
          ...children,
        ],
      ),
    );
  }
}
