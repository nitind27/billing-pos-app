import '../models/pos_models.dart';

enum VoiceActionType {
  addItem,
  setGst,
  setDiscount,
  setCustomer,
  setPayment,
  removeItem,
  clearBill,
}

class VoiceAction {
  VoiceAction({
    required this.type,
    this.itemName,
    this.product,
    this.suggestions = const [],
    this.qty,
    this.unit,
    this.unitPrice,
    this.gstRate,
    this.isAdditiveGst = false,
    this.discountType,
    this.discountValue,
    this.customerName,
    this.customerPhone,
    this.paymentMode,
  });

  final VoiceActionType type;
  final String? itemName;
  final PosProduct? product;
  final List<PosProduct> suggestions;
  final double? qty;
  final String? unit;
  final double? unitPrice;
  final double? gstRate;
  final bool isAdditiveGst;
  final String? discountType; // PERCENT | FIXED
  final double? discountValue;
  final String? customerName;
  final String? customerPhone;
  final String? paymentMode; // CASH | UPI | CARD | CREDIT
}

class VoiceMatchOutcome {
  VoiceMatchOutcome({this.exactMatch, this.suggestions = const []});

  final PosProduct? exactMatch;
  final List<PosProduct> suggestions;
}

class VoiceParseResult {
  VoiceParseResult({
    required this.rawTranscript,
    required this.normalized,
    required this.actions,
  });

  final String rawTranscript;
  final String normalized;
  final List<VoiceAction> actions;
}

class VoiceBillingParser {
  static const Map<String, double> _hindiNumbers = {
    'ek': 1,
    'one': 1,
    'ik': 1,
    'do': 2,
    'two': 2,
    'teen': 3,
    'tin': 3,
    'three': 3,
    'char': 4,
    'chaar': 4,
    'four': 4,
    'paanch': 5,
    'panch': 5,
    'five': 5,
    'chhe': 6,
    'che': 6,
    'chhah': 6,
    'six': 6,
    'saat': 7,
    'sat': 7,
    'seven': 7,
    'aath': 8,
    'ath': 8,
    'eight': 8,
    'nau': 9,
    'nine': 9,
    'das': 10,
    'ten': 10,
    'gyarah': 11,
    'eleven': 11,
    'barah': 12,
    'twelve': 12,
    'pandrah': 15,
    'fifteen': 15,
    'bees': 20,
    'bis': 20,
    'twenty': 20,
    'pachis': 25,
    'pachees': 25,
    'tees': 30,
    'thirty': 30,
    'chalis': 40,
    'forty': 40,
    'pachas': 50,
    'fifty': 50,
    'saath': 60,
    'sixty': 60,
    'sattar': 70,
    'seventy': 70,
    'assi': 80,
    'eighty': 80,
    'nabbe': 90,
    'ninety': 90,
    'sau': 100,
    'hundred': 100,
    'aadha': 0.5,
    'adha': 0.5,
    'half': 0.5,
    'sava': 1.25,
    'dedh': 1.5,
    'dhai': 2.5,
    'paav': 0.25,
    'pav': 0.25,
    'quarter': 0.25,
    'एक': 1,
    'दो': 2,
    'तीन': 3,
    'चार': 4,
    'पांच': 5,
    'पाँच': 5,
    'छह': 6,
    'सात': 7,
    'आठ': 8,
    'नौ': 9,
    'दस': 10,
    'आधा': 0.5,
    'डेढ़': 1.5,
    'ढाई': 2.5,
    'सौ': 100,
  };

