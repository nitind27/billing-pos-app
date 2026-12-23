import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/scanner_models.dart';
import '../services/scanner_api.dart';
import 'payment_qr_screen.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({
    super.key,
    required this.api,
    required this.station,
    required this.onStationUpdated,
    required this.onUnpair,
  });

  final ScannerApi api;
  final PairedStation station;
  final ValueChanged<PairedStation> onStationUpdated;
  final VoidCallback onUnpair;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    autoStart: false,
    cameraResolution: const Size(1280, 720),
    lensType: CameraLensType.normal,
    detectionSpeed: DetectionSpeed.unrestricted,
    autoZoom: false,
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.code93,
      BarcodeFormat.itf14,
      BarcodeFormat.qrCode,
    ],
  );

  late PairedStation _station;
  ScanMode _mode = ScanMode.auto;
  double _qty = 1;
  bool _lockQty = false;
  bool _continuous = true;
  bool _paused = false;
  bool _sending = false;
  bool _needsRepair = false;
  bool _startingCamera = false;
  double _zoomLevel = 0.0;
  String? _detectingBarcode;

  String _lastBarcode = '';
  DateTime _lastBarcodeAt = DateTime.fromMillisecondsSinceEpoch(0);

  ScanResult? _lastResult;
  String? _errorMessage;
  final List<ScanResult> _history = [];
  Timer? _statusTimer;
  StreamSubscription<void>? _mobileStreamSub;
  final ValueNotifier<PaymentQrData?> _paymentNotifier = ValueNotifier(null);
  final Set<String> _dismissedOrderIds = {};
  bool _qrScreenOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _station = widget.station;
    _refreshStationStatus();
    _statusTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshStationStatus(),
    );
    _connectMobileStream();
    WidgetsBinding.instance.addPostFrameCallback((_) => _safeStartCamera());
  }

  void _connectMobileStream() {
    _mobileStreamSub?.cancel();
    _mobileStreamSub = widget.api.listenMobileEvents(
      station: _station,
      onPaymentQr: (payment) {
        if (!mounted) return;
        _paymentNotifier.value = payment;
        _openPaymentQrScreen();
      },
      onPaymentStatus: (orderId, status, paidAt) {
        if (!mounted) return;
        final cur = _paymentNotifier.value;
        if (cur != null && cur.orderId == orderId) {
          _paymentNotifier.value = cur.copyWith(
            status: status,
            paidAt: paidAt,
          );
        }
      },
      onPaymentClear: (orderId) {
        if (!mounted) return;
        final cur = _paymentNotifier.value;
        if (orderId == null || cur == null || cur.orderId == orderId) {
          _paymentNotifier.value = null;
        }
      },
      onScreenChanged: (activeScreen) {
        if (!mounted) return;
        if (_station.activeScreen != activeScreen) {
          final updated = _station.copyWith(activeScreen: activeScreen);
          setState(() => _station = updated);
          widget.onStationUpdated(updated);
        }
      },
    );
  }

  Future<void> _openPaymentQrScreen() async {
    if (_qrScreenOpen || !mounted || _paymentNotifier.value == null) return;
    _qrScreenOpen = true;
    HapticFeedback.heavyImpact();
    await _controller.stop().catchError((_) {});
    if (!mounted) {
      _qrScreenOpen = false;
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PaymentQrScreen(
          api: widget.api,
          station: _station,
          paymentNotifier: _paymentNotifier,
        ),
      ),
    );
    _qrScreenOpen = false;
    final currentAfterPop = _paymentNotifier.value;
    if (currentAfterPop != null && currentAfterPop.status == 'ACTIVE') {
      _dismissedOrderIds.add(currentAfterPop.orderId);
    }
    if (mounted && !_paused) {
      await _safeStartCamera();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed && !_paused && !_qrScreenOpen) {
      _safeStartCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _controller.stop().catchError((_) {});
    }
  }

  Future<void> _safeStartCamera() async {
    if (_startingCamera || _paused || !mounted) return;
    _startingCamera = true;
    try {
      try {
        await _controller.stop();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted || _paused) return;
      await _controller.start();
      if (_zoomLevel > 0) {
        _controller.setZoomScale(_zoomLevel).catchError((_) {});
      }
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted && !_paused) {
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
    _statusTimer?.cancel();
    _mobileStreamSub?.cancel();
    _paymentNotifier.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _refreshStationStatus() async {
    try {
      final updated = await widget.api.refreshStatus(
        _station,
        onActivePayment: (pay) {
          if (!mounted) return;
          if (_dismissedOrderIds.contains(pay.orderId)) return;
          final cur = _paymentNotifier.value;
          if (cur == null || cur.orderId != pay.orderId) {
            _paymentNotifier.value = pay;
            _openPaymentQrScreen();
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _station = updated;
        _needsRepair = false;
      });
      widget.onStationUpdated(updated);
    } on ScannerApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401 || e.statusCode == 403) {
        setState(() {
          _needsRepair = true;
          _errorMessage = e.message;
        });
      }
    } catch (_) {
      // Ignore transient offline polls
    }
  }

  Future<void> _onBarcodeDetect(BarcodeCapture capture) async {
    if (_paused || _sending) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim() ?? '';
      if (raw.isEmpty) continue;

      // Ignore pairing QR codes if accidentally pointed at PC screen
      if (widget.api.parsePairingQr(raw) != null) continue;

      final now = DateTime.now();
      if (raw == _lastBarcode &&
          now.difference(_lastBarcodeAt).inMilliseconds < 1200) {
        continue;
      }

      _lastBarcode = raw;
      _lastBarcodeAt = now;
      await _submitScan(raw);
      break;
    }
  }

  Future<void> _submitScan(String barcode) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _detectingBarcode = barcode;
      _errorMessage = null;
    });

    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);

    try {
      final result = await widget.api.sendScan(
        station: _station,
        barcode: barcode,
        mode: _mode,
        qty: _qty,
      );
      if (!mounted) return;

      if (result.action == 'BILL_NOT_FOUND') {
        HapticFeedback.vibrate();
      } else {
        HapticFeedback.heavyImpact();
      }
      final updatedStation = _station.copyWith(
        activeScreen: result.activeScreen,
      );
      setState(() {
        _station = updatedStation;
        _lastResult = result;
        _needsRepair = false;
        if (result.action != 'BILL_NOT_FOUND') {
          _history.insert(0, result);
          if (_history.length > 8) _history.removeLast();
        }
        if (!_lockQty) _qty = 1;
        if (!_continuous) _paused = true;
      });
      widget.onStationUpdated(updatedStation);
    } on ScannerApiException catch (e) {
      if (!mounted) return;
      HapticFeedback.vibrate();
      setState(() {
        _errorMessage = e.message;
        _needsRepair = e.statusCode == 401 || e.statusCode == 403;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not send scan. Check Wi-Fi connection.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _detectingBarcode = null;
        });
      }
    }
  }

  Future<void> _refocusCenter() async {
    HapticFeedback.selectionClick();
    await _controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
  }

  Future<void> _cycleZoom() async {
    final next = _zoomLevel == 0.0
        ? 0.22
        : _zoomLevel < 0.35
        ? 0.45
        : 0.0;
    setState(() => _zoomLevel = next);
    await _controller.setZoomScale(next).catchError((_) {});
    await _controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
  }

  String _zoomLabel() {
    if (_zoomLevel == 0.0) return '1×';
    if (_zoomLevel < 0.35) return '1.5×';
    return '2×';
  }

  Future<void> _togglePause() async {
    if (_paused) {
      setState(() => _paused = false);
      await _safeStartCamera();
    } else {
      await _controller.stop().catchError((_) {});
      if (mounted) setState(() => _paused = true);
    }
  }

  void _openCustomQtyDialog() {
    final ctrl = TextEditingController(text: _formatQty(_qty));
    ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: ctrl.text.length,
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text(
          'Enter Quantity (1 Scan = Full Qty)',
          style: TextStyle(color: Colors.white, fontSize: 15),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                hintText: 'e.g. 100',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: const Color(0xFF1E293B),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (val) {
                final parsed = double.tryParse(val.trim());
                if (parsed != null && parsed > 0) {
                  setState(() => _qty = parsed.clamp(0.01, 10000));
                  Navigator.pop(ctx);
                }
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in const [10.0, 25.0, 50.0, 100.0, 200.0])
                  ActionChip(
                    label: Text('×${p.toInt()}'),
                    backgroundColor: const Color(0xFF1E293B),
                    labelStyle: const TextStyle(
                      color: Color(0xFF34D399),
                      fontWeight: FontWeight.bold,
                    ),
                    onPressed: () {
                      setState(() => _qty = p);
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: const Color(0xFF022C22),
            ),
            onPressed: () {
              final parsed = double.tryParse(ctrl.text.trim());
              if (parsed != null && parsed > 0) {
                setState(() => _qty = parsed.clamp(0.01, 10000));
                Navigator.pop(ctx);
              }
            },
            child: const Text('Set Qty'),
          ),
        ],
      ),
    );
  }

  void _openManualBarcodeDialog() {
    final textController = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text(
          'Enter Barcode / SKU',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: TextField(
          controller: textController,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'e.g. 8901314010520',
            hintStyle: const TextStyle(color: Colors.white38),
            filled: true,
            fillColor: const Color(0xFF1E293B),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
          onSubmitted: (val) {
            if (val.trim().isNotEmpty) {
              Navigator.pop(ctx);
              _submitScan(val.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: const Color(0xFF022C22),
            ),
            onPressed: () {
              final val = textController.text.trim();
              if (val.isNotEmpty) {
                Navigator.pop(ctx);
                _submitScan(val);
              }
            },
            child: const Text('Send Scan'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSwitchCounter() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text(
          'Switch POS Counter?',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: Text(
          'Unpair from "${_station.storeName} • ${_station.stationLabel}" and scan another counter QR code?',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Current'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Switch / Unpair'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await _controller.stop().catchError((_) {});
      await widget.api.clearStation();
      if (mounted) widget.onUnpair();
    }
  }

  String _effectiveHint() {
    if (_mode == ScanMode.auto) {
      return _station.activeScreen == 'STOCK'
          ? 'Auto → Adding Stock (+${_formatQty(_qty)})'
          : 'Auto → Adding to Bill (×${_formatQty(_qty)})';
    }
    switch (_mode) {
      case ScanMode.billing:
        return 'Direct Billing Mode (×${_formatQty(_qty)})';
      case ScanMode.stockInward:
        return 'Stock Inward Mode (+${_formatQty(_qty)})';
      case ScanMode.stockReduce:
        return 'Stock Reduce Mode (-${_formatQty(_qty)})';
      case ScanMode.stockLookup:
        return 'Lookup / Open Item on PC';
      case ScanMode.auto:
        return '';
    }
  }

  String _formatQty(double q) {
    return q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final isStockContext =
        _mode == ScanMode.stockInward ||
        _mode == ScanMode.stockReduce ||
        (_mode == ScanMode.auto && _station.activeScreen == 'STOCK');

    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      body: SafeArea(
        child: Column(
          children: [
            // Top Counter Status Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _needsRepair
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF10B981),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _station.storeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${_station.stationLabel} (${_station.stationCode}) • PC: ${_station.activeScreen}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ValueListenableBuilder<PaymentQrData?>(
                    valueListenable: _paymentNotifier,
                    builder: (context, activePay, _) {
                      if (activePay == null || activePay.status != 'ACTIVE') {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _openPaymentQrScreen,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.qr_code_2_rounded,
                                  color: Color(0xFF022C22),
                                  size: 13,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '₹${activePay.amount.toStringAsFixed(0)}',
                                  style: const TextStyle(
                                    color: Color(0xFF022C22),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _station.activeScreen == 'STOCK'
                          ? const Color(0xFF0284C7).withValues(alpha: 0.25)
                          : const Color(0xFF10B981).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _station.activeScreen == 'STOCK'
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF34D399),
                      ),
                    ),
                    child: Text(
                      _station.activeScreen == 'STOCK' ? 'STOCK' : 'BILLING',
                      style: TextStyle(
                        color: _station.activeScreen == 'STOCK'
                            ? const Color(0xFF7DD3FC)
                            : const Color(0xFF6EE7B7),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _confirmSwitchCounter,
                    icon: const Icon(
                      Icons.swap_horiz_rounded,
                      color: Colors.white70,
                    ),
                    tooltip: 'Switch Counter / Unpair',
                  ),
                ],
              ),
            ),

            // Mode Selector Pills
            SizedBox(
              height: 40,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                scrollDirection: Axis.horizontal,
                itemCount: ScanMode.values.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final m = ScanMode.values[index];
                  final selected = _mode == m;
                  final activeColor = m == ScanMode.stockReduce
                      ? const Color(0xFFF59E0B)
                      : m == ScanMode.stockInward
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF10B981);
                  return ChoiceChip(
                    label: Text(m.label),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _mode = m),
                    backgroundColor: const Color(0xFF0F172A),
                    selectedColor: activeColor,
                    side: BorderSide(
                      color: selected ? activeColor : const Color(0xFF1E293B),
                    ),
                    labelStyle: TextStyle(
                      color: selected ? const Color(0xFF020617) : Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 8),

            // Live Camera Scanner Area
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: _controller,
                        tapToFocus: true,
                        onDetect: _onBarcodeDetect,
                        errorBuilder: (context, error) {
                          return Container(
                            color: const Color(0xFF0F172A),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.camera_alt_outlined,
                                  color: Colors.amber,
                                  size: 44,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Camera error: ${error.errorDetails?.message ?? error.errorCode.name}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: _safeStartCamera,
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retry Camera'),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: _openManualBarcodeDialog,
                                  icon: const Icon(Icons.keyboard),
                                  label: const Text('Enter Barcode Manually'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),

                      // Aiming Frame Overlay (IgnorePointer so tap-to-focus reaches camera)
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            width: 280,
                            height: 160,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: _sending
                                    ? Colors.amber
                                    : isStockContext
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFF34D399),
                                width: 2.5,
                              ),
                            ),
                            child: Center(
                              child: Container(
                                height: 1.5,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                color: (_sending
                                        ? Colors.amber
                                        : isStockContext
                                        ? const Color(0xFF38BDF8)
                                        : const Color(0xFF34D399))
                                    .withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Top Mode Hint Banner
                      Positioned(
                        top: 10,
                        left: 12,
                        right: 60,
                        child: IgnorePointer(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _detectingBarcode != null
                                    ? 'Detected: $_detectingBarcode...'
                                    : _effectiveHint(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                      // Right Floating Camera Controls
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Column(
                          children: [
                            ValueListenableBuilder(
                              valueListenable: _controller,
                              builder: (context, state, _) {
                                final torchOn =
                                    state.torchState == TorchState.on;
                                return _CameraIconBtn(
                                  icon: torchOn
                                      ? Icons.flash_on
                                      : Icons.flash_off,
                                  active: torchOn,
                                  onTap: () => _controller.toggleTorch(),
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: Icons.center_focus_strong_rounded,
                              onTap: _refocusCenter,
                            ),
                            const SizedBox(height: 8),
                            Material(
                              color: _zoomLevel > 0
                                  ? const Color(0xFF10B981)
                                  : Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: _cycleZoom,
                                child: SizedBox(
                                  width: 40,
                                  height: 36,
                                  child: Center(
                                    child: Text(
                                      _zoomLabel(),
                                      style: TextStyle(
                                        color: _zoomLevel > 0
                                            ? const Color(0xFF022C22)
                                            : Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: _paused ? Icons.play_arrow : Icons.pause,
                              active: _paused,
                              onTap: _togglePause,
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: Icons.cameraswitch_outlined,
                              onTap: () => _controller.switchCamera(),
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: Icons.keyboard_alt_outlined,
                              onTap: _openManualBarcodeDialog,
                            ),
                          ],
                        ),
                      ),

                      if (_paused)
                        Container(
                          color: Colors.black54,
                          child: Center(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF10B981),
                                foregroundColor: const Color(0xFF022C22),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                              ),
                              onPressed: _togglePause,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text(
                                'Tap to Resume Scanner',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),

            // Quantity & Continuous Scan Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF1E293B)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: _qty > 1
                              ? () => setState(
                                    () => _qty = (_qty - 1).clamp(1, 9999),
                                  )
                              : null,
                          icon: const Icon(
                            Icons.remove,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _openCustomQtyDialog,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Qty ${_formatQty(_qty)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const Icon(
                                  Icons.edit,
                                  size: 12,
                                  color: Color(0xFF34D399),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(
                            () => _qty = (_qty + 1).clamp(1, 9999),
                          ),
                          icon: const Icon(
                            Icons.add,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final preset in const [
                            1.0,
                            5.0,
                            10.0,
                            20.0,
                            50.0,
                            100.0,
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => setState(() => _qty = preset),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _qty == preset
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFF0F172A),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _qty == preset
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF1E293B),
                                    ),
                                  ),
                                  child: Text(
                                    '×${preset.toInt()}',
                                    style: TextStyle(
                                      color: _qty == preset
                                          ? const Color(0xFF022C22)
                                          : Colors.white70,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => _lockQty = !_lockQty),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _lockQty
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _lockQty
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              child: Icon(
                                _lockQty ? Icons.lock : Icons.lock_open,
                                size: 15,
                                color: _lockQty
                                    ? const Color(0xFF020617)
                                    : Colors.white60,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () =>
                                setState(() => _continuous = !_continuous),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: _continuous
                                    ? const Color(0xFF1E293B)
                                    : const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _continuous
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              child: Text(
                                _continuous ? 'Auto-Next' : '1-by-1',
                                style: TextStyle(
                                  color: _continuous
                                      ? const Color(0xFF34D399)
                                      : Colors.white60,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Live Scan Result & Recent History Card
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7F1D1D),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_needsRepair)
                            TextButton(
                              onPressed: () async {
                                await _controller.stop().catchError((_) {});
                                await widget.api.clearStation();
                                if (mounted) widget.onUnpair();
                              },
                              child: const Text(
                                'Re-Pair',
                                style: TextStyle(color: Colors.amber),
                              ),
                            ),
                        ],
                      ),
                    )
                  else if (_lastResult != null)
                    Builder(
                      builder: (context) {
                        final res = _lastResult!;
                        final isInvalidBilling =
                            res.action == 'BILL_NOT_FOUND';
                        final bgColor = res.found
                            ? const Color(0xFF064E3B)
                            : isInvalidBilling
                                ? const Color(0xFF7F1D1D)
                                : const Color(0xFF78350F);
                        final borderColor = res.found
                            ? const Color(0xFF10B981)
                            : isInvalidBilling
                                ? const Color(0xFFEF4444)
                                : const Color(0xFFF59E0B);
                        final iconData = res.found
                            ? Icons.check_circle_rounded
                            : isInvalidBilling
                                ? Icons.error_outline_rounded
                                : Icons.add_box_rounded;
                        final iconColor = res.found
                            ? const Color(0xFF34D399)
                            : isInvalidBilling
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFFBBF24);

                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: bgColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor),
                          ),
                          child: Row(
                            children: [
                              Icon(iconData, color: iconColor, size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      res.message,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        res.barcode,
                                        if (isInvalidBilling)
                                          'Invalid barcode for billing',
                                        if (res.sellingPrice != null)
                                          '₹${res.sellingPrice!.toStringAsFixed(0)}',
                                        if (res.stockQty != null)
                                          'Stock: ${_formatQty(res.stockQty!)} ${res.unit ?? ''}',
                                      ].join('  •  '),
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isInvalidBilling)
                                IconButton(
                                  onPressed: _sending
                                      ? null
                                      : () => _submitScan(res.barcode),
                                  icon: const Icon(
                                    Icons.replay_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  tooltip: 'Scan same item again',
                                ),
                            ],
                          ),
                        );
                      },
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF1E293B)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.qr_code_2_rounded,
                            color: Color(0xFF34D399),
                            size: 20,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Ready to scan — barcodes appear directly on PC without reload',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (_history.length > 1) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 28,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _history.length - 1,
                        separatorBuilder: (context, index) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) {
                          final item = _history[idx + 1];
                          return InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _submitScan(item.barcode),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF1E293B),
                                ),
                              ),
                              child: Text(
                                item.productName ?? item.barcode,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CameraIconBtn extends StatelessWidget {
  const _CameraIconBtn({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? const Color(0xFF10B981)
          : Colors.black.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(
            icon,
            size: 20,
            color: active ? const Color(0xFF022C22) : Colors.white,
          ),
        ),
      ),
    );
  }
}
