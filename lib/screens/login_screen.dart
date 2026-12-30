import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

import '../config/brand_config.dart';
import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../services/scanner_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/brand_logo.dart';
import '../widgets/customer_avatar.dart';

class _LoginController extends GetxController {
  _LoginController({
    required this.posApi,
    required this.customerApi,
    required this.onLoggedIn,
    this.onCustomerLoggedIn,
  });

  final PosApi posApi;
  final CustomerApi customerApi;
  final void Function(UserSession session) onLoggedIn;
  final void Function(CustomerSession session)? onCustomerLoggedIn;

  final emailCtrl = TextEditingController();
  final passCtrl = TextEditingController();
  final custIdentityCtrl = TextEditingController();
  final custPassCtrl = TextEditingController();
  final custNameCtrl = TextEditingController();
  final custEmailCtrl = TextEditingController();
  final custCityCtrl = TextEditingController();

  bool authModeCustomer = false;
  bool customerRegister = false;
  bool obscurePass = true;
  bool obscureCustPass = true;
  bool loading = false;
  String? error;

  void switchRole(bool isCustomer) {
    authModeCustomer = isCustomer;
    error = null;
    update();
  }

  void toggleCustomerRegister() {
    customerRegister = !customerRegister;
    error = null;
    update();
  }

  void toggleObscurePass() {
    obscurePass = !obscurePass;
    update();
  }

  void toggleObscureCustPass() {
    obscureCustPass = !obscureCustPass;
    update();
  }

  Future<void> submit() async {
    final email = emailCtrl.text.trim();
    final pass = passCtrl.text;

    if (email.isEmpty || pass.isEmpty) {
      error = 'Email/Mobile aur Password dono likhein.';
      update();
      return;
    }

    loading = true;
    error = null;
    update();

    try {
      final session = await posApi.login(
        serverUrl: ScannerApi.defaultServerUrl,
        email: email,
        password: pass,
      );
      if (isClosed) return;
      loading = false;
      update();
      onLoggedIn(session);
    } catch (e) {
      if (isClosed) return;
      loading = false;
      error = e.toString().replaceFirst('Exception: ', '');
      update();
    }
  }

  Future<void> submitCustomer() async {
    final phoneOrEmail = custIdentityCtrl.text.trim();
    final pass = custPassCtrl.text;

    if (phoneOrEmail.isEmpty || pass.isEmpty) {
      error = 'Mobile number / Email aur Password daalein.';
      update();
      return;
    }

    if (customerRegister && custNameCtrl.text.trim().isEmpty) {
      error = 'Account banane ke liye apna naam likhein.';
      update();
      return;
    }

    loading = true;
    error = null;
    update();

    try {
      final session = customerRegister
          ? await customerApi.register(
              serverUrl: ScannerApi.defaultServerUrl,
              name: custNameCtrl.text.trim(),
              phone: phoneOrEmail,
              password: pass,
              email: custEmailCtrl.text.trim().isEmpty
                  ? null
                  : custEmailCtrl.text.trim(),
              city: custCityCtrl.text.trim().isEmpty
                  ? null
                  : custCityCtrl.text.trim(),
            )
          : await customerApi.login(
              serverUrl: ScannerApi.defaultServerUrl,
              phoneOrEmail: phoneOrEmail,
              password: pass,
            );
      if (isClosed) return;
      loading = false;
      update();
      onCustomerLoggedIn?.call(session);
    } catch (e) {
      if (isClosed) return;
      loading = false;
      error = e.toString().replaceFirst('Exception: ', '');
      update();
    }
  }

  @override
  void onClose() {
    emailCtrl.dispose();
    passCtrl.dispose();
    custIdentityCtrl.dispose();
    custPassCtrl.dispose();
    custNameCtrl.dispose();
    custEmailCtrl.dispose();
    custCityCtrl.dispose();
    super.onClose();
  }
}

class LoginScreen extends StatelessWidget {
  const LoginScreen({
    super.key,
    required this.posApi,
    required this.customerApi,
    required this.onLoggedIn,
    required this.onOpenScannerOnly,
    this.onCustomerLoggedIn,
  });

  final PosApi posApi;
  final CustomerApi customerApi;
  final void Function(UserSession session) onLoggedIn;
  final VoidCallback onOpenScannerOnly;
  final void Function(CustomerSession session)? onCustomerLoggedIn;