  static const Map<String, String> _unitAliases = {
    'kg': 'kg',
    'kilo': 'kg',
    'kilos': 'kg',
    'kilogram': 'kg',
    'kilograms': 'kg',
    'किलो': 'kg',
    'g': 'gm',
    'gm': 'gm',
    'gms': 'gm',
    'gram': 'gm',
    'grams': 'gm',
    'ग्राम': 'gm',
    'l': 'ltr',
    'ltr': 'ltr',
    'litre': 'ltr',
    'liter': 'ltr',
    'litres': 'ltr',
    'liters': 'ltr',
    'लीटर': 'ltr',
    'ml': 'ml',
    'pcs': 'pcs',
    'pc': 'pcs',
    'piece': 'pcs',
    'pieces': 'pcs',
    'nag': 'pcs',
    'नग': 'pcs',
    'pkt': 'pkt',
    'packet': 'pkt',
    'packets': 'pkt',
    'pack': 'pkt',
    'packs': 'pkt',
    'पैकेट': 'pkt',
    'box': 'box',
    'boxes': 'box',
    'dibba': 'box',
    'dozen': 'dozen',
    'darjan': 'dozen',
    'दर्जन': 'dozen',
    'bottle': 'bottle',
    'botal': 'bottle',
  };

  static String _phoneticKey(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '')
      .replaceAll('v', 'w')
      .replaceAll('ph', 'f')
      .replaceAll('aa', 'a')
      .replaceAll('ee', 'i')
      .replaceAll('oo', 'u');

  static bool phoneticMatch(String a, String b) {
    final na = _phoneticKey(a);
    final nb = _phoneticKey(b);
    if (na.isEmpty || nb.isEmpty) return false;
    return na.contains(nb) || nb.contains(na);
  }

  static VoiceMatchOutcome findCatalogMatches(
    String query,
    List<PosProduct> catalog,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || catalog.isEmpty) return VoiceMatchOutcome();

