import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/scanner_models.dart';
import '../services/scanner_api.dart';
import '../utils/app_toast.dart';
import '../widgets/app_icon.dart';

class PaymentQrController extends GetxController {
  PaymentQrController({
    required this.api,
    required this.station,
    required this.paymentNotifier,
  });

  final ScannerApi api;
  final PairedStation station;
  final ValueNotifier<PaymentQrData?> paymentNotifier;

  Timer? _countdownTimer;
  Timer? _pollTimer;
  int remainingSec = 0;
  int totalSec = 300;
  String? _trackedOrderId;
  bool _playedPaidFeedback = false;
  bool confirming = false;

  @override
  void onInit() {
    super.onInit();
    paymentNotifier.addListener(_onPaymentChanged);
    _syncTimers();
    _countdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tickCountdown(),
    );
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _pollStatus(),
    );
  }

  @override
  void onClose() {
    paymentNotifier.removeListener(_onPaymentChanged);
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    super.onClose();
  }

  void _popIfPossible() {
    final nav = Get.key.currentState;
    if (nav != null && nav.canPop()) {
      nav.maybePop();
    }
  }

  void _onPaymentChanged() {
    if (isClosed) return;
    _syncTimers();
    final payment = paymentNotifier.value;
    if (payment == null) {
      _popIfPossible();
      return;
    }
    if (payment.status == 'PAID' && !_playedPaidFeedback) {
      _playedPaidFeedback = true;
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.click);
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (!isClosed) _popIfPossible();
      });
    }
    update();
  }

  void _syncTimers() {
    final p = paymentNotifier.value;
    if (p == null) return;
    if (_trackedOrderId != p.orderId) {
      _trackedOrderId = p.orderId;
      _playedPaidFeedback = p.status == 'PAID';
      final total = p.expiresAt.difference(p.createdAt).inSeconds;
      totalSec = total > 0 ? total : 300;
    }
    remainingSec = p.expiresAt
        .difference(DateTime.now())
        .inSeconds
        .clamp(0, 86400);
  }

  void _tickCountdown() {
    final p = paymentNotifier.value;
    if (p == null || p.status != 'ACTIVE') return;
    final rem = p.expiresAt.difference(DateTime.now()).inSeconds;
    remainingSec = rem > 0 ? rem : 0;
    if (!isClosed) update();
  }

  Future<void> _pollStatus() async {
    final p = paymentNotifier.value;
    if (p == null || p.status != 'ACTIVE') return;
    try {
      final updated = await api.fetchPaymentStatus(
        station: station,
        orderId: p.orderId,
      );
      if (updated != null && !isClosed && updated.status != p.status) {
        paymentNotifier.value = updated;
      }
    } catch (_) {
      // Ignore transient poll error
    }
  }

  Future<void> markPaid() async {
    final p = paymentNotifier.value;
    if (p == null || confirming) return;
    confirming = true;
    update();
    try {
      final updated = await api.confirmPaymentPaid(
        station: station,
        orderId: p.orderId,
      );
      if (isClosed) return;
      if (updated != null) {
        paymentNotifier.value = updated;
      } else {
        AppToast.error('Could not confirm payment on POS. Try again.');
      }
    } catch (_) {
      if (!isClosed) {
        AppToast.error('Network error confirming payment. Check Wi-Fi.');
      }
    } finally {
      confirming = false;
      if (!isClosed) update();
    }
  }

  String formatClock(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Uint8List? decodeQrBytes(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return base64Decode(raw);
    } catch (_) {
      return null;
    }
  }
}

class PaymentQrScreen extends StatelessWidget {
  const PaymentQrScreen({
    super.key,
    required this.api,
    required this.station,
    required this.paymentNotifier,
  });

