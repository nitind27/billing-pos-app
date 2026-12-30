import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../widgets/app_icon.dart';

class BarcodeScanModalController extends GetxController {
  final MobileScannerController scannerController = MobileScannerController(
    autoStart: false,
    cameraResolution: const Size(1280, 720),
    lensType: CameraLensType.normal,
    detectionSpeed: DetectionSpeed.unrestricted,
    autoZoom: false,
  );

  bool done = false;
  bool torchOn = false;
  final TextEditingController manualController = TextEditingController();

  @override
  void onReady() {
    super.onReady();
    scannerController.start().catchError((_) {});
  }

  @override
  void onClose() {
    manualController.dispose();
    scannerController.dispose();
    super.onClose();
  }

  Future<void> toggleTorch() async {
    await scannerController.toggleTorch();
    torchOn = !torchOn;
    if (!isClosed) update();
  }

  void complete(BuildContext context, String code) {
    final trimmed = code.trim();
    if (done || trimmed.isEmpty) return;
    done = true;
    HapticFeedback.heavyImpact();
    Navigator.of(context).pop(trimmed);
  }
}

class BarcodeScanModal extends StatelessWidget {
  const BarcodeScanModal({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  static Future<String?> scanOnce(
    BuildContext context, {
    String title = 'Scan Product Barcode',
    String subtitle = 'Point camera steadily at the barcode',
  }) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => BarcodeScanModal(title: title, subtitle: subtitle),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<BarcodeScanModalController>(
      global: false,
      init: BarcodeScanModalController(),
      builder: (c) {
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
            actions: [
              IconButton(
                onPressed: () {
                  c.scannerController
                      .setFocusPoint(const Offset(0.5, 0.5))
                      .catchError((_) {});
                  HapticFeedback.selectionClick();
                },
                icon: const AppIcon(HugeIcons.strokeRoundedFocusPoint, size: 22),
                tooltip: 'Refocus',
              ),
              IconButton(
                onPressed: c.toggleTorch,
                icon: AppIcon(
                  c.torchOn
                      ? HugeIcons.strokeRoundedFlash
                      : HugeIcons.strokeRoundedFlashOff,
                  size: 22,
                  color: c.torchOn ? Colors.amber : Colors.white,
                ),
                tooltip: 'Flashlight',
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onTapUp: (details) {
                        final size = MediaQuery.of(context).size;
                        c.scannerController
                            .setFocusPoint(
                              Offset(
                                (details.localPosition.dx / size.width)
                                    .clamp(0.0, 1.0),
                                (details.localPosition.dy / size.height)
                                    .clamp(0.0, 1.0),
                              ),
                            )
                            .catchError((_) {});
                      },
                      child: MobileScanner(
                        controller: c.scannerController,
                        onDetect: (capture) {
                          for (final b in capture.barcodes) {
                            final raw = b.rawValue?.trim() ?? '';
                            if (raw.isNotEmpty) {
                              c.complete(context, raw);
                              break;
                            }
                          }
                        },
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 260,
                        height: 150,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: const Color(0xFF10B981),
                            width: 2.5,
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                color: const Color(0xFF0F172A),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: c.manualController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Or type barcode manually...',
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: const Color(0xFF1E293B),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (v) => c.complete(context, v),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () =>
                          c.complete(context, c.manualController.text),
                      child: const Text('Use'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