  @override
  Widget build(BuildContext context) {
    final c = Get.put(
      _LoginController(
        posApi: posApi,
        customerApi: customerApi,
        onLoggedIn: onLoggedIn,
        onCustomerLoggedIn: onCustomerLoggedIn,
      ),
    );
    return GetBuilder<_LoginController>(
      builder: (_) => Scaffold(
        backgroundColor: const Color(0xFF03140F),
        body: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF02150F), Color(0xFF0B2A22), Color(0xFF0F172A)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
              ),
            ),
            Positioned(
              top: -80,
              right: -40,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF10B981).withValues(alpha: 0.12),
                ),
              ),
            ),
            Positioned(
              bottom: 80,
              left: -70,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF34D399).withValues(alpha: 0.08),
                ),
              ),
            ),
            SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        const Center(
                          child: BillBadshahLogo(size: 62, borderRadius: 18),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'BillBadshah POS',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Counter billing, tables, kitchen aur inventory',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFFA7F3D0),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (onCustomerLoggedIn != null) ...[
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _RolePill(
                                    icon: HugeIcons.strokeRoundedStore01,
                                    label: 'Store & Staff',
                                    selected: !c.authModeCustomer,
                                    onTap: () => c.switchRole(false),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: _RolePill(
                                    icon: HugeIcons.strokeRoundedUserCircle,
                                    label: 'Customer',
                                    selected: c.authModeCustomer,
                                    onTap: () => c.switchRole(true),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Container(
                          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 28,
                                offset: Offset(0, 14),
                              ),
                            ],
                          ),
                          child: c.authModeCustomer
                              ? _buildCustomerForm(c)
                              : _buildStoreStaffForm(c),
                        ),
                        if (!c.authModeCustomer) ...[
                          const SizedBox(height: 12),
                          Material(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: onOpenScannerOnly,
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.12),
                                  ),
                                ),
                                child: const Row(
                                  children: [
                                    SizedBox(
                                      width: 42,
                                      height: 42,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: Color(0x3310B981),
                                          borderRadius: BorderRadius.all(
                                            Radius.circular(12),
                                          ),
                                        ),
                                        child: Center(
                                          child: AppIcon(
                                            HugeIcons.strokeRoundedQrCode,
                                            color: Color(0xFF6EE7B7),
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Wireless PC Scanner',
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w900,
                                              color: Colors.white,
                                            ),
                                          ),
                                          SizedBox(height: 2),
                                          Text(
                                            'Phone ko desktop counter se connect karein',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: Color(0xFFA7F3D0),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    AppIcon(
                                      HugeIcons.strokeRoundedArrowRight01,
                                      size: 16,
                                      color: Color(0xFF6EE7B7),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        const SupportContactCard(compact: true),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStoreStaffForm(_LoginController c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Store & Staff Login',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: PosTheme.ink,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Owner, Cashier, Waiter ya Kitchen apna email aur password daalein.',
          style: TextStyle(fontSize: 12, color: PosTheme.muted, height: 1.35),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: c.emailCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: _inputDeco(
            label: 'Email or Registered ID',
            hint: 'name@store.in',
            icon: HugeIcons.strokeRoundedMail01,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: c.passCtrl,
          obscureText: c.obscurePass,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => c.submit(),
          decoration: _inputDeco(
            label: 'Password',
            hint: '••••••••',
            icon: HugeIcons.strokeRoundedLockPassword,
            suffix: IconButton(
              onPressed: c.toggleObscurePass,
              icon: AppIcon(
                c.obscurePass
                    ? HugeIcons.strokeRoundedView
                    : HugeIcons.strokeRoundedViewOff,
                size: 18,
                color: PosTheme.muted,
              ),
            ),
          ),
        ),
        if (c.error != null) ...[
          const SizedBox(height: 12),
          _errorBanner(c.error!),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: c.loading ? null : c.submit,
            style: FilledButton.styleFrom(
              backgroundColor: PosTheme.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: c.loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Sign In to Counter',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(width: 8),
                        AppIcon(
                          HugeIcons.strokeRoundedArrowRight01,
                          size: 18,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Row(
            children: [
              AppIcon(
                HugeIcons.strokeRoundedUserGroup,
                size: 15,
                color: PosTheme.slate,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Login ke baad role ke hisab se dashboard khulega.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: PosTheme.slate,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCustomerForm(_LoginController c) {
    final previewName = c.custNameCtrl.text.trim().isNotEmpty
        ? c.custNameCtrl.text.trim()
        : (c.custIdentityCtrl.text.trim().isNotEmpty
            ? c.custIdentityCtrl.text.trim()
            : 'Customer');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CustomerAvatar(
              name: previewName,
              serverUrl: ScannerApi.defaultServerUrl,
              radius: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.customerRegister
                        ? 'Create Customer Account'
                        : 'Customer Login',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: PosTheme.ink,
                    ),
                  ),
                  Text(
                    c.customerRegister
                        ? 'Bills, udhaar aur nearby stores ke liye account banayein'
                        : 'Apne bills aur store offers dekhne ke liye sign in karein',
                    style: const TextStyle(fontSize: 11.5, color: PosTheme.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: _MiniSwitch(
                  label: 'Existing Customer',
                  selected: !c.customerRegister,
                  onTap: () {
                    if (c.customerRegister) c.toggleCustomerRegister();
                  },
                ),
              ),
              Expanded(
                child: _MiniSwitch(
                  label: 'New Registration',
                  selected: c.customerRegister,
                  onTap: () {
                    if (!c.customerRegister) c.toggleCustomerRegister();
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (c.customerRegister) ...[
          TextField(
            controller: c.custNameCtrl,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => c.update(),
            decoration: _inputDeco(
              label: 'Full Name *',
              hint: 'e.g. Rajesh Patel',
              icon: HugeIcons.strokeRoundedUser,
            ),
          ),
          const SizedBox(height: 11),
        ],
        TextField(
          controller: c.custIdentityCtrl,
          keyboardType: c.customerRegister
              ? TextInputType.phone
              : TextInputType.emailAddress,
          onChanged: (_) => c.update(),
          decoration: _inputDeco(
            label: c.customerRegister
                ? 'Mobile Number *'
                : 'Mobile Number or Email *',
            hint: c.customerRegister ? '10-digit mobile' : 'Mobile or Email',
            icon: HugeIcons.strokeRoundedCall,
          ),
        ),
        const SizedBox(height: 11),
        if (c.customerRegister) ...[
          TextField(
            controller: c.custEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            decoration: _inputDeco(
              label: 'Email (Optional)',
              hint: 'you@mail.com',
              icon: HugeIcons.strokeRoundedMail01,
            ),
          ),
          const SizedBox(height: 11),
          TextField(
            controller: c.custCityCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: _inputDeco(
              label: 'City (Optional)',
              hint: 'e.g. Rajkot',
              icon: HugeIcons.strokeRoundedLocation01,
            ),
          ),
          const SizedBox(height: 11),
        ],
        TextField(
          controller: c.custPassCtrl,
          obscureText: c.obscureCustPass,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => c.submitCustomer(),
          decoration: _inputDeco(
            label: 'Password *',
            hint: '••••••••',
            icon: HugeIcons.strokeRoundedLockPassword,
            suffix: IconButton(
              onPressed: c.toggleObscureCustPass,
              icon: AppIcon(
                c.obscureCustPass
                    ? HugeIcons.strokeRoundedView
                    : HugeIcons.strokeRoundedViewOff,
                size: 18,
                color: PosTheme.muted,
              ),
            ),
          ),
        ),
        if (c.error != null) ...[
          const SizedBox(height: 12),
          _errorBanner(c.error!),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 50,
          child: FilledButton(
            onPressed: c.loading ? null : c.submitCustomer,
            style: FilledButton.styleFrom(
              backgroundColor: PosTheme.ink,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: c.loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.white,
                    ),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      c.customerRegister
                          ? 'Create Account & Continue'
                          : 'Customer Sign In',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDeco({
    required String label,
    required String hint,
    required dynamic icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      prefixIcon: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: AppIcon(icon, size: 18, color: PosTheme.slate),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 42, minHeight: 42),
      suffixIcon: suffix,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: PosTheme.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: PosTheme.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: PosTheme.primary, width: 1.6),
      ),
    );
  }

  Widget _errorBanner(String msg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: AppIcon(
              HugeIcons.strokeRoundedAlertCircle,
              size: 16,
              color: Color(0xFFB91C1C),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              msg,
              style: const TextStyle(
                color: Color(0xFFB91C1C),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final dynamic icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon(
              icon,
              size: 15,
              color: selected ? PosTheme.primaryDark : const Color(0xFFA7F3D0),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? PosTheme.ink : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniSwitch extends StatelessWidget {
  const _MiniSwitch({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? PosTheme.ink : PosTheme.muted,
          ),
        ),
      ),
    );
  }
}
