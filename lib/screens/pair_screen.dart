import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/scanner_models.dart';
import '../services/scanner_api.dart';

class PairScreen extends StatefulWidget {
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
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
    cameraResolution: const Size(1280, 720),
    lensType: CameraLensType.normal,
    detectionSpeed: DetectionSpeed.unrestricted,
    formats: const [BarcodeFormat.qrCode],
    autoZoom: false,
  );

  final _urlController = TextEditingController(
    text: ScannerApi.defaultServerUrl,
  );
  final _codeController = TextEditingController();

  bool _pairing = false;
  bool _startingCamera = false;
  String? _error;
  String? _lastTriedQr;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _safeStartCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      _safeStartCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _controller.stop().catchError((_) {});
    }
  }

  Future<void> _safeStartCamera() async {
    if (_startingCamera || !mounted) return;
    _startingCamera = true;
    try {
      try {
        await _controller.stop();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (!mounted) return;
      await _controller.start();
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) {
          _controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
        }
      });
    } catch (_) {
      // Handled via controller state / errorBuilder
    } finally {
      _startingCamera = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _urlController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _onQrDetect(BarcodeCapture capture) async {
    if (_pairing) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty || raw == _lastTriedQr) continue;

      final parsed = widget.api.parsePairingQr(raw);
      if (parsed == null) continue;

      _lastTriedQr = raw;
      HapticFeedback.mediumImpact();
      await _performPair(
        serverUrl: parsed['url']!,
        code: parsed['code'],
        token: parsed['token'],
      );
      break;
    }
  }

  Future<void> _performPair({
    required String serverUrl,
    String? code,
    String? token,
  }) async {
    setState(() {
      _pairing = true;
      _error = null;
    });

    try {
      final station = await widget.api.pairStation(
        serverUrl: serverUrl,
        code: code,
        token: token,
      );
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      try {
        await _controller.stop();
      } catch (_) {}
      if (!mounted) return;
      widget.onPaired(station);
    } on ScannerApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _lastTriedQr = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to connect. Ensure phone and PC are on same Wi-Fi.';
        _lastTriedQr = null;
      });
    } finally {
      if (mounted) {
        setState(() => _pairing = false);
      }
    }
  }

  void _openManualSheet() {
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
                  const Icon(Icons.link, color: Color(0xFF34D399)),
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
                    icon: const Icon(Icons.close, color: Colors.white70),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlController,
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
                controller: _codeController,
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
                onPressed: _pairing
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        _performPair(
                          serverUrl: _urlController.text,
                          code: _codeController.text,
                        );
                      },
                icon: const Icon(Icons.qr_code_scanner),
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.onBack != null) {
          widget.onBack!();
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
                    if (widget.onBack != null) ...[
                      IconButton(
                        onPressed: widget.onBack,
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                        ),
                        tooltip: 'Back',
                      ),
                      const SizedBox(width: 4),
                    ],
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.qr_code_scanner_rounded,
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
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder(
                    valueListenable: _controller,
                    builder: (context, state, _) {
                      final torchOn = state.torchState == TorchState.on;
                      return IconButton(
                        onPressed: () => _controller.toggleTorch(),
                        icon: Icon(
                          torchOn ? Icons.flash_on : Icons.flash_off,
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
                        controller: _controller,
                        tapToFocus: true,
                        onDetect: _onQrDetect,
                        errorBuilder: (context, error) {
                          return Container(
                            color: const Color(0xFF0F172A),
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.videocam_off_rounded,
                                  color: Colors.amber,
                                  size: 48,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Camera unavailable: ${error.errorDetails?.message ?? error.errorCode.name}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _safeStartCamera,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry Camera'),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton(
                                  onPressed: _openManualSheet,
                                  child: const Text('Enter Pair Code Manually'),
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
                      if (_pairing)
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
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7F1D1D),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: Text(
                        _error!,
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
                    onPressed: _openManualSheet,
                    icon: const Icon(Icons.keyboard_alt_outlined, size: 18),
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
    );
  }
}
