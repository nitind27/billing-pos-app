import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../config/brand_config.dart';
import '../models/customer_models.dart';
import '../models/pos_models.dart';
import '../services/customer_api.dart';
import '../services/pos_api.dart';
import '../services/scanner_api.dart';
import '../theme/pos_theme.dart';
import '../widgets/brand_logo.dart';
import '../widgets/customer_avatar.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class LoginScreen extends StatelessWidget {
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

  InputDecoration _inputDecoration({
    required String label,
    String? hint,
    AppIconData? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefixIcon != null ? AppIcon(prefixIcon, size: 20) : null,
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

  @override
  Widget build(BuildContext context) {
    return GetBuilder<_LoginController>(
      global: false,
      init: _LoginController(
        posApi: posApi,
        onLoggedIn: onLoggedIn,
        customerApi: customerApi,
        onCustomerLoggedIn: onCustomerLoggedIn,
      ),
      builder: (c) {
        final headerGradient = c.isCustomerPortal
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
                                const BillBadshahLogo(size: 42, borderRadius: 12),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.isCustomerPortal
                                            ? 'BillBadshah Customer'
                                            : 'BillBadshah POS',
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
                                        c.isCustomerPortal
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
                                  onPressed: c.toggleServerField,
                                  tooltip: 'Change Server URL',
                                  style: IconButton.styleFrom(
                                    backgroundColor: Colors.white.withValues(
                                      alpha: 0.1,
                                    ),
                                  ),
                                  icon: AppIcon(
                                    HugeIcons.strokeRoundedServerStack01,
                                    size: 18,
                                    color: c.showServerField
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
                              children: c.isCustomerPortal
                                  ? const [
                                      _FeaturePill(
                                        HugeIcons.strokeRoundedStore01,
                                        'All Store Types',
                                      ),
                                      _FeaturePill(
                                        HugeIcons.strokeRoundedReceiptDollar,
                                        'PDF Bills',
                                      ),
                                      _FeaturePill(
                                        HugeIcons.strokeRoundedWallet01,
                                        'Points & Khata',
                                      ),
                                    ]
                                  : const [
                                      _FeaturePill(
                                        HugeIcons.strokeRoundedReceiptDollar,
                                        '80mm & A4 Bills',
                                      ),
                                      _FeaturePill(
                                        HugeIcons.strokeRoundedQrCodeScan,
                                        'Live Scan',
                                      ),
                                      _FeaturePill(
                                        HugeIcons.strokeRoundedRupee,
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
                                      selected: !c.isCustomerPortal,
                                      activeColor: PosTheme.ink,
                                      onTap: () => c.setCustomerPortal(false),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: _SegmentPillButton(
                                      label: 'User / Customer',
                                      selected: c.isCustomerPortal,
                                      activeColor: PosTheme.primary,
                                      onTap: () => c.setCustomerPortal(true),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 14),

                            if (c.showServerField) ...[
                              TextField(
                                controller: c.urlController,
                                keyboardType: TextInputType.url,
                                decoration: _inputDecoration(
                                  label: 'Live API Server URL',
                                  hint: ScannerApi.defaultServerUrl,
                                  prefixIcon: HugeIcons.strokeRoundedLink01,
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],

                            if (!c.isCustomerPortal) ...[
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
                                'Server: ${c.urlController.text}',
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
                                controller: c.emailController,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                decoration: _inputDecoration(
                                  label: 'Email Address',
                                  hint: 'owner@yourstore.in',
                                  prefixIcon: HugeIcons.strokeRoundedMail01,
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: c.passwordController,
                                obscureText: c.obscurePassword,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => c.submit(),
                                decoration: _inputDecoration(
                                  label: 'Password',
                                  hint: 'Enter your password',
                                  prefixIcon: HugeIcons.strokeRoundedSquareLock02,
                                  suffixIcon: IconButton(
                                    onPressed: c.toggleObscurePassword,
                                    icon: AppIcon(
                                      c.obscurePassword
                                          ? HugeIcons.strokeRoundedView
                                          : HugeIcons.strokeRoundedViewOff,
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
                                        icon: HugeIcons.strokeRoundedLogin01,
                                        selected: !c.isCustomerRegister,
                                        activeColor: PosTheme.primaryDark,
                                        inactiveColor: PosTheme.primaryDark,
                                        onTap: () => c.setCustomerRegister(false),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: _SegmentPillButton(
                                        label: 'New Registration',
                                        icon: HugeIcons.strokeRoundedUserAdd01,
                                        selected: c.isCustomerRegister,
                                        activeColor: PosTheme.primaryDark,
                                        inactiveColor: PosTheme.primaryDark,
                                        onTap: () => c.setCustomerRegister(true),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 12),

                              if (!c.isCustomerRegister) ...[
                                // Highlight Strip explaining Customer App value
                                Row(
                                  children: const [
                                    Expanded(
                                      child: _CustomerBenefitTile(
                                        icon: HugeIcons.strokeRoundedCompass01,
                                        title: 'Shop Local',
                                        sub: '15+ verticals',
                                        color: PosTheme.primary,
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: _CustomerBenefitTile(
                                        icon: HugeIcons.strokeRoundedInvoice02,
                                        title: 'All Bills',
                                        sub: 'Auto-synced',
                                        color: PosTheme.indigo,
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: _CustomerBenefitTile(
                                        icon: HugeIcons.strokeRoundedDeliveryTruck01,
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
                                  controller: c.custPhoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  textInputAction: TextInputAction.next,
                                  decoration: _inputDecoration(
                                    label: 'Contact Number or Email *',
                                    hint: '9876543210',
                                    prefixIcon: HugeIcons.strokeRoundedSmartPhone01,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.custPassCtrl,
                                  obscureText: c.obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => c.submitCustomer(),
                                  decoration: _inputDecoration(
                                    label: 'Password *',
                                    hint: 'Enter your password',
                                    prefixIcon: HugeIcons.strokeRoundedSquareLock02,
                                    suffixIcon: IconButton(
                                      onPressed: c.toggleObscurePassword,
                                      icon: AppIcon(
                                        c.obscurePassword
                                            ? HugeIcons.strokeRoundedView
                                            : HugeIcons.strokeRoundedViewOff,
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
                                        onTap: c.pickCustomerPhoto,
                                        borderRadius: BorderRadius.circular(32),
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            CustomerAvatar(
                                              name: c.custNameCtrl.text.isEmpty
                                                  ? 'U'
                                                  : c.custNameCtrl.text,
                                              serverUrl: c.urlController.text,
                                              photoUrl: c.custPhotoDataUrl,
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
                                                child: const AppIcon(
                                                  HugeIcons.strokeRoundedCamera01,
                                                  color: Colors.white,
                                                  size: 14,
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
                                              onTap: c.pickCustomerPhoto,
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
                                      if (c.custPhotoDataUrl != null)
                                        IconButton(
                                          tooltip: 'Remove photo',
                                          onPressed: c.clearCustomerPhoto,
                                          icon: const AppIcon(
                                            HugeIcons.strokeRoundedCancel01,
                                            size: 18,
                                            color: PosTheme.muted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.custNameCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.next,
                                  onChanged: (_) => c.refreshUi(),
                                  decoration: _inputDecoration(
                                    label: 'Full Name *',
                                    hint: 'e.g. Rahul Sharma',
                                    prefixIcon: HugeIcons.strokeRoundedUser,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.custPhoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  textInputAction: TextInputAction.next,
                                  decoration: _inputDecoration(
                                    label: 'Contact / Mobile Number (10 digits) *',
                                    hint: '9876543210',
                                    prefixIcon: HugeIcons.strokeRoundedSmartPhone01,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final cityField = TextField(
                                      controller: c.custCityCtrl,
                                      textCapitalization: TextCapitalization.words,
                                      textInputAction: TextInputAction.next,
                                      decoration: _inputDecoration(
                                        label: 'City',
                                        hint: 'Ahmedabad',
                                        prefixIcon: HugeIcons.strokeRoundedBuilding03,
                                      ),
                                    );
                                    final emailField = TextField(
                                      controller: c.custEmailCtrl,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      decoration: _inputDecoration(
                                        label: 'Email (Optional)',
                                        hint: 'you@mail.com',
                                        prefixIcon: HugeIcons.strokeRoundedMail01,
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
                                  controller: c.custAddrCtrl,
                                  textInputAction: TextInputAction.next,
                                  decoration: _inputDecoration(
                                    label: 'Delivery Address (Optional)',
                                    hint: 'Flat / House no, Landmark',
                                    prefixIcon: HugeIcons.strokeRoundedLocation01,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: c.custPassCtrl,
                                  obscureText: c.obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => c.submitCustomer(),
                                  decoration: _inputDecoration(
                                    label: 'Create Password (min 6 chars) *',
                                    hint: 'Minimum 6 characters',
                                    prefixIcon: HugeIcons.strokeRoundedSquareLock02,
                                    suffixIcon: IconButton(
                                      onPressed: c.toggleObscurePassword,
                                      icon: AppIcon(
                                        c.obscurePassword
                                            ? HugeIcons.strokeRoundedView
                                            : HugeIcons.strokeRoundedViewOff,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],

                            if (c.error != null) ...[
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
                                    const AppIcon(
                                      HugeIcons.strokeRoundedAlertCircle,
                                      color: PosTheme.danger,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        c.error!,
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
                              onPressed: c.loading
                                  ? null
                                  : () => c.isCustomerPortal
                                        ? c.submitCustomer()
                                        : c.submit(),
                              child: c.loading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      c.isCustomerPortal
                                          ? (c.isCustomerRegister
                                                ? 'Register & Open User Panel'
                                                : 'Sign In to User Panel')
                                          : 'Sign In to Software',
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),

                            if (c.isCustomerPortal && !c.isCustomerRegister) ...[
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
                                    const AppIcon(
                                      HugeIcons.strokeRoundedZap,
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
                                      onPressed: c.loading ? null : c.fillDemoCustomer,
                                      child: const Text(
                                        'Use Demo',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            if (c.isCustomerPortal) ...[
                              const SizedBox(height: 6),
                              Center(
                                child: TextButton(
                                  onPressed: () => c.setCustomerRegister(!c.isCustomerRegister),
                                  child: Text(
                                    c.isCustomerRegister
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

                      if (!c.isCustomerPortal)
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
                                child: const AppIcon(
                                  HugeIcons.strokeRoundedQrCodeScan,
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
                                onPressed: onOpenScannerOnly,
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
                                child: const AppIcon(
                                  HugeIcons.strokeRoundedSecurityCheck,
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

                      const SizedBox(height: 12),
                      const SupportContactCard(compact: true),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LoginController extends GetxController {
  _LoginController({
    required this.posApi,
    required this.onLoggedIn,
    this.customerApi,
    this.onCustomerLoggedIn,
  });

  final PosApi posApi;
  final ValueChanged<UserSession> onLoggedIn;
  final CustomerApi? customerApi;
  final ValueChanged<CustomerSession>? onCustomerLoggedIn;

  final urlController = TextEditingController(
    text: ScannerApi.defaultServerUrl,
  );
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  // Customer / User Panel self-login & registration controllers
  final custNameCtrl = TextEditingController();
  final custPhoneCtrl = TextEditingController();
  final custEmailCtrl = TextEditingController();
  final custCityCtrl = TextEditingController();
  final custAddrCtrl = TextEditingController();
  final custPassCtrl = TextEditingController();

  bool isCustomerPortal = false;
  bool isCustomerRegister = false;
  String? custPhotoDataUrl;
  bool showServerField = false;
  bool obscurePassword = true;
  bool loading = false;
  String? error;

  @override
  void onClose() {
    urlController.dispose();
    emailController.dispose();
    passwordController.dispose();
    custNameCtrl.dispose();
    custPhoneCtrl.dispose();
    custEmailCtrl.dispose();
    custCityCtrl.dispose();
    custAddrCtrl.dispose();
    custPassCtrl.dispose();
    super.onClose();
  }

  void refreshUi() => update();

  void toggleServerField() {
    showServerField = !showServerField;
    update();
  }

  void toggleObscurePassword() {
    obscurePassword = !obscurePassword;
    update();
  }

  void setCustomerPortal(bool value) {
    isCustomerPortal = value;
    error = null;
    update();
  }

  void setCustomerRegister(bool value) {
    isCustomerRegister = value;
    error = null;
    update();
  }

  void clearCustomerPhoto() {
    custPhotoDataUrl = null;
    update();
  }

  void fillDemoCustomer() {
    custPhoneCtrl.text = '9876501111';
    custPassCtrl.text = 'Customer@123';
    error = null;
    update();
  }

  Future<void> pickCustomerPhoto() async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 360,
      maxHeight: 360,
      imageQuality: 70,
    );
    if (file == null || isClosed) return;
    final bytes = await file.readAsBytes();
    if (isClosed) return;
    custPhotoDataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
    update();
  }

  Future<void> submitCustomer({
    String? overridePhone,
    String? overridePassword,
  }) async {
    if (overridePhone != null) custPhoneCtrl.text = overridePhone;
    if (overridePassword != null) custPassCtrl.text = overridePassword;

    final api = customerApi ?? CustomerApi();
    final phoneOrEmail = custPhoneCtrl.text.trim();
    final pass = custPassCtrl.text;

    if (isCustomerRegister) {
      if (custNameCtrl.text.trim().length < 2) {
        error = 'Please enter your full name.';
        update();
        return;
      }
      if (phoneOrEmail.replaceAll(RegExp(r'\D'), '').length < 10) {
        error = 'Please enter your 10-digit mobile contact number.';
        update();
        return;
      }
      if (pass.length < 6) {
        error = 'Password must be at least 6 characters.';
        update();
        return;
      }
    } else if (phoneOrEmail.isEmpty || pass.isEmpty) {
      error = 'Contact number and password are required.';
      update();
      return;
    }

    loading = true;
    error = null;
    update();

    try {
      final CustomerSession cs = isCustomerRegister
          ? await api.register(
              serverUrl: urlController.text,
              name: custNameCtrl.text.trim(),
              phone: phoneOrEmail,
              password: pass,
              email: custEmailCtrl.text.trim(),
              city: custCityCtrl.text.trim(),
              address: custAddrCtrl.text.trim(),
              photoUrl: custPhotoDataUrl,
            )
          : await api.login(
              serverUrl: urlController.text,
              phoneOrEmail: phoneOrEmail,
              password: pass,
            );
      if (isClosed) return;
      onCustomerLoggedIn?.call(cs);
    } on PosApiException catch (e) {
      if (!isClosed) {
        error = e.message;
        update();
      }
    } catch (_) {
      if (!isClosed) {
        error = 'Unable to connect. Check internet & server URL.';
        update();
      }
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
  }

  Future<void> submit({
    String? overrideEmail,
    String? overridePassword,
  }) async {
    if (overrideEmail != null) emailController.text = overrideEmail;
    if (overridePassword != null) passwordController.text = overridePassword;

    final email = emailController.text.trim();
    final password = passwordController.text;
    if (email.isEmpty || password.isEmpty) {
      error = 'Email and password are required.';
      update();
      return;
    }

    loading = true;
    error = null;
    update();

    try {
      final session = await posApi.login(
        serverUrl: urlController.text,
        email: email,
        password: password,
      );
      if (isClosed) return;
      onLoggedIn(session);
    } on PosApiException catch (e) {
      if (isClosed) return;
      error = e.message;
      update();
    } catch (_) {
      if (isClosed) return;
      error = 'Unable to sign in. Check internet & server URL.';
      update();
    } finally {
      if (!isClosed) {
        loading = false;
        update();
      }
    }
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
  final AppIconData? icon;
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
              AppIcon(
                icon!,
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

  final AppIconData icon;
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
          AppIcon(icon, color: color, size: 18),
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
  final AppIconData icon;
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
          AppIcon(icon, color: const Color(0xFF6EE7B7), size: 14),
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
