import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:toastification/toastification.dart';

import 'models/customer_models.dart';
import 'models/pos_models.dart';
import 'models/scanner_models.dart';
import 'screens/customer_home_shell.dart';
import 'screens/login_screen.dart';
import 'screens/pair_screen.dart';
import 'screens/pos_home_shell.dart';
import 'screens/scanner_screen.dart';
import 'services/app_update_service.dart';
import 'services/customer_api.dart';
import 'services/pos_api.dart';
import 'theme/pos_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BillinPosScannerApp());
}

class AppRootController extends GetxController {
  final PosApi posApi = PosApi();
  final CustomerApi customerApi = CustomerApi();

  final Rxn<UserSession> session = Rxn<UserSession>();
  final Rxn<CustomerSession> customerSession = Rxn<CustomerSession>();
  final Rxn<PairedStation> scannerOnlyStation = Rxn<PairedStation>();
  final RxBool scannerOnlyMode = false.obs;
  final RxBool loading = true.obs;

  @override
  void onInit() {
    super.onInit();
    restoreState();
  }

  Future<void> restoreState() async {
    final savedSession = await posApi.loadSavedSession();
    final savedCustomer = await customerApi.loadSavedSession();
    final savedStation = await posApi.scannerApi.loadSavedStation();
    session.value = savedSession;
    customerSession.value = savedCustomer;
    scannerOnlyStation.value = savedStation;
    loading.value = false;
  }

  void updateCustomerSession(CustomerSession updated) {
    customerApi.saveSession(updated);
    customerSession.value = updated;
  }

  Future<void> logoutCustomer() async {
    await customerApi.clearSession();
    customerSession.value = null;
  }

  void updatePosSession(UserSession updated) {
    posApi.saveSession(updated);
    session.value = updated;
  }

  Future<void> logoutPos() async {
    await posApi.clearSession();
    session.value = null;
  }

  Future<void> unpairScanner() async {
    await posApi.scannerApi.clearStation();
    scannerOnlyStation.value = null;
  }
}

class BillinPosScannerApp extends StatelessWidget {
  const BillinPosScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ToastificationWrapper(
      child: GetMaterialApp(
        title: 'BillBadshah POS',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.light,
          scaffoldBackgroundColor: PosTheme.bg,
          colorScheme: ColorScheme.fromSeed(
            seedColor: PosTheme.primary,
            brightness: Brightness.light,
          ),
          iconTheme: const IconThemeData(size: 20, color: PosTheme.ink),
          appBarTheme: const AppBarTheme(
            iconTheme: IconThemeData(size: 22),
            actionsIconTheme: IconThemeData(size: 22),
          ),
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(iconSize: 22),
          ),
          chipTheme: ChipThemeData(
            selectedColor: PosTheme.ink,
            checkmarkColor: Colors.white,
            backgroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            side: const BorderSide(color: Color(0xFFE8EDF3)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            labelStyle: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: PosTheme.slate,
            ),
          ),
          useMaterial3: true,
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 42,
              minHeight: 42,
            ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 42,
              minHeight: 42,
            ),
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
      ),
    );
  }
}

class _PosAppRoot extends StatelessWidget {
  const _PosAppRoot();

  @override
  Widget build(BuildContext context) {
    final controller = Get.put(AppRootController(), permanent: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService.checkPlayStoreUpdate(context);
    });
    return Obx(() {
      if (controller.loading.value) {
        return const Scaffold(
          backgroundColor: PosTheme.bg,
          body: Center(
            child: CircularProgressIndicator(color: PosTheme.primary),
          ),
        );
      }

      final cs = controller.customerSession.value;
      if (cs != null) {
        return CustomerHomeShell(
          customerApi: controller.customerApi,
          session: cs,
          onSessionUpdated: controller.updateCustomerSession,
          onLogout: controller.logoutCustomer,
        );
      }

      final s = controller.session.value;
      if (s != null) {
        return PosHomeShell(
          posApi: controller.posApi,
          session: s,
          onSessionUpdated: controller.updatePosSession,
          onLogout: controller.logoutPos,
        );
      }

      if (controller.scannerOnlyMode.value) {
        final station = controller.scannerOnlyStation.value;
        if (station == null) {
          return PairScreen(
            api: controller.posApi.scannerApi,
            onBack: () => controller.scannerOnlyMode.value = false,
            onPaired: (st) => controller.scannerOnlyStation.value = st,
          );
        }
        return ScannerScreen(
          api: controller.posApi.scannerApi,
          station: station,
          onStationUpdated: (updated) =>
              controller.scannerOnlyStation.value = updated,
          onUnpair: controller.unpairScanner,
        );
      }

      return LoginScreen(
        posApi: controller.posApi,
        customerApi: controller.customerApi,
        onLoggedIn: (newSession) => controller.session.value = newSession,
        onCustomerLoggedIn: (newCs) =>
            controller.customerSession.value = newCs,
        onOpenScannerOnly: () => controller.scannerOnlyMode.value = true,
      );
    });
  }
}
