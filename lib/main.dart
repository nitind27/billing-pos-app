import 'package:flutter/material.dart';

import 'models/customer_models.dart';
import 'models/pos_models.dart';
import 'models/scanner_models.dart';
import 'screens/customer_home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/pair_screen.dart';
import 'screens/pos_home_shell.dart';
import 'screens/scanner_screen.dart';
import 'services/customer_api.dart';
import 'services/pos_api.dart';
import 'theme/pos_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BillinPosScannerApp());
}

class BillinPosScannerApp extends StatelessWidget {
  const BillinPosScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BillBadshah POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: PosTheme.bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: PosTheme.primary,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: PosTheme.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: PosTheme.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: PosTheme.primary, width: 1.6),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: PosTheme.danger),
          ),
          labelStyle: const TextStyle(
            fontSize: 13,
            color: PosTheme.slate,
            fontWeight: FontWeight.w500,
          ),
          hintStyle: const TextStyle(fontSize: 13, color: PosTheme.muted),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            textStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            side: const BorderSide(color: PosTheme.border),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
        ),
      ),
      home: const _PosAppRoot(),
    );
  }
}

class _PosAppRoot extends StatefulWidget {
  const _PosAppRoot();

  @override
  State<_PosAppRoot> createState() => _PosAppRootState();
}

class _PosAppRootState extends State<_PosAppRoot> {
  final PosApi _posApi = PosApi();
  final CustomerApi _customerApi = CustomerApi();

  UserSession? _session;
  CustomerSession? _customerSession;
  PairedStation? _scannerOnlyStation;
  bool _scannerOnlyMode = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _restoreState();
  }

  Future<void> _restoreState() async {
    final savedSession = await _posApi.loadSavedSession();
    final savedCustomer = await _customerApi.loadSavedSession();
    final savedStation = await _posApi.scannerApi.loadSavedStation();
    if (!mounted) return;
    setState(() {
      _session = savedSession;
      _customerSession = savedCustomer;
      _scannerOnlyStation = savedStation;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: PosTheme.bg,
        body: Center(
          child: CircularProgressIndicator(color: PosTheme.primary),
        ),
      );
    }

    if (_customerSession != null) {
      return CustomerHomeShell(
        customerApi: _customerApi,
        session: _customerSession!,
        onSessionUpdated: (updated) {
          _customerApi.saveSession(updated);
          setState(() => _customerSession = updated);
        },
        onLogout: () async {
          await _customerApi.clearSession();
          if (mounted) setState(() => _customerSession = null);
        },
      );
    }

    if (_session != null) {
      return PosHomeShell(
        posApi: _posApi,
        session: _session!,
        onSessionUpdated: (updated) {
          _posApi.saveSession(updated);
          setState(() => _session = updated);
        },
        onLogout: () async {
          await _posApi.clearSession();
          if (mounted) setState(() => _session = null);
        },
      );
    }

    if (_scannerOnlyMode) {
      if (_scannerOnlyStation == null) {
        return PairScreen(
          api: _posApi.scannerApi,
          onBack: () => setState(() => _scannerOnlyMode = false),
          onPaired: (station) => setState(() => _scannerOnlyStation = station),
        );
      }
      return ScannerScreen(
        api: _posApi.scannerApi,
        station: _scannerOnlyStation!,
        onStationUpdated: (updated) => _scannerOnlyStation = updated,
        onUnpair: () async {
          await _posApi.scannerApi.clearStation();
          if (mounted) {
            setState(() {
              _scannerOnlyStation = null;
            });
          }
        },
      );
    }

    return LoginScreen(
      posApi: _posApi,
      customerApi: _customerApi,
      onLoggedIn: (session) => setState(() => _session = session),
      onCustomerLoggedIn: (cs) => setState(() => _customerSession = cs),
      onOpenScannerOnly: () => setState(() => _scannerOnlyMode = true),
    );
  }
}
