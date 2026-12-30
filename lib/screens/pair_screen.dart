import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/scanner_models.dart';
import '../services/scanner_api.dart';
import '../widgets/app_icon.dart';

class PairController extends GetxController with WidgetsBindingObserver {
  PairController({
    required this.api,
    required this.onPaired,
  });

  final ScannerApi api;
  final ValueChanged<PairedStation> onPaired;

  final MobileScannerController controller = MobileScannerController(
    autoStart: false,
    cameraResolution: const Size(1280, 720),
    lensType: CameraLensType.normal,
    detectionSpeed: DetectionSpeed.unrestricted,
    formats: const [BarcodeFormat.qrCode],
    autoZoom: false,
  );

  final urlController = TextEditingController(
    text: ScannerApi.defaultServerUrl,
  );
  final codeController = TextEditingController();

  bool pairing = false;
  bool _startingCamera = false;
  String? error;
  String? _lastTriedQr;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => safeStartCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isClosed) return;
    if (state == AppLifecycleState.resumed) {
      safeStartCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      controller.stop().catchError((_) {});
    }
  }

  Future<void> safeStartCamera() async {
    if (_startingCamera || isClosed) return;
    _startingCamera = true;
    try {
      try {
        await controller.stop();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (isClosed) return;
      await controller.start();
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (!isClosed) {
          controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
        }
      });
    } catch (_) {
      // Handled via controller state / errorBuilder
    } finally {
      _startingCamera = false;
    }
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    urlController.dispose();
    codeController.dispose();
    super.onClose();
  }

  Future<void> onQrDetect(BarcodeCapture capture) async {
    if (pairing) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty || raw == _lastTriedQr) continue;

      final parsed = api.parsePairingQr(raw);
      if (parsed == null) continue;

      _lastTriedQr = raw;
      HapticFeedback.mediumImpact();
      await performPair(
        serverUrl: parsed['url']!,
        code: parsed['code'],
        token: parsed['token'],
      );
      break;
    }
  }

  Future<void> performPair({
    required String serverUrl,
    String? code,
    String? token,
  }) async {
    pairing = true;
    error = null;
    update();

    try {
      final station = await api.pairStation(
        serverUrl: serverUrl,
        code: code,
        token: token,
      );
      if (isClosed) return;
      HapticFeedback.heavyImpact();
      try {
        await controller.stop();
      } catch (_) {}
      if (isClosed) return;
      onPaired(station);
    } on ScannerApiException catch (e) {
      if (isClosed) return;
      error = e.message;
      _lastTriedQr = null;
    } catch (_) {
      if (isClosed) return;
      error = 'Failed to connect. Ensure phone and PC are on same Wi-Fi.';
      _lastTriedQr = null;
    } finally {
      pairing = false;
      if (!isClosed) update();
    }
  }

  void openManualSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const AppIcon(
                    HugeIcons.strokeRoundedLink01,
                    color: Color(0xFF34D399),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Manual Counter Connect',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const AppIcon(
                      HugeIcons.strokeRoundedCancel01,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlController,
                keyboardType: TextInputType.url,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Live POS Server URL',
                  labelStyle: const TextStyle(color: Colors.white60),
                  hintText: ScannerApi.defaultServerUrl,
                  hintStyle: const TextStyle(color: Colors.white30),
                  filled: true,
                  fillColor: const Color(0xFF1E293B),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codeController,
                textCapitalization: TextCapitalization.characters,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  letterSpacing: 4,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  labelText: '6-Character Pair Code',
                  labelStyle: const TextStyle(color: Colors.white60),
                  hintText: 'K7M4P2',
                  hintStyle: const TextStyle(color: Colors.white30),
                  filled: true,
                  fillColor: const Color(0xFF1E293B),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: const Color(0xFF022C22),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: pairing
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        performPair(
                          serverUrl: urlController.text,
                          code: codeController.text,
                        );
                      },
                icon: const AppIcon(HugeIcons.strokeRoundedQrCodeScan),
                label: const Text(
                  'Connect Counter',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class PairScreen extends StatelessWidget {
  const PairScreen({
    super.key,
    required this.api,
    required this.onPaired,
    this.onBack,
  });

  final ScannerApi api;
  final ValueChanged<PairedStation> onPaired;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<PairController>(
      global: false,
      init: PairController(api: api, onPaired: onPaired),
      builder: (c) => PopScope(
        canPop: onBack == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && onBack != null) {
            onBack!();
          }
        },
        child: Scaffold(
          backgroundColor: const Color(0xFF020617),
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 16, 10),
                  child: Row(
                    children: [
                      if (onBack != null) ...[
                        IconButton(
                          onPressed: onBack,
                          icon: const AppIcon(
                            HugeIcons.strokeRoundedArrowLeft01,
                            color: Colors.white,
                          ),
                          tooltip: 'Back',
                        ),
                        const SizedBox(width: 4),
                      ],
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF10B981,
                          ).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const AppIcon(
                          HugeIcons.strokeRoundedQrCodeScan,
                          color: Color(0xFF34D399),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Pair POS Counter',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Open "Pair Scanner" on website & scan QR',
                              style: TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ValueListenableBuilder(
                        valueListenable: c.controller,
                        builder: (context, state, _) {
                          final torchOn = state.torchState == TorchState.on;
                          return IconButton(
                            onPressed: () => c.controller.toggleTorch(),
                            icon: AppIcon(
                              torchOn
                                  ? HugeIcons.strokeRoundedFlash
                                  : HugeIcons.strokeRoundedFlashOff,
                              color: torchOn ? Colors.amber : Colors.white70,
                            ),
                            tooltip: 'Flashlight',
                          );
                        },
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          MobileScanner(
                            controller: c.controller,
                            tapToFocus: true,
                            onDetect: c.onQrDetect,
                            errorBuilder: (context, error) {
                              return Container(
                                color: const Color(0xFF0F172A),
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const AppIcon(
                                      HugeIcons.strokeRoundedVideoOff,
                                      color: Colors.amber,
                                      size: 40,
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Camera unavailable: ${error.errorDetails?.message ?? error.errorCode.name}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton.icon(
                                      onPressed: c.safeStartCamera,
                                      icon: const AppIcon(
                                        HugeIcons.strokeRoundedRefresh,
                                      ),
                                      label: const Text('Retry Camera'),
                                    ),
                                    const SizedBox(height: 8),
                                    OutlinedButton(
                                      onPressed: () =>
                                          c.openManualSheet(context),
                                      child: const Text(
                                        'Enter Pair Code Manually',
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          IgnorePointer(
                            child: Center(
                              child: Container(
                                width: 230,
                                height: 230,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: const Color(0xFF34D399),
                                    width: 3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (c.pairing)
                            Container(
                              color: Colors.black54,
                              child: const Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircularProgressIndicator(
                                      color: Color(0xFF34D399),
                                    ),
                                    SizedBox(height: 12),
                                    Text(
                                      'Pairing with POS Counter...',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (c.error != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF7F1D1D),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFEF4444)),
                          ),
                          child: Text(
                            c.error!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF334155)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => c.openManualSheet(context),
                        icon: const AppIcon(
                          HugeIcons.strokeRoundedKeyboard,
                          size: 18,
                        ),
                        label: const Text(
                          'Connect Using Server URL & Pair Code',
                          style: TextStyle(fontWeight: FontWeight.w600),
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
    );
  }
}
