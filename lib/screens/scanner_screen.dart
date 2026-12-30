import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/scanner_models.dart';
import '../services/scanner_api.dart';
import 'payment_qr_screen.dart';
import 'package:hugeicons/hugeicons.dart';
import '../widgets/app_icon.dart';

class ScannerScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GetBuilder<_ScannerController>(
      global: false,
      init: _ScannerController(
        api: api,
        initialStation: station,
        onStationUpdated: onStationUpdated,
        onUnpair: onUnpair,
      ),
      builder: (c) {
        c.attachContext(context);
        return _buildContent(context, c);
      },
    );
  }

  Widget _buildContent(BuildContext context, _ScannerController c) {
    final isStockContext =
        c.mode == ScanMode.stockInward ||
        c.mode == ScanMode.stockReduce ||
        (c.mode == ScanMode.auto && c.station.activeScreen == 'STOCK');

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
                      color: c.needsRepair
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
                          c.station.storeName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '${c.station.stationLabel} (${c.station.stationCode}) • PC: ${c.station.activeScreen}',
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
                    valueListenable: c.paymentNotifier,
                    builder: (context, activePay, _) {
                      if (activePay == null || activePay.status != 'ACTIVE') {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: c.openPaymentQrScreen,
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
                                const AppIcon(
                                  HugeIcons.strokeRoundedQrCode,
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
                      color: c.station.activeScreen == 'STOCK'
                          ? const Color(0xFF0284C7).withValues(alpha: 0.25)
                          : const Color(0xFF10B981).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: c.station.activeScreen == 'STOCK'
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF34D399),
                      ),
                    ),
                    child: Text(
                      c.station.activeScreen == 'STOCK' ? 'STOCK' : 'BILLING',
                      style: TextStyle(
                        color: c.station.activeScreen == 'STOCK'
                            ? const Color(0xFF7DD3FC)
                            : const Color(0xFF6EE7B7),
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => c.confirmSwitchCounter(context),
                    icon: const AppIcon(
                      HugeIcons.strokeRoundedArrowLeftRight,
                      color: Colors.white70,
                    ),
                    tooltip: 'Switch Counter / Unpair',
                  ),
                ],
              ),
            ),

            // Mode Selector Pills
            SizedBox(
              height: 34,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                scrollDirection: Axis.horizontal,
                itemCount: ScanMode.values.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final m = ScanMode.values[index];
                  final selected = c.mode == m;
                  final activeColor = m == ScanMode.stockReduce
                      ? const Color(0xFFF59E0B)
                      : m == ScanMode.stockInward
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF10B981);
                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => c.setMode(m),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? activeColor
                            : const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected
                              ? activeColor
                              : const Color(0xFF1E293B),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF020617)
                                  : activeColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            m.label,
                            style: TextStyle(
                              color: selected
                                  ? const Color(0xFF020617)
                                  : Colors.white70,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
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
                        controller: c.controller,
                        tapToFocus: true,
                        onDetect: c.onBarcodeDetect,
                        errorBuilder: (context, error) {
                          return Container(
                            color: const Color(0xFF0F172A),
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const AppIcon(
                                  HugeIcons.strokeRoundedCamera01,
                                  color: Colors.amber,
                                  size: 40,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Camera error: ${error.errorDetails?.message ?? error.errorCode.name}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                const SizedBox(height: 12),
                                FilledButton.icon(
                                  onPressed: c.safeStartCamera,
                                  icon: const AppIcon(HugeIcons.strokeRoundedRefresh),
                                  label: const Text('Retry Camera'),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () => c.openManualBarcodeDialog(context),
                                  icon: const AppIcon(HugeIcons.strokeRoundedKeyboard),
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
                                color: c.sending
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
                                color: (c.sending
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
                                c.detectingBarcode != null
                                    ? 'Detected: ${c.detectingBarcode}...'
                                    : c.effectiveHint(),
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
                              valueListenable: c.controller,
                              builder: (context, state, _) {
                                final torchOn =
                                    state.torchState == TorchState.on;
                                return _CameraIconBtn(
                                  icon: torchOn
                                      ? HugeIcons.strokeRoundedFlash
                                      : HugeIcons.strokeRoundedFlashOff,
                                  active: torchOn,
                                  onTap: () => c.controller.toggleTorch(),
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: HugeIcons.strokeRoundedFocusPoint,
                              onTap: c.refocusCenter,
                            ),
                            const SizedBox(height: 8),
                            Material(
                              color: c.zoomLevel > 0
                                  ? const Color(0xFF10B981)
                                  : Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: c.cycleZoom,
                                child: SizedBox(
                                  width: 40,
                                  height: 36,
                                  child: Center(
                                    child: Text(
                                      c.zoomLabel(),
                                      style: TextStyle(
                                        color: c.zoomLevel > 0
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
                              icon: c.paused ? HugeIcons.strokeRoundedPlay : HugeIcons.strokeRoundedPause,
                              active: c.paused,
                              onTap: c.togglePause,
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: HugeIcons.strokeRoundedCameraRotated01,
                              onTap: () => c.controller.switchCamera(),
                            ),
                            const SizedBox(height: 8),
                            _CameraIconBtn(
                              icon: HugeIcons.strokeRoundedKeyboard,
                              onTap: () => c.openManualBarcodeDialog(context),
                            ),
                          ],
                        ),
                      ),

                      if (c.paused)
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
                              onPressed: c.togglePause,
                              icon: const AppIcon(HugeIcons.strokeRoundedPlay),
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
                          onPressed: c.qty > 1
                              ? () => c.setQty((c.qty - 1).clamp(1, 9999))
                              : null,
                          icon: const AppIcon(
                            HugeIcons.strokeRoundedRemove01,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => c.openCustomQtyDialog(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Qty ${c.formatQty(c.qty)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const AppIcon(
                                  HugeIcons.strokeRoundedEdit02,
                                  size: 14,
                                  color: Color(0xFF34D399),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => c.setQty((c.qty + 1).clamp(1, 9999)),
                          icon: const AppIcon(
                            HugeIcons.strokeRoundedAdd01,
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
                                onTap: () => c.setQty(preset),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.qty == preset
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFF0F172A),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: c.qty == preset
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF1E293B),
                                    ),
                                  ),
                                  child: Text(
                                    '×${preset.toInt()}',
                                    style: TextStyle(
                                      color: c.qty == preset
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
                            onTap: c.toggleLockQty,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: c.lockQty
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: c.lockQty
                                      ? const Color(0xFF38BDF8)
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              child: AppIcon(
                                c.lockQty ? HugeIcons.strokeRoundedLockPassword : HugeIcons.strokeRoundedSquareUnlock01,
                                size: 15,
                                color: c.lockQty
                                    ? const Color(0xFF020617)
                                    : Colors.white60,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: c.toggleContinuous,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: c.continuous
                                    ? const Color(0xFF1E293B)
                                    : const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: c.continuous
                                      ? const Color(0xFF34D399)
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              child: Text(
                                c.continuous ? 'Auto-Next' : '1-by-1',
                                style: TextStyle(
                                  color: c.continuous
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
                  if (c.errorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7F1D1D),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: Row(
                        children: [
                          const AppIcon(
                            HugeIcons.strokeRoundedAlertCircle,
                            color: Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              c.errorMessage!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (c.needsRepair)
                            TextButton(
                              onPressed: c.repairAndUnpair,
                              child: const Text(
                                'Re-Pair',
                                style: TextStyle(color: Colors.amber),
                              ),
                            ),
                        ],
                      ),
                    )
                  else if (c.lastResult != null)
                    Builder(
                      builder: (context) {
                        final res = c.lastResult!;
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
                            ? HugeIcons.strokeRoundedCheckmarkCircle02
                            : isInvalidBilling
                                ? HugeIcons.strokeRoundedAlertCircle
                                : HugeIcons.strokeRoundedAddSquare;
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
                              AppIcon(iconData, color: iconColor, size: 22),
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
                                          'Stock: ${c.formatQty(res.stockQty!)} ${res.unit ?? ''}',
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
                                  onPressed: c.sending
                                      ? null
                                      : () => c.submitScan(res.barcode),
                                  icon: const AppIcon(
                                    HugeIcons.strokeRoundedRepeat,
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
                          AppIcon(
                            HugeIcons.strokeRoundedQrCode,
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

                  if (c.history.length > 1) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 28,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: c.history.length - 1,
                        separatorBuilder: (context, index) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) {
                          final item = c.history[idx + 1];
                          return InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => c.submitScan(item.barcode),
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

class _ScannerController extends GetxController with WidgetsBindingObserver {
  _ScannerController({
    required this.api,
    required PairedStation initialStation,
    required this.onStationUpdated,
    required this.onUnpair,
  }) : station = initialStation;

  final ScannerApi api;
  final ValueChanged<PairedStation> onStationUpdated;
  final VoidCallback onUnpair;

  BuildContext? _context;

  final MobileScannerController controller = MobileScannerController(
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

  PairedStation station;
  ScanMode mode = ScanMode.auto;
  double qty = 1;
  bool lockQty = false;
  bool continuous = true;
  bool paused = false;
  bool sending = false;
  bool needsRepair = false;
  bool _startingCamera = false;
  double zoomLevel = 0.0;
  String? detectingBarcode;

  String _lastBarcode = '';
  DateTime _lastBarcodeAt = DateTime.fromMillisecondsSinceEpoch(0);

  ScanResult? lastResult;
  String? errorMessage;
  final List<ScanResult> history = [];
  Timer? _statusTimer;
  StreamSubscription<void>? _mobileStreamSub;
  final ValueNotifier<PaymentQrData?> paymentNotifier = ValueNotifier(null);
  final Set<String> _dismissedOrderIds = {};
  bool _qrScreenOpen = false;

  void attachContext(BuildContext context) {
    _context = context;
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _refreshStationStatus();
    _statusTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshStationStatus(),
    );
    _connectMobileStream();
    WidgetsBinding.instance.addPostFrameCallback((_) => safeStartCamera());
  }

  void setMode(ScanMode m) {
    mode = m;
    update();
  }

  void setQty(double value) {
    qty = value;
    update();
  }

  void toggleLockQty() {
    lockQty = !lockQty;
    update();
  }

  void toggleContinuous() {
    continuous = !continuous;
    update();
  }

  void _connectMobileStream() {
    _mobileStreamSub?.cancel();
    _mobileStreamSub = api.listenMobileEvents(
      station: station,
      onPaymentQr: (payment) {
        if (isClosed) return;
        paymentNotifier.value = payment;
        openPaymentQrScreen();
      },
      onPaymentStatus: (orderId, status, paidAt) {
        if (isClosed) return;
        final cur = paymentNotifier.value;
        if (cur != null && cur.orderId == orderId) {
          paymentNotifier.value = cur.copyWith(
            status: status,
            paidAt: paidAt,
          );
        }
      },
      onPaymentClear: (orderId) {
        if (isClosed) return;
        final cur = paymentNotifier.value;
        if (orderId == null || cur == null || cur.orderId == orderId) {
          paymentNotifier.value = null;
        }
      },
      onScreenChanged: (activeScreen) {
        if (isClosed) return;
        if (station.activeScreen != activeScreen) {
          final updated = station.copyWith(activeScreen: activeScreen);
          station = updated;
          update();
          onStationUpdated(updated);
        }
      },
    );
  }

  Future<void> openPaymentQrScreen() async {
    final ctx = _context;
    if (_qrScreenOpen || isClosed || ctx == null || !ctx.mounted || paymentNotifier.value == null) {
      return;
    }
    _qrScreenOpen = true;
    HapticFeedback.heavyImpact();
    await controller.stop().catchError((_) {});
    if (isClosed || !ctx.mounted) {
      _qrScreenOpen = false;
      return;
    }
    await Navigator.of(ctx).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PaymentQrScreen(
          api: api,
          station: station,
          paymentNotifier: paymentNotifier,
        ),
      ),
    );
    _qrScreenOpen = false;
    final currentAfterPop = paymentNotifier.value;
    if (currentAfterPop != null && currentAfterPop.status == 'ACTIVE') {
      _dismissedOrderIds.add(currentAfterPop.orderId);
    }
    if (!isClosed && !paused) {
      await safeStartCamera();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isClosed) return;
    if (state == AppLifecycleState.resumed && !paused && !_qrScreenOpen) {
      safeStartCamera();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      controller.stop().catchError((_) {});
    }
  }

  Future<void> safeStartCamera() async {
    if (_startingCamera || paused || isClosed) return;
    _startingCamera = true;
    try {
      try {
        await controller.stop();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (isClosed || paused) return;
      await controller.start();
      if (zoomLevel > 0) {
        controller.setZoomScale(zoomLevel).catchError((_) {});
      }
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (!isClosed && !paused) {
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
    _context = null;
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _mobileStreamSub?.cancel();
    paymentNotifier.dispose();
    controller.dispose();
    super.onClose();
  }

  Future<void> _refreshStationStatus() async {
    try {
      final updated = await api.refreshStatus(
        station,
        onActivePayment: (pay) {
          if (isClosed) return;
          if (_dismissedOrderIds.contains(pay.orderId)) return;
          final cur = paymentNotifier.value;
          if (cur == null || cur.orderId != pay.orderId) {
            paymentNotifier.value = pay;
            openPaymentQrScreen();
          }
        },
      );
      if (isClosed) return;
      station = updated;
      needsRepair = false;
      update();
      onStationUpdated(updated);
    } on ScannerApiException catch (e) {
      if (isClosed) return;
      if (e.statusCode == 401 || e.statusCode == 403) {
        needsRepair = true;
        errorMessage = e.message;
        update();
      }
    } catch (_) {
      // Ignore transient offline polls
    }
  }

  Future<void> onBarcodeDetect(BarcodeCapture capture) async {
    if (paused || sending) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim() ?? '';
      if (raw.isEmpty) continue;

      // Ignore pairing QR codes if accidentally pointed at PC screen
      if (api.parsePairingQr(raw) != null) continue;

      final now = DateTime.now();
      if (raw == _lastBarcode &&
          now.difference(_lastBarcodeAt).inMilliseconds < 1200) {
        continue;
      }

      _lastBarcode = raw;
      _lastBarcodeAt = now;
      await submitScan(raw);
      break;
    }
  }

  Future<void> submitScan(String barcode) async {
    if (sending) return;
    sending = true;
    detectingBarcode = barcode;
    errorMessage = null;
    update();

    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);

    try {
      final result = await api.sendScan(
        station: station,
        barcode: barcode,
        mode: mode,
        qty: qty,
      );
      if (isClosed) return;

      if (result.action == 'BILL_NOT_FOUND') {
        HapticFeedback.vibrate();
      } else {
        HapticFeedback.heavyImpact();
      }
      final updatedStation = station.copyWith(
        activeScreen: result.activeScreen,
      );
      station = updatedStation;
      lastResult = result;
      needsRepair = false;
      if (result.action != 'BILL_NOT_FOUND') {
        history.insert(0, result);
        if (history.length > 8) history.removeLast();
      }
      if (!lockQty) qty = 1;
      if (!continuous) paused = true;
      update();
      onStationUpdated(updatedStation);
    } on ScannerApiException catch (e) {
      if (isClosed) return;
      HapticFeedback.vibrate();
      errorMessage = e.message;
      needsRepair = e.statusCode == 401 || e.statusCode == 403;
      update();
    } catch (_) {
      if (isClosed) return;
      errorMessage = 'Could not send scan. Check Wi-Fi connection.';
      update();
    } finally {
      if (!isClosed) {
        sending = false;
        detectingBarcode = null;
        update();
      }
    }
  }

  Future<void> refocusCenter() async {
    HapticFeedback.selectionClick();
    await controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
  }

  Future<void> cycleZoom() async {
    final next = zoomLevel == 0.0
        ? 0.22
        : zoomLevel < 0.35
        ? 0.45
        : 0.0;
    zoomLevel = next;
    update();
    await controller.setZoomScale(next).catchError((_) {});
    await controller.setFocusPoint(const Offset(0.5, 0.5)).catchError((_) {});
  }

  String zoomLabel() {
    if (zoomLevel == 0.0) return '1×';
    if (zoomLevel < 0.35) return '1.5×';
    return '2×';
  }

  Future<void> togglePause() async {
    if (paused) {
      paused = false;
      update();
      await safeStartCamera();
    } else {
      await controller.stop().catchError((_) {});
      if (!isClosed) {
        paused = true;
        update();
      }
    }
  }

  void openCustomQtyDialog(BuildContext context) {
    final ctrl = TextEditingController(text: formatQty(qty));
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
                  setQty(parsed.clamp(0.01, 10000));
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
                      setQty(p);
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
                setQty(parsed.clamp(0.01, 10000));
                Navigator.pop(ctx);
              }
            },
            child: const Text('Set Qty'),
          ),
        ],
      ),
    );
  }

  void openManualBarcodeDialog(BuildContext context) {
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
              submitScan(val.trim());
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
                submitScan(val);
              }
            },
            child: const Text('Send Scan'),
          ),
        ],
      ),
    );
  }

  Future<void> repairAndUnpair() async {
    await controller.stop().catchError((_) {});
    await api.clearStation();
    if (!isClosed) onUnpair();
  }

  Future<void> confirmSwitchCounter(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text(
          'Switch POS Counter?',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        content: Text(
          'Unpair from "${station.storeName} • ${station.stationLabel}" and scan another counter QR code?',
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
      await controller.stop().catchError((_) {});
      await api.clearStation();
      if (!isClosed) onUnpair();
    }
  }

  String effectiveHint() {
    if (mode == ScanMode.auto) {
      return station.activeScreen == 'STOCK'
          ? 'Auto → Adding Stock (+${formatQty(qty)})'
          : 'Auto → Adding to Bill (×${formatQty(qty)})';
    }
    switch (mode) {
      case ScanMode.billing:
        return 'Direct Billing Mode (×${formatQty(qty)})';
      case ScanMode.stockInward:
        return 'Stock Inward Mode (+${formatQty(qty)})';
      case ScanMode.stockReduce:
        return 'Stock Reduce Mode (-${formatQty(qty)})';
      case ScanMode.stockLookup:
        return 'Lookup / Open Item on PC';
      case ScanMode.auto:
        return '';
    }
  }

  String formatQty(double q) {
    return q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(2);
  }
}

class _CameraIconBtn extends StatelessWidget {
  const _CameraIconBtn({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final AppIconData icon;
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
          child: AppIcon(
            icon,
            size: 20,
            color: active ? const Color(0xFF022C22) : Colors.white,
          ),
        ),
      ),
    );
  }
}