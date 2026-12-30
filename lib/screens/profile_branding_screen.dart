import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:image_picker/image_picker.dart';

import '../models/pos_models.dart';
import '../services/pos_api.dart';
import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class ProfileBrandingController extends GetxController {
  ProfileBrandingController({
    required this.posApi,
    required this.session,
    required this.onStoreUpdated,
  });

  final PosApi posApi;
  final UserSession session;
  final ValueChanged<StoreProfile> onStoreUpdated;

  final userNameCtrl = TextEditingController();
  final userPhoneCtrl = TextEditingController();
  final curPassCtrl = TextEditingController();
  final newPassCtrl = TextEditingController();

  final storeNameCtrl = TextEditingController();
  final taglineCtrl = TextEditingController();
  final logoUrlCtrl = TextEditingController();
  final prefixCtrl = TextEditingController();
  final sigCtrl = TextEditingController();
  final upiCtrl = TextEditingController();

  List<BusinessCategoryModel> categories = [];
  String selectedCatCode = 'GENERAL';
  bool loading = true;
  bool saving = false;

  @override
  void onInit() {
    super.onInit();
    load();
  }

  @override
  void onClose() {
    userNameCtrl.dispose();
    userPhoneCtrl.dispose();
    curPassCtrl.dispose();
    newPassCtrl.dispose();
    storeNameCtrl.dispose();
    taglineCtrl.dispose();
    logoUrlCtrl.dispose();
    prefixCtrl.dispose();
    sigCtrl.dispose();
    upiCtrl.dispose();
    super.onClose();
  }

  void setCategoryCode(String code) {
    selectedCatCode = code;
    update();
  }

  Future<void> load() async {
    loading = true;
    update();
    try {
      final results = await Future.wait([
        posApi.fetchProfile(session),
        posApi.fetchStoreBranding(session),
      ]);
      if (isClosed) return;
      final profile = results[0] as Map<String, dynamic>;
      final storeData = results[1]
          as ({StoreProfile store, List<BusinessCategoryModel> categories});
      final st = storeData.store;
      userNameCtrl.text = (profile['name'] ?? session.name).toString();
      userPhoneCtrl.text = (profile['phone'] ?? '').toString();
      storeNameCtrl.text = st.name;
      taglineCtrl.text = st.tagline ?? '';
      logoUrlCtrl.text = st.logoUrl ?? '';
      prefixCtrl.text = st.invoicePrefix;
      sigCtrl.text = st.signatureText ?? '';
      upiCtrl.text = st.upiId ?? '';
      categories = storeData.categories;
      selectedCatCode = st.businessCategoryCode ?? st.category;
    } on PosApiException catch (e) {
      if (!isClosed) {
        AppToast.error(e.message);
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> pickLogoFile() async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (xfile == null || isClosed) return;
    saving = true;
    update();
    try {
      final url = await posApi.uploadProductImageFile(
        session,
        xfile.path,
        name: '${storeNameCtrl.text.trim()}_logo',
      );
      if (!isClosed) {
        logoUrlCtrl.text = url;
        update();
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

  Future<void> saveAll() async {
    saving = true;
    update();
    try {
      await posApi.updateProfile(
        session,
        name: userNameCtrl.text.trim(),
        phone: userPhoneCtrl.text.trim(),
        currentPassword: curPassCtrl.text,
        newPassword: newPassCtrl.text,
      );
      final updatedStore = await posApi.updateStoreBranding(session, {
        'name': storeNameCtrl.text.trim(),
        'tagline': taglineCtrl.text.trim(),
        'logoUrl': logoUrlCtrl.text.trim(),
        'invoicePrefix': prefixCtrl.text.trim().toUpperCase(),
        'signatureText': sigCtrl.text.trim(),
        'upiId': upiCtrl.text.trim(),
        'businessCategoryCode': selectedCatCode,
      });
      onStoreUpdated(updatedStore);
      if (isClosed) return;
      curPassCtrl.clear();
      newPassCtrl.clear();
      AppToast.success('Profile & Bill Branding saved!');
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

class ProfileBrandingScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GetBuilder<ProfileBrandingController>(
      global: false,
      init: ProfileBrandingController(
        posApi: posApi,
        session: session,
        onStoreUpdated: onStoreUpdated,
      ),
      builder: (c) => Scaffold(
        backgroundColor: PosTheme.bg,
        appBar: AppBar(
          backgroundColor: PosTheme.ink,
          foregroundColor: Colors.white,
          title: const Text('My Profile & Bill Branding'),
        ),
        body: c.loading
            ? const Center(
                child: CircularProgressIndicator(color: PosTheme.primary),
              )
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  _sectionCard('Store Logo & Bill Header', [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: c.logoUrlCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Store Logo URL',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: c.saving ? null : c.pickLogoFile,
                          icon: const AppIcon(HugeIcons.strokeRoundedUpload01),
                          label: const Text('Gallery'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: c.storeNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Shop Name on Bill *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: c.taglineCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Bill Tagline / Slogan',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: c.prefixCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Invoice Prefix',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: c.sigCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Signature Text',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: c.upiCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Personal UPI ID (For QR)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (c.categories.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: c.categories
                                .any((cat) => cat.code == c.selectedCatCode)
                            ? c.selectedCatCode
                            : c.categories.first.code,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Business Type / Market Category',
                          border: OutlineInputBorder(),
                        ),
                        items: c.categories
                            .map(
                              (cat) => DropdownMenuItem(
                                value: cat.code,
                                child: Text(
                                  cat.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) c.setCategoryCode(v);
                        },
                      ),
                    ],
                  ]),
                  const SizedBox(height: 12),
                  _sectionCard('My Account & Password', [
                    TextField(
                      controller: c.userNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Your Name',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: c.userPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Mobile Number',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: c.curPassCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Current Password (only to change)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: c.newPassCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'New Password (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: PosTheme.primary,
                      ),
                      onPressed: c.saving ? null : c.saveAll,
                      child: Text(
                        c.saving
                            ? 'Saving...'
                            : 'Save Profile & Bill Branding',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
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
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const Divider(height: 16),
          ...children,
        ],
      ),
    );
  }
}
