import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/pos_theme.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class BrandConfig {
  static const appName = 'BillBadshah';
  static const posTitle = 'BillBadshah POS';
  static const websiteUrl = 'https://billbadshah.in';
  static const websiteLabel = 'billbadshah.in';
  static const supportEmail = 'help@billbadshah.in';
  static const supportPhone = '+91 87359 95467';
  static const supportPhoneTel = '+918735995467';
  static const logoAsset = 'assets/images/billbadshah_logo.png';
  static const privacyUrl = 'https://billbadshah.in/privacy-policy';
  static const termsUrl = 'https://billbadshah.in/terms-and-conditions';

  static Future<void> openUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<void> callSupport() => openUrl('tel:$supportPhoneTel');
  static Future<void> emailSupport() => openUrl(
        'mailto:$supportEmail?subject=${Uri.encodeComponent("Customer Support - BillBadshah POS")}',
      );
  static Future<void> openWebsite() => openUrl(websiteUrl);
}

class SupportContactCard extends StatelessWidget {
  const SupportContactCard({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(compact ? 12 : 14),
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
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: PosTheme.emeraldSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const AppIcon(
                  HugeIcons.strokeRoundedCustomerSupport,
                  color: PosTheme.primary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BillBadshah Customer Support',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: PosTheme.ink,
                      ),
                    ),
                    Text(
                      'Helpline, Email Support & Official Portal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: PosTheme.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _SupportActionChip(
                icon: HugeIcons.strokeRoundedCall,
                label: BrandConfig.supportPhone,
                color: PosTheme.primary,
                onTap: BrandConfig.callSupport,
              ),
              _SupportActionChip(
                icon: HugeIcons.strokeRoundedMail01,
                label: BrandConfig.supportEmail,
                color: PosTheme.indigo,
                onTap: BrandConfig.emailSupport,
              ),
              _SupportActionChip(
                icon: HugeIcons.strokeRoundedGlobe02,
                label: BrandConfig.websiteLabel,
                color: PosTheme.ink,
                onTap: BrandConfig.openWebsite,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              InkWell(
                onTap: () => BrandConfig.openUrl(BrandConfig.privacyUrl),
                child: const Text(
                  'Privacy Policy',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: PosTheme.slate,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
              InkWell(
                onTap: () => BrandConfig.openUrl(BrandConfig.termsUrl),
                child: const Text(
                  'Terms & Conditions',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: PosTheme.slate,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SupportActionChip extends StatelessWidget {
  const _SupportActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final AppIconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.22)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
