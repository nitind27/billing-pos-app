import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class BarcodeScanModal extends StatefulWidget {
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
  State<BarcodeScanModal> createState() => _BarcodeScanModalState();
}

class _BarcodeScanModalState extends State<BarcodeScanModal> {
  final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
    cameraResolution: const Size(1280, 720),
    lensType: CameraLensType.normal,
    detectionSpeed: DetectionSpeed.unrestricted,
    autoZoom: false,
  );

  bool _done = false;
  bool _torchOn = false;
  final _manualController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.start().catchError((_) {});
    });
  }

  @override
  void dispose() {
    _manualController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _complete(String code) {
    final trimmed = code.trim();
    if (_done || trimmed.isEmpty) return;
    _done = true;
    HapticFeedback.heavyImpact();
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            Text(
              widget.subtitle,
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () {
              _controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
              HapticFeedback.selectionClick();
            },
            icon: const Icon(Icons.center_focus_strong_rounded),
            tooltip: 'Refocus',
          ),
          IconButton(
            onPressed: () async {
              await _controller.toggleTorch();
              if (mounted) setState(() => _torchOn = !_torchOn);
            },
            icon: Icon(
              _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
              color: _torchOn ? Colors.amber : Colors.white,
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
                    _controller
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
                    controller: _controller,
                    onDetect: (capture) {
                      for (final b in capture.barcodes) {
                        final raw = b.rawValue?.trim() ?? '';
                        if (raw.isNotEmpty) {
                          _complete(raw);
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
                    controller: _manualController,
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
                    onSubmitted: _complete,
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
                  onPressed: () => _complete(_manualController.text),
                  child: const Text('Use'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
