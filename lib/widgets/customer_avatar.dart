import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../theme/pos_theme.dart';

class CustomerAvatar extends StatelessWidget {
  const CustomerAvatar({
    super.key,
    required this.name,
    required this.serverUrl,
    this.photoUrl,
    this.radius = 22,
  });

  final String name;
  final String serverUrl;
  final String? photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'U';
    final raw = (photoUrl ?? '').trim();

    if (raw.startsWith('data:image/')) {
      final commaIdx = raw.indexOf(',');
      if (commaIdx > 0) {
        try {
          final bytes = base64Decode(raw.substring(commaIdx + 1));
          return CircleAvatar(
            radius: radius,
            backgroundImage: MemoryImage(bytes),
            backgroundColor: PosTheme.primarySoft,
          );
        } catch (_) {
          // Fall back cleanly to initials
        }
      }
    }

    final resolved = PosProduct.resolveImageUrl(serverUrl, raw);
    if (resolved != null) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: NetworkImage(resolved),
        backgroundColor: PosTheme.primarySoft,
      );
    }

    return CircleAvatar(
      radius: radius,
      backgroundColor: PosTheme.primary,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: radius * 0.8,
        ),
      ),
    );
  }
}
