import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/pos_theme.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class AppUpdateService {
  AppUpdateService._();

  static const _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.billbadshah.app';

  static bool _checkedThisSession = false;

  static Future<void> checkPlayStoreUpdate(
    BuildContext context, {
    bool force = false,
    bool showUpToDateToast = false,
  }) async {
    if (kIsWeb || !Platform.isAndroid) {
      if (showUpToDateToast) {
        AppToast.info('Play Store auto-update Android app me active hota hai.');
      }
      return;
    }
    if (_checkedThisSession && !force) return;
    _checkedThisSession = true;

    try {
      final info = await InAppUpdate.checkForUpdate();
      if (!context.mounted) return;

      if (info.installStatus == InstallStatus.downloaded) {
        await _showReadyToInstallDialog(context);
        return;
      }

      if (info.updateAvailability == UpdateAvailability.updateAvailable) {
        await _showUpdateAvailableDialog(context, info);
      } else if (showUpToDateToast) {
        AppToast.success('App already Play Store ke latest version par hai ✓');
      }
    } catch (_) {
      if (showUpToDateToast) {
        await _openPlayStore();
      }
    }
  }

  static Future<void> _showUpdateAvailableDialog(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
    var busy = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: !info.immediateUpdateAllowed,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setState) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          backgroundColor: Colors.white,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF059669), Color(0xFF10B981)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x3310B981),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: AppIcon(
                      HugeIcons.strokeRoundedDownload01,
                      size: 26,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'New Update Available',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: PosTheme.ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  info.availableVersionCode != null
                      ? 'BillBadshah POS (Build #${info.availableVersionCode}) Play Store par available hai. Smooth billing aur naye features ke liye update karein.'
                      : 'BillBadshah POS ka naya version Play Store par aa gaya hai. Smooth billing aur naye features ke liye update karein.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: PosTheme.slate,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            setState(() => busy = true);
                            try {
                              if (info.immediateUpdateAllowed) {
                                final res =
                                    await InAppUpdate.performImmediateUpdate();
                                if (res == AppUpdateResult.success &&
                                    dctx.mounted) {
                                  Navigator.of(dctx).pop();
                                  return;
                                }
                              } else if (info.flexibleUpdateAllowed) {
                                final res =
                                    await InAppUpdate.startFlexibleUpdate();
                                if (res == AppUpdateResult.success) {
                                  await InAppUpdate.completeFlexibleUpdate();
                                  if (dctx.mounted) Navigator.of(dctx).pop();
                                  return;
                                }
                              }
                            } catch (_) {
                              // Fall through to opening Play Store listing
                            }
                            await _openPlayStore();
                            if (dctx.mounted) {
                              setState(() => busy = false);
                              Navigator.of(dctx).pop();
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: PosTheme.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Update Now on Play Store',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: busy ? null : () => Navigator.of(dctx).pop(),
                  child: const Text(
                    'Later',
                    style: TextStyle(
                      color: PosTheme.muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> _showReadyToInstallDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Update Downloaded',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        content: const Text(
          'Naya BillBadshah POS update download ho chuka hai. Install karne ke liye Restart & Update par tap karein.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(dctx).pop();
              try {
                await InAppUpdate.completeFlexibleUpdate();
              } catch (_) {
                await _openPlayStore();
              }
            },
            child: const Text('Restart & Update'),
          ),
        ],
      ),
    );
  }

  static Future<void> _openPlayStore() async {
    final uri = Uri.parse(_playStoreUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