  final ScannerApi api;
  final PairedStation station;
  final ValueNotifier<PaymentQrData?> paymentNotifier;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<PaymentQrController>(
      global: false,
      init: PaymentQrController(
        api: api,
        station: station,
        paymentNotifier: paymentNotifier,
      ),
      builder: (c) {
        final payment = paymentNotifier.value;
        if (payment == null) {
          return const Scaffold(backgroundColor: Color(0xFF020617));
        }

        final isPaid = payment.status == 'PAID';
        final isExpired =
            payment.status == 'EXPIRED' ||
            (payment.status == 'ACTIVE' && c.remainingSec <= 0);
        final isCancelled = payment.status == 'CANCELLED';
        final progress = c.totalSec > 0
            ? (c.remainingSec / c.totalSec).clamp(0.0, 1.0)
            : 0.0;
        final qrBytes = c.decodeQrBytes(payment.qrBase64);

        return Scaffold(
          backgroundColor: const Color(0xFF020617),
          body: SafeArea(
            child: Column(
              children: [
                // Top Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF10B981,
                          ).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.5),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              HugeIcons.strokeRoundedQrCode,
                              color: Color(0xFF34D399),
                              size: 16,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Store UPI QR Payment',
                              style: TextStyle(
                                color: Color(0xFF6EE7B7),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const AppIcon(
                          HugeIcons.strokeRoundedQrCodeScan,
                          color: Colors.white70,
                          size: 18,
                        ),
                        label: const Text(
                          'Scanner',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: Column(
                      children: [
                        Text(
                          payment.storeName,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          payment.stationLabel,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Amount
                        Text(
                          '₹${payment.amount.toStringAsFixed(payment.amount == payment.amount.roundToDouble() ? 0 : 2)}',
                          style: const TextStyle(
                            color: Color(0xFF34D399),
                            fontSize: 38,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (isPaid)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: const Color(0xFF064E3B),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: const Color(0xFF10B981),
                                width: 2,
                              ),
                            ),
                            child: Column(
                              children: [
                                const AppIcon(
                                  HugeIcons.strokeRoundedCheckmarkCircle02,
                                  color: Color(0xFF34D399),
                                  size: 72,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Payment Received!',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Paid to ${payment.upiId}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Bill printing on POS counter...',
                                  style: TextStyle(
                                    color: Color(0xFF6EE7B7),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.2),
                                  blurRadius: 24,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: (isExpired || isCancelled)
                                      ? 0.18
                                      : 1.0,
                                  child: payment.upiUri.isNotEmpty
                                      ? QrImageView(
                                          data: payment.upiUri,
                                          size: 225,
                                          backgroundColor: Colors.white,
                                        )
                                      : qrBytes != null
                                      ? Image.memory(
                                          qrBytes,
                                          width: 225,
                                          height: 225,
                                          gaplessPlayback: true,
                                          fit: BoxFit.contain,
                                        )
                                      : const SizedBox(
                                          width: 225,
                                          height: 225,
                                          child: Center(
                                            child: Text(
                                              'QR unavailable',
                                              style: TextStyle(
                                                color: Colors.black54,
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                                if (isExpired || isCancelled)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF991B1B),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      isCancelled
                                          ? 'CANCELLED ON PC'
                                          : 'QR EXPIRED',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),

                        const SizedBox(height: 14),

                        // Countdown Timer Card
                        if (!isPaid)
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      isExpired
                                          ? 'QR Time Expired'
                                          : isCancelled
                                          ? 'Cancelled'
                                          : 'Scan & Pay directly to Store UPI',
                                      style: TextStyle(
                                        color: isExpired || isCancelled
                                            ? const Color(0xFFFCA5A5)
                                            : Colors.white70,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isExpired
                                            ? const Color(0xFF7F1D1D)
                                            : c.remainingSec <= 60
                                            ? const Color(0xFF78350F)
                                            : const Color(0xFF064E3B),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const AppIcon(
                                            HugeIcons.strokeRoundedTimer01,
                                            color: Colors.white,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            c.formatClock(c.remainingSec),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontFamily: 'monospace',
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: isExpired ? 0 : progress,
                                    minHeight: 6,
                                    backgroundColor: const Color(0xFF1E293B),
                                    color: c.remainingSec <= 60
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF10B981),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        const SizedBox(height: 12),

                        // Formatted UPI Details
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFF1E293B)),
                          ),
                          child: Column(
                            children: [
                              _InfoRow('Payee Name', payment.upiName),
                              _InfoRow('UPI ID', payment.upiId),
                              _InfoRow('Ref No', payment.orderId),
                              const Divider(
                                color: Color(0xFF1E293B),
                                height: 18,
                              ),
                              const Text(
                                'Scan with GPay • PhonePe • Paytm • BHIM UPI',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: Row(
                    children: [
                      if (!isPaid && !isCancelled) ...[
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF10B981),
                              foregroundColor: const Color(0xFF022C22),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: c.confirming ? null : c.markPaid,
                            icon: const AppIcon(
                              HugeIcons.strokeRoundedCheckmarkCircle02,
                              size: 18,
                            ),
                            label: Text(
                              c.confirming ? 'Saving...' : 'Payment Received ✓',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: isPaid
                                ? const Color(0xFF10B981)
                                : const Color(0xFF1E293B),
                            foregroundColor: isPaid
                                ? const Color(0xFF022C22)
                                : Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                          icon: AppIcon(
                            isPaid
                                ? HugeIcons.strokeRoundedTick02
                                : HugeIcons.strokeRoundedQrCodeScan,
                            size: 18,
                          ),
                          label: Text(
                            isPaid ? 'Done — Scanner' : 'Scanner',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 12),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