    final qKey = _phoneticKey(q);
    final qWords = q
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2)
        .toList();
    final scored = <({PosProduct product, int score})>[];

    for (final p in catalog) {
      final pName = p.name.toLowerCase();
      final pBarcode = p.barcode.toLowerCase();
      final pSku = p.sku.toLowerCase();
      final pCat = p.category.toLowerCase();
      final pKey = _phoneticKey(pName);

      if (pName == q || pBarcode == q || pSku == q || (qKey.length >= 3 && pKey == qKey)) {
        scored.add((product: p, score: 200));
        continue;
      }

      var score = 0;
      if (q.length >= 3 && (pName.contains(q) || phoneticMatch(pName, q))) {
        score += 90;
      }

      final pWords = pName
          .split(RegExp(r'[\s\-_/]+'))
          .where((w) => w.length >= 2)
          .toList();

      for (final qw in qWords) {
        final qwKey = _phoneticKey(qw);
        var bestWordScore = 0;
        for (final pw in pWords) {
          final pwKey = _phoneticKey(pw);
          if (pw == qw || (qwKey.length >= 2 && pwKey == qwKey)) {
            bestWordScore = bestWordScore < 50 ? 50 : bestWordScore;
          } else if (pw.startsWith(qw) ||
              (qwKey.length >= 3 && pwKey.startsWith(qwKey))) {
            bestWordScore = bestWordScore < 35 ? 35 : bestWordScore;
          } else if (pw.contains(qw) ||
              qw.contains(pw) ||
              (qwKey.length >= 3 && pwKey.contains(qwKey))) {
            bestWordScore = bestWordScore < 25 ? 25 : bestWordScore;
          } else if (qw.length >= 3 &&
              pw.length >= 3 &&
              pw.substring(0, 3) == qw.substring(0, 3)) {
            bestWordScore = bestWordScore < 16 ? 16 : bestWordScore;
          }
        }
        if (bestWordScore == 0 && (pCat.contains(qw) || (p.brand ?? '').toLowerCase().contains(qw))) {
          bestWordScore = 15;
        }
        score += bestWordScore;
      }

      if (score >= 15) {
        scored.add((product: p, score: score));
      }
    }

    if (scored.isEmpty) return VoiceMatchOutcome();

    scored.sort((a, b) {
      final sCmp = b.score.compareTo(a.score);
      if (sCmp != 0) return sCmp;
      // Prefer in-stock over out-of-stock when tied
      return (b.product.stockQty > 0 ? 1 : 0) - (a.product.stockQty > 0 ? 1 : 0);
    });

    final top = scored.first;
    final secondScore = scored.length > 1 ? scored[1].score : 0;
    final hasClearLead = scored.length == 1 || (top.score - secondScore) >= 20;
    final clearWinner = top.score >= 200 || (top.score >= 50 && hasClearLead);

    if (clearWinner) {
      return VoiceMatchOutcome(
        exactMatch: top.product,
        suggestions: scored.skip(1).take(4).map((e) => e.product).toList(),
      );
    }

    return VoiceMatchOutcome(
      exactMatch: null,
      suggestions: scored.take(6).map((e) => e.product).toList(),
    );
  }

  static PosProduct? _matchCatalog(String query, List<PosProduct> catalog) {
    return findCatalogMatches(query, catalog).exactMatch;
  }

  static String _normalize(String raw) {
    var s = raw.toLowerCase().trim();
    const devanagariDigits = '०१२३४५६७८९';
    for (var i = 0; i < devanagariDigits.length; i++) {
      s = s.replaceAll(devanagariDigits[i], '$i');
    }
    s = s
        .replaceAll('₹', ' rs ')
        .replaceAll(RegExp(r'\b(rupaye|rupees|rupee|rupay|rupaya|rupiya|ru|rs\.?|रुपये|रुपए|inr)\b'), ' rs ')
        .replaceAll(RegExp(r'\b(prati|per)\b|/'), ' per ')
        .replaceAll(RegExp(r'\b(percent|percentage|pratishat|प्रतिशत|taka)\b'), '%')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return s;
  }

  static String _replaceNumberWords(String text) {
    final tokens = text.split(' ');
    return tokens.map((t) {
      final clean = t.replaceAll(RegExp(r'[,.!?]'), '');
      if (_hindiNumbers.containsKey(clean)) {
        final v = _hindiNumbers[clean]!;
        return v == v.roundToDouble() ? '${v.toInt()}' : '$v';
      }
      return t;
    }).join(' ');
  }

  static VoiceParseResult parse(
    String rawTranscript,
    List<PosProduct> catalog, {
    double defaultGstRate = 0,
  }) {
    final norm = _replaceNumberWords(_normalize(rawTranscript));
    final clauses = norm
        .split(RegExp(r'(?:,|\band\b|\baur\b|\bऔर\b|\btatha\b|\bphir\b|\bplus\b|\bnext\b|;|\n)+'))
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();

    final actions = <VoiceAction>[];

    for (final clause in clauses) {
      // 1) Clear bill
      if (RegExp(r'\b(clear bill|saaf karo|reset bill|sab hatao|bill clear)\b')
          .hasMatch(clause)) {
        actions.add(VoiceAction(type: VoiceActionType.clearBill));
        continue;
      }

      // 2) Payment mode
      if (RegExp(r'\b(payment|pay|paid|mode)\b').hasMatch(clause) &&
          RegExp(r'\b(upi|qr|gpay|phonepe|paytm|cash|nakad|card|credit|udhar|udhaar)\b')
              .hasMatch(clause)) {
        var mode = 'CASH';
        if (RegExp(r'\b(upi|qr|gpay|phonepe|paytm)\b').hasMatch(clause)) {
          mode = 'UPI';
        } else if (clause.contains('card')) {
          mode = 'CARD';
        } else if (RegExp(r'\b(credit|udhar|udhaar)\b').hasMatch(clause)) {
          mode = 'CREDIT';
        }
        actions.add(VoiceAction(type: VoiceActionType.setPayment, paymentMode: mode));
        continue;
      }

      // 3) Set discount
      final discMatch = RegExp(
        r'(?:discount|chhoot|chhut|less)\s*(?:of|do|lagao)?\s*(\d+(?:\.\d+)?)\s*(%|rs)?',
      ).firstMatch(clause);
      if (discMatch != null) {
        final val = double.tryParse(discMatch.group(1)!) ?? 0;
        final isPct = discMatch.group(2) == '%';
        actions.add(VoiceAction(
          type: VoiceActionType.setDiscount,
          discountType: isPct ? 'PERCENT' : 'FIXED',
          discountValue: val,
        ));
        continue;
      }

      // 4) Remove item
      final remMatch = RegExp(
        r'(?:remove|hatao|hatado|delete|nikalo)\s+(.+)',
      ).firstMatch(clause);
      if (remMatch != null && !clause.contains('gst')) {
        final target = remMatch.group(1)!.trim();
        actions.add(VoiceAction(
          type: VoiceActionType.removeItem,
          itemName: target,
          product: _matchCatalog(target, catalog),
        ));
        continue;
      }

      // 5) Standalone GST clause: "chaval me 5% gst add kare" / "gst 18%" / "gst hatao"
      final gstMatch = RegExp(
        r'gst\s*(\d+(?:\.\d+)?)\s*%?|(\d+(?:\.\d+)?)\s*%?\s*gst',
      ).firstMatch(clause);
      final hasQtyOrPriceMarker = RegExp(
        r'\b(per|rs|kg|kilo|kilos|gm|gram|ltr|litre|pcs|pkt|pack|box|dozen)\b',
      ).hasMatch(clause);

      if (gstMatch != null && !hasQtyOrPriceMarker) {
        final removeGst = RegExp(r'\b(hatao|hataye|remove|zero|0)\b').hasMatch(clause);
        final rawRate = double.tryParse(gstMatch.group(1) ?? gstMatch.group(2) ?? '0') ?? 0;
        final gst = removeGst ? 0.0 : rawRate.clamp(0.0, 28.0);
        final explicitSet = RegExp(r'\b(set|sirf|only|fix|replace|hatao|hataye|remove)\b')
            .hasMatch(clause);
        final wantsAddMerge = !removeGst &&
            !explicitSet &&
            RegExp(r'\b(add|aur|extra|plus|jodo|jod|badhao|merge|lagao|laga)\b')
                .hasMatch(clause);
        var itemTarget = clause
            .replaceAll(RegExp(r'gst\s*\d+(?:\.\d+)?\s*%?|\d+(?:\.\d+)?\s*%?\s*gst'), '')
            .replaceAll(
              RegExp(r'\b(me|mein|usme|isme|par|pe|on|in|for|add|kare|karo|laga|lagao|lagaye|hatao|remove|set|sirf|only|fix|replace|aur|extra|plus|jodo|jod|badhao|merge|tax|ko|all|sab|bill)\b'),
              '',
            )
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        actions.add(VoiceAction(
          type: VoiceActionType.setGst,
          itemName: itemTarget.length < 2 ? null : itemTarget,
          product: itemTarget.length < 2 ? null : _matchCatalog(itemTarget, catalog),
          gstRate: gst,
          isAdditiveGst: wantsAddMerge,
        ));
        continue;
      }

      // 6) Customer phone/name
      final phoneMatch = RegExp(r'\b(\d{10})\b').firstMatch(clause);
      if (phoneMatch != null ||
          RegExp(r'\b(customer|grahak|party|naam)\b').hasMatch(clause)) {
        final cleaned = clause
            .replaceAll(RegExp(r'\b(customer|grahak|party|naam|name|add|set|karo|kare)\b'), '')
            .replaceAll(phoneMatch?.group(0) ?? '', '')
            .trim();
        actions.add(VoiceAction(
          type: VoiceActionType.setCustomer,
          customerName: cleaned.isEmpty ? null : cleaned,
          customerPhone: phoneMatch?.group(1),
        ));
        continue;
      }

      // 7) Add Item parsing + optional inline GST: e.g. "chaval 5 kg 10 rs per kg 5% gst"
      var working = clause
          .replaceAll(RegExp(r'\b(add|karo|kare|jodo|jod|dalo|daalo|lagao|laga|bill me)\b'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      double? inlineGst;
      final inlineGstRegex = RegExp(
        r'(\d+(?:\.\d+)?)\s*%?\s*gst|gst\s*(\d+(?:\.\d+)?)\s*%?',
      );
      final inlineGstMatch = inlineGstRegex.firstMatch(working);
      if (inlineGstMatch != null) {
        final rawG = double.tryParse(
          inlineGstMatch.group(1) ?? inlineGstMatch.group(2) ?? '0',
        );
        if (rawG != null) {
          inlineGst = rawG.clamp(0.0, 28.0);
        }
        working = working
            .replaceRange(inlineGstMatch.start, inlineGstMatch.end, ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      }

      // Detect inline rate: "<price> rs per <unit>" or "<price> rs" or "@ <price>" or "rate <price>"
      double? unitPrice;
      final rateRegex = RegExp(
        r'(?:@|rate|price|bhav|rs)\s*(\d+(?:\.\d+)?)(?:\s*per\s*[a-z\u0900-\u097f]+)?|(\d+(?:\.\d+)?)\s*rs(?:\s*per\s*[a-z\u0900-\u097f]+)?',
      );
      final rateMatch = rateRegex.firstMatch(working);
      if (rateMatch != null) {
        unitPrice = double.tryParse(
          rateMatch.group(1) ?? rateMatch.group(2) ?? '',
        );
        working = working
            .replaceRange(rateMatch.start, rateMatch.end, ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      }

      // Detect qty + optional unit
      double qty = 1;
      var unit = 'pcs';
      final qtyUnitRegex = RegExp(
        r'\b(\d+(?:\.\d+)?)\s*(kg|kilo|kilos|kilogram|kilograms|g|gm|gms|gram|grams|l|ltr|litre|liter|litres|liters|ml|pcs|pc|piece|pieces|nag|pkt|packet|packets|pack|packs|box|boxes|dibba|dozen|darjan|bottle|botal|किलो|ग्राम|लीटर|नग|पैकेट|दर्जन)?\b',
      );
      final qtyMatches = qtyUnitRegex.allMatches(working).toList();
      if (qtyMatches.isNotEmpty) {
        final picked = qtyMatches.firstWhere(
          (m) => m.group(2) != null,
          orElse: () => qtyMatches.first,
        );
        qty = double.tryParse(picked.group(1)!) ?? 1;
        final rawUnit = picked.group(2);
        if (rawUnit != null && _unitAliases.containsKey(rawUnit)) {
          unit = _unitAliases[rawUnit]!;
        }
        working = working
            .replaceRange(picked.start, picked.end, ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
      }

      final itemName = working
          .replaceAll(RegExp(r'\b(ka|ki|ke|for|of|the|a|me|mein|usme|isme|par|pe|gst)\b'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      if (itemName.isEmpty) continue;

      final matchOutcome = findCatalogMatches(itemName, catalog);
      final matchedProduct = matchOutcome.exactMatch;
      final resolvedPrice = unitPrice ?? matchedProduct?.sellingPrice ?? 0;
      final resolvedName = matchedProduct?.name ??
          itemName
              .split(' ')
              .map((w) => w.isEmpty ? '' : '${w[0].toUpperCase()}${w.substring(1)}')
              .join(' ');

      actions.add(VoiceAction(
        type: VoiceActionType.addItem,
        itemName: resolvedName,
        product: matchedProduct,
        suggestions: matchOutcome.suggestions,
        qty: qty,
        unit: matchedProduct?.unit ?? unit,
        unitPrice: resolvedPrice,
        gstRate: inlineGst ?? matchedProduct?.gstRate ?? defaultGstRate,
      ));
    }

    return VoiceParseResult(
      rawTranscript: rawTranscript,
      normalized: norm,
      actions: actions,
    );
  }
}
