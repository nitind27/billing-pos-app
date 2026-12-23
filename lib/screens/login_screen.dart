import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../services/scanner_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/customer_avatar.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.posApi,
    required this.onLoggedIn,
    required this.onOpenScannerOnly,
    this.customerApi,
    this.onCustomerLoggedIn,
  });

  final PosApi posApi;
  final ValueChanged<UserSession> onLoggedIn;
  final VoidCallback onOpenScannerOnly;
  final CustomerApi? customerApi;
  final ValueChanged<CustomerSession>? onCustomerLoggedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _urlController = TextEditingController(
    text: ScannerApi.defaultServerUrl,
  );
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  // Customer / User Panel self-login & registration controllers
  final _custNameCtrl = TextEditingController();
  final _custPhoneCtrl = TextEditingController();
  final _custEmailCtrl = TextEditingController();
  final _custCityCtrl = TextEditingController();
  final _custAddrCtrl = TextEditingController();
  final _custPassCtrl = TextEditingController();

  bool _isCustomerPortal = false;
  bool _isCustomerRegister = false;
  String? _custPhotoDataUrl;
  bool _showServerField = false;
  bool _obscurePassword = true;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _custNameCtrl.dispose();
    _custPhoneCtrl.dispose();
    _custEmailCtrl.dispose();
    _custCityCtrl.dispose();
    _custAddrCtrl.dispose();
    _custPassCtrl.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration({
    required String label,
    String? hint,
    IconData? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 20) : null,
      suffixIcon: suffixIcon,
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PosTheme.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PosTheme.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: PosTheme.primary, width: 1.8),
      ),
    );
  }

  Future<void> _pickCustomerPhoto() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 360,
      maxHeight: 360,
      imageQuality: 70,
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    setState(
      () => _custPhotoDataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}',
    );
  }

  Future<void> _submitCustomer({
    String? overridePhone,
    String? overridePassword,
  }) async {
    if (overridePhone != null) _custPhoneCtrl.text = overridePhone;
    if (overridePassword != null) _custPassCtrl.text = overridePassword;

    final api = widget.customerApi ?? CustomerApi();
    final phoneOrEmail = _custPhoneCtrl.text.trim();
    final pass = _custPassCtrl.text;

    if (_isCustomerRegister) {
      if (_custNameCtrl.text.trim().length < 2) {
        setState(() => _error = 'Please enter your full name.');
        return;
      }
      if (phoneOrEmail.replaceAll(RegExp(r'\D'), '').length < 10) {
        setState(
          () => _error = 'Please enter your 10-digit mobile contact number.',
        );
        return;
      }
      if (pass.length < 6) {
        setState(() => _error = 'Password must be at least 6 characters.');
        return;
      }
    } else if (phoneOrEmail.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Contact number and password are required.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final CustomerSession cs = _isCustomerRegister
          ? await api.register(
              serverUrl: _urlController.text,
              name: _custNameCtrl.text.trim(),
              phone: phoneOrEmail,
              password: pass,
              email: _custEmailCtrl.text.trim(),
              city: _custCityCtrl.text.trim(),
              address: _custAddrCtrl.text.trim(),
              photoUrl: _custPhotoDataUrl,
            )
          : await api.login(
              serverUrl: _urlController.text,
              phoneOrEmail: phoneOrEmail,
              password: pass,
            );
      if (!mounted) return;
      widget.onCustomerLoggedIn?.call(cs);
    } on PosApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to connect. Check internet & server URL.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit({
    String? overrideEmail,
    String? overridePassword,
  }) async {
    if (overrideEmail != null) _emailController.text = overrideEmail;
    if (overridePassword != null) _passwordController.text = overridePassword;

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Email and password are required.');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final session = await widget.posApi.login(
        serverUrl: _urlController.text,
        email: email,
        password: password,
      );
      if (!mounted) return;
      widget.onLoggedIn(session);
    } on PosApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'Unable to sign in. Check internet & server URL.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final headerGradient = _isCustomerPortal
        ? const [Color(0xFF0F172A), Color(0xFF1E1B4B), Color(0xFF065F46)]
        : const [PosTheme.ink, PosTheme.inkDeep, Color(0xFF064E3B)];

    return Scaffold(
      backgroundColor: PosTheme.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Adaptive Brand Header (Store Portal vs Customer Portal)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: headerGradient,
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: PosTheme.ink.withValues(alpha: 0.2),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: _isCustomerPortal
                                    ? const Color(0xFF34D399)
                                    : PosTheme.primaryBright,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                _isCustomerPortal
                                    ? Icons.storefront_rounded
                                    : Icons.shopping_bag_outlined,
                                color: PosTheme.inkDeep,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _isCustomerPortal
                                        ? 'VastraBill Customer'
                                        : 'VastraBill POS',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  Text(
                                    _isCustomerPortal
                                        ? 'Stores, Orders, Digital Bills & Khata'
                                        : 'Store Billing & Staff Portal',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF6EE7B7),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => setState(
                                () => _showServerField = !_showServerField,
                              ),
                              tooltip: 'Change Server URL',
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.1,
                                ),
                              ),
                              icon: Icon(
                                Icons.dns_rounded,
                                size: 18,
                                color: _showServerField
                                    ? const Color(0xFF6EE7B7)
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _isCustomerPortal
                              ? const [
                                  _FeaturePill(
                                    Icons.store_mall_directory_rounded,
                                    'All Store Types',
                                  ),
                                  _FeaturePill(
                                    Icons.receipt_long_rounded,
                                    'PDF Bills',
                                  ),
                                  _FeaturePill(
                                    Icons.account_balance_wallet_rounded,
                                    'Points & Khata',
                                  ),
                                ]
                              : const [
                                  _FeaturePill(
                                    Icons.receipt_long_rounded,
                                    '80mm & A4 Bills',
                                  ),
                                  _FeaturePill(
                                    Icons.qr_code_scanner_rounded,
                                    'Live Scan',
                                  ),
                                  _FeaturePill(
                                    Icons.currency_rupee_rounded,
                                    'Direct UPI',
                                  ),
                                ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Unified Portal Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: PosTheme.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Portal Switch: Store & Staff Sign In | User / Customer
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _SegmentPillButton(
                                  label: 'Store & Staff Sign In',
                                  selected: !_isCustomerPortal,
                                  activeColor: PosTheme.ink,
                                  onTap: () => setState(() {
                                    _isCustomerPortal = false;
                                    _error = null;
                                  }),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: _SegmentPillButton(
                                  label: 'User / Customer',
                                  selected: _isCustomerPortal,
                                  activeColor: PosTheme.primary,
                                  onTap: () => setState(() {
                                    _isCustomerPortal = true;
                                    _error = null;
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 14),

                        if (_showServerField) ...[
                          TextField(
                            controller: _urlController,
                            keyboardType: TextInputType.url,
                            decoration: _inputDecoration(
                              label: 'Live API Server URL',
                              hint: ScannerApi.defaultServerUrl,
                              prefixIcon: Icons.link_rounded,
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        if (!_isCustomerPortal) ...[
                          const Text(
                            'Welcome Back',
                            style: TextStyle(
                              color: PosTheme.ink,
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Server: ${_urlController.text}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: PosTheme.slate,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            decoration: _inputDecoration(
                              label: 'Email Address',
                              hint: 'owner@yourstore.in',
                              prefixIcon: Icons.mail_outline_rounded,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _passwordController,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submit(),
                            decoration: _inputDecoration(
                              label: 'Password',
                              hint: 'Enter your password',
                              prefixIcon: Icons.lock_outline_rounded,
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                        ] else ...[
                          // Customer Portal Header + Sub-mode Switcher
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: PosTheme.emeraldSoft,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(color: PosTheme.primarySoft),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _SegmentPillButton(
                                    label: 'Customer Sign In',
                                    icon: Icons.login_rounded,
                                    selected: !_isCustomerRegister,
                                    activeColor: PosTheme.primaryDark,
                                    inactiveColor: PosTheme.primaryDark,
                                    onTap: () => setState(() {
                                      _isCustomerRegister = false;
                                      _error = null;
                                    }),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _SegmentPillButton(
                                    label: 'New Registration',
                                    icon: Icons.person_add_alt_1_rounded,
                                    selected: _isCustomerRegister,
                                    activeColor: PosTheme.primaryDark,
                                    inactiveColor: PosTheme.primaryDark,
                                    onTap: () => setState(() {
                                      _isCustomerRegister = true;
                                      _error = null;
                                    }),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          if (!_isCustomerRegister) ...[
                            // Highlight Strip explaining Customer App value
                            Row(
                              children: const [
                                Expanded(
                                  child: _CustomerBenefitTile(
                                    icon: Icons.explore_rounded,
                                    title: 'Shop Local',
                                    sub: '15+ verticals',
                                    color: PosTheme.primary,
                                  ),
                                ),
                                SizedBox(width: 6),
                                Expanded(
                                  child: _CustomerBenefitTile(
                                    icon: Icons.receipt_rounded,
                                    title: 'All Bills',
                                    sub: 'Auto-synced',
                                    color: PosTheme.indigo,
                                  ),
                                ),
                                SizedBox(width: 6),
                                Expanded(
                                  child: _CustomerBenefitTile(
                                    icon: Icons.local_shipping_outlined,
                                    title: 'Live Orders',
                                    sub: 'Track status',
                                    color: PosTheme.amber,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Sign in with Mobile Number',
                              style: TextStyle(
                                color: PosTheme.ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Access your orders, invoices, UPI payments & store loyalty anywhere',
                              style: TextStyle(
                                color: PosTheme.slate,
                                fontSize: 11.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _custPhoneCtrl,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              decoration: _inputDecoration(
                                label: 'Contact Number or Email *',
                                hint: '9876543210',
                                prefixIcon: Icons.phone_android_rounded,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _custPassCtrl,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submitCustomer(),
                              decoration: _inputDecoration(
                                label: 'Password *',
                                hint: 'Enter your password',
                                prefixIcon: Icons.lock_outline_rounded,
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                            ),
                          ] else ...[
                            // Registration Form
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: PosTheme.border),
                              ),
                              child: Row(
                                children: [
                                  InkWell(
                                    onTap: _pickCustomerPhoto,
                                    borderRadius: BorderRadius.circular(32),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        CustomerAvatar(
                                          name: _custNameCtrl.text.isEmpty
                                              ? 'U'
                                              : _custNameCtrl.text,
                                          serverUrl: _urlController.text,
                                          photoUrl: _custPhotoDataUrl,
                                          radius: 24,
                                        ),
                                        Positioned(
                                          right: -2,
                                          bottom: -2,
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: const BoxDecoration(
                                              color: PosTheme.primary,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              Icons.camera_alt_rounded,
                                              color: Colors.white,
                                              size: 11,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Create Your User Profile',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 13.5,
                                            color: PosTheme.ink,
                                          ),
                                        ),
                                        InkWell(
                                          onTap: _pickCustomerPhoto,
                                          child: const Text(
                                            'Tap photo to upload avatar (Optional)',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: PosTheme.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_custPhotoDataUrl != null)
                                    IconButton(
                                      tooltip: 'Remove photo',
                                      onPressed: () => setState(
                                        () => _custPhotoDataUrl = null,
                                      ),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: PosTheme.muted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _custNameCtrl,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              onChanged: (_) => setState(() {}),
                              decoration: _inputDecoration(
                                label: 'Full Name *',
                                hint: 'e.g. Rahul Sharma',
                                prefixIcon: Icons.person_outline_rounded,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _custPhoneCtrl,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              decoration: _inputDecoration(
                                label: 'Contact / Mobile Number (10 digits) *',
                                hint: '9876543210',
                                prefixIcon: Icons.phone_android_rounded,
                              ),
                            ),
                            const SizedBox(height: 10),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final cityField = TextField(
                                  controller: _custCityCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.next,
                                  decoration: _inputDecoration(
                                    label: 'City',
                                    hint: 'Ahmedabad',
                                    prefixIcon: Icons.location_city_rounded,
                                  ),
                                );
                                final emailField = TextField(
                                  controller: _custEmailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  decoration: _inputDecoration(
                                    label: 'Email (Optional)',
                                    hint: 'you@mail.com',
                                    prefixIcon: Icons.mail_outline_rounded,
                                  ),
                                );
                                if (constraints.maxWidth < 330) {
                                  return Column(
                                    children: [
                                      cityField,
                                      const SizedBox(height: 10),
                                      emailField,
                                    ],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(child: cityField),
                                    const SizedBox(width: 8),
                                    Expanded(child: emailField),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _custAddrCtrl,
                              textInputAction: TextInputAction.next,
                              decoration: _inputDecoration(
                                label: 'Delivery Address (Optional)',
                                hint: 'Flat / House no, Landmark',
                                prefixIcon: Icons.location_on_outlined,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _custPassCtrl,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submitCustomer(),
                              decoration: _inputDecoration(
                                label: 'Create Password (min 6 chars) *',
                                hint: 'Minimum 6 characters',
                                prefixIcon: Icons.lock_outline_rounded,
                                suffixIcon: IconButton(
                                  onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword,
                                  ),
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],

                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1F2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFFECDD3),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: PosTheme.danger,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: const TextStyle(
                                      color: PosTheme.dangerDark,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 14),

                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: PosTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _loading
                              ? null
                              : () => _isCustomerPortal
                                    ? _submitCustomer()
                                    : _submit(),
                          child: _loading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _isCustomerPortal
                                      ? (_isCustomerRegister
                                            ? 'Register & Open User Panel'
                                            : 'Sign In to User Panel')
                                      : 'Sign In to Software',
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),

                        if (_isCustomerPortal && !_isCustomerRegister) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: PosTheme.bg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: PosTheme.border),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.bolt_rounded,
                                  color: PosTheme.amber,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Demo Customer (Rahul)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                          color: PosTheme.ink,
                                        ),
                                      ),
                                      Text(
                                        '9876501111 • Customer@123',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          color: PosTheme.slate,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  onPressed: _loading
                                      ? null
                                      : () {
                                          setState(() {
                                            _custPhoneCtrl.text = '9876501111';
                                            _custPassCtrl.text = 'Customer@123';
                                            _error = null;
                                          });
                                        },
                                  child: const Text(
                                    'Use Demo',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        if (_isCustomerPortal) ...[
                          const SizedBox(height: 6),
                          Center(
                            child: TextButton(
                              onPressed: () => setState(() {
                                _isCustomerRegister = !_isCustomerRegister;
                                _error = null;
                              }),
                              child: Text(
                                _isCustomerRegister
                                    ? 'Already have an account? Customer Sign In'
                                    : 'New user? Create Customer Account',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: PosTheme.primaryDark,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  if (!_isCustomerPortal)
                    // Wireless PC Scanner shortcut card
                    Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: PosTheme.ink,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: PosTheme.primaryBright.withValues(
                                alpha: 0.18,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.qr_code_scanner_rounded,
                              color: Color(0xFF34D399),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Wireless PC Scanner Mode',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Pair directly with PC billing counter via QR / Code',
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: PosTheme.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: widget.onOpenScannerOnly,
                            child: const Text(
                              'Scan Pair',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: PosTheme.border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: PosTheme.emeraldSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.verified_user_outlined,
                              color: PosTheme.primary,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Your mobile number automatically links your bills, orders & loyalty across all stores.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: PosTheme.slate,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentPillButton extends StatelessWidget {
  const _SegmentPillButton({
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
    this.icon,
    this.inactiveColor = PosTheme.slate,
  });

  final String label;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final IconData? icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : inactiveColor,
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.white : inactiveColor,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerBenefitTile extends StatelessWidget {
  const _CustomerBenefitTile({
    required this.icon,
    required this.title,
    required this.sub,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(height: 3),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: PosTheme.ink,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9.5,
              color: PosTheme.slate,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _FeaturePill extends StatelessWidget {
  const _FeaturePill(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: const Color(0xFF6EE7B7), size: 13),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
