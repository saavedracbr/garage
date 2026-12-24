import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';
import 'package:garage/main.dart';
import 'package:garage/services/export_delivery.dart';
import 'package:garage/services/notification_service.dart';
import 'package:garage/state/app_controller.dart';
import 'package:garage/ui/widgets/plan_item_form_sheet.dart';
import 'package:garage/ui/widgets/record_form_sheet.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingCloudRepo implements GarageRepository {
  _RecordingCloudRepo(this.inner);

  final InMemoryGarageRepository inner;
  int callCount = 0;
  int watchAttempts = 0;
  Completer<void>? nextInitGate;
  Object? nextInitError;
  Stream<GarageSnapshot> Function(String uid, int attempt)? watchOverride;

  @override
  Stream<GarageSnapshot> watchWorkspace(String uid) {
    callCount++;
    watchAttempts++;
    if (watchOverride != null) {
      return watchOverride!(uid, watchAttempts);
    }
    return inner.watchWorkspace(uid);
  }

  @override
  Future<GarageSnapshot> loadWorkspace(String uid) {
    callCount++;
    return inner.loadWorkspace(uid);
  }

  @override
  Future<void> savePreferences(String uid, UserPreferences prefs) {
    callCount++;
    return inner.savePreferences(uid, prefs);
  }

  @override
  Future<void> initializeVehicleWorkspace({
    required String uid,
    required UserPreferences preferences,
    required Vehicle vehicle,
    required List<MaintenancePlanItem> planItems,
    required OdometerLog initialOdometerLog,
  }) async {
    callCount++;
    final Completer<void>? gate = nextInitGate;
    nextInitGate = null;
    if (gate != null) {
      await gate.future;
    }
    final Object? err = nextInitError;
    nextInitError = null;
    if (err != null) {
      throw err;
    }
    await inner.initializeVehicleWorkspace(
      uid: uid,
      preferences: preferences,
      vehicle: vehicle,
      planItems: planItems,
      initialOdometerLog: initialOdometerLog,
    );
  }

  @override
  Future<void> saveVehicle(String uid, Vehicle vehicle) {
    callCount++;
    return inner.saveVehicle(uid, vehicle);
  }

  @override
  Future<void> logOdometerReading({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog log,
  }) {
    callCount++;
    return inner.logOdometerReading(
      uid: uid,
      updatedVehicle: updatedVehicle,
      log: log,
    );
  }

  @override
  Future<void> upsertPlanItem(
    String uid,
    String vehicleId,
    MaintenancePlanItem item,
  ) {
    callCount++;
    return inner.upsertPlanItem(uid, vehicleId, item);
  }

  @override
  Future<void> deletePlanItem(String uid, String vehicleId, String itemId) {
    callCount++;
    return inner.deletePlanItem(uid, vehicleId, itemId);
  }

  @override
  Future<void> saveRecordAtomic({
    required String uid,
    required String vehicleId,
    required MaintenanceRecord record,
    required List<MaintenancePlanItem> updatedPlanItems,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  }) {
    callCount++;
    return inner.saveRecordAtomic(
      uid: uid,
      vehicleId: vehicleId,
      record: record,
      updatedPlanItems: updatedPlanItems,
      updatedVehicle: updatedVehicle,
      newOdometerLog: newOdometerLog,
    );
  }

  @override
  Future<void> deleteRecordAtomic({
    required String uid,
    required String vehicleId,
    required String recordId,
    required List<MaintenancePlanItem> revertedPlanItems,
  }) {
    callCount++;
    return inner.deleteRecordAtomic(
      uid: uid,
      vehicleId: vehicleId,
      recordId: recordId,
      revertedPlanItems: revertedPlanItems,
    );
  }

  @override
  Future<void> restoreBackup({
    required String uid,
    required BackupBundle bundle,
  }) {
    callCount++;
    return inner.restoreBackup(uid: uid, bundle: bundle);
  }

  @override
  Future<void> updateOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required OdometerLog updatedLog,
  }) {
    callCount++;
    return inner.updateOdometerLog(
      uid: uid,
      updatedVehicle: updatedVehicle,
      updatedLog: updatedLog,
    );
  }

  @override
  Future<void> deleteOdometerLog({
    required String uid,
    required Vehicle updatedVehicle,
    required String logId,
  }) {
    callCount++;
    return inner.deleteOdometerLog(
      uid: uid,
      updatedVehicle: updatedVehicle,
      logId: logId,
    );
  }

  @override
  Future<void> upsertPlanItemsBatch(
    String uid,
    String vehicleId,
    List<MaintenancePlanItem> items,
  ) {
    callCount++;
    return inner.upsertPlanItemsBatch(uid, vehicleId, items);
  }

  @override
  Future<void> saveFuelLogAtomic({
    required String uid,
    required String vehicleId,
    required FuelLog log,
    Vehicle? updatedVehicle,
    OdometerLog? newOdometerLog,
  }) {
    callCount++;
    return inner.saveFuelLogAtomic(
      uid: uid,
      vehicleId: vehicleId,
      log: log,
      updatedVehicle: updatedVehicle,
      newOdometerLog: newOdometerLog,
    );
  }

  @override
  Future<void> deleteFuelLog({
    required String uid,
    required String vehicleId,
    required String fuelLogId,
  }) {
    callCount++;
    return inner.deleteFuelLog(
      uid: uid,
      vehicleId: vehicleId,
      fuelLogId: fuelLogId,
    );
  }

  @override
  Future<void> upsertPartCatalogItem(
    String uid,
    String vehicleId,
    SparePartItem item,
  ) {
    callCount++;
    return inner.upsertPartCatalogItem(uid, vehicleId, item);
  }

  @override
  Future<void> deletePartCatalogItem(
    String uid,
    String vehicleId,
    String partId,
  ) {
    callCount++;
    return inner.deletePartCatalogItem(uid, vehicleId, partId);
  }

  @override
  Future<void> upsertCheckItem(
    String uid,
    String vehicleId,
    CheckItem item,
  ) {
    callCount++;
    return inner.upsertCheckItem(uid, vehicleId, item);
  }

  @override
  Future<void> deleteCheckItem(
    String uid,
    String vehicleId,
    String checkId,
  ) {
    callCount++;
    return inner.deleteCheckItem(uid, vehicleId, checkId);
  }

  @override
  Future<void> upsertWorkshop(
    String uid,
    String vehicleId,
    Workshop workshop,
  ) {
    callCount++;
    return inner.upsertWorkshop(uid, vehicleId, workshop);
  }

  @override
  Future<void> deleteWorkshop(
    String uid,
    String vehicleId,
    String workshopId,
  ) {
    callCount++;
    return inner.deleteWorkshop(uid, vehicleId, workshopId);
  }
}

class _FakeNotificationScheduler implements NotificationScheduler {
  _FakeNotificationScheduler({this.supported = false});

  final bool supported;
  int rescheduleCount = 0;
  int cancelCount = 0;

  @override
  bool get isSupportedOnPlatform => supported;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => supported;

  @override
  Future<void> rescheduleAll({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
  }) async {
    rescheduleCount++;
  }

  @override
  Future<void> cancelAll() async {
    cancelCount++;
  }
}

class _FakeExportPlatform implements FileExportPlatform {
  final List<({String filename, String content, String mimeType})> textFiles =
      <({String filename, String content, String mimeType})>[];
  final List<({String filename, Uint8List bytes})> pdfFiles =
      <({String filename, Uint8List bytes})>[];
  final List<({String filename, Uint8List bytes, String mimeType})> byteFiles =
      <({String filename, Uint8List bytes, String mimeType})>[];
  String? pickedJson;

  @override
  Future<void> shareOrDownloadText({
    required String filename,
    required String content,
    required String mimeType,
  }) async {
    textFiles.add((filename: filename, content: content, mimeType: mimeType));
  }

  @override
  Future<void> shareOrDownloadBytes({
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    byteFiles.add((filename: filename, bytes: bytes, mimeType: mimeType));
  }

  @override
  Future<void> shareOrPrintPdf({
    required String filename,
    required Uint8List pdfBytes,
  }) async {
    pdfFiles.add((filename: filename, bytes: pdfBytes));
  }

  @override
  Future<String?> pickJsonFileContent() async => pickedJson;
}

Future<void> _setSurfaceSize(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 6, 15, 15, 0);

  ({
    FakeAuthRepository auth,
    InMemoryGarageRepository rawCloud,
    _RecordingCloudRepo cloud,
    InMemoryGarageRepository preview,
    _FakeNotificationScheduler notifications,
    _FakeExportPlatform exports,
    GarageApp app,
  })
  buildHarness({bool notificationsSupported = false, Key? appKey}) {
    final FakeAuthRepository auth = FakeAuthRepository();
    final InMemoryGarageRepository rawCloud = InMemoryGarageRepository(
      clock: () => fixedNow,
    );
    final _RecordingCloudRepo cloud = _RecordingCloudRepo(rawCloud);
    final InMemoryGarageRepository preview = InMemoryGarageRepository.preview(
      clock: () => fixedNow,
    );
    final _FakeNotificationScheduler notifications = _FakeNotificationScheduler(
      supported: notificationsSupported,
    );
    final _FakeExportPlatform exports = _FakeExportPlatform();
    final GarageApp app = GarageApp(
      key: appKey,
      authRepository: auth,
      cloudRepository: cloud,
      previewRepository: preview,
      notificationScheduler: notifications,
      fileExportPlatform: exports,
      clock: () => fixedNow,
    );
    addTearDown(() async {
      await auth.dispose();
      await rawCloud.dispose();
      await preview.dispose();
    });
    return (
      auth: auth,
      rawCloud: rawCloud,
      cloud: cloud,
      preview: preview,
      notifications: notifications,
      exports: exports,
      app: app,
    );
  }

  testWidgets(
    'Journey 1: Preview Mode -> Sign-In -> Onboarding Wizard (TST-007 / 116k) -> Estado -> Sign-Out',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness(notificationsSupported: true);

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      expect(harness.cloud.callCount, 0);
      expect(find.byKey(const Key('preview_banner')), findsOneWidget);
      expect(find.text('116,000 km'), findsOneWidget);

      // Navigate across all 5 tabs in Preview Mode
      await _tapVisible(tester, find.byKey(const Key('nav_tab_fuel')));
      expect(find.text('Combustible GLP / Gasolina'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('nav_tab_history')));
      expect(find.text('Historial de mantenimientos'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('nav_tab_plan')));
      expect(find.text('Ciclo de vida y plan'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('nav_tab_costs')));
      expect(find.text('Costos y respaldo'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('nav_tab_status')));
      expect(harness.cloud.callCount, 0);

      // Sign in with Google -> new cloud user enters Onboarding Wizard
      await _tapVisible(tester, find.byKey(const Key('btn_google_signin')));
      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);

      // Step 1: Enter synthetic plate TST-007 and verify live MTC Octubre preview
      await tester.enterText(
        find.byKey(const Key('onboarding_input_plate')),
        'TST-007',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('onboarding_citv_preview')), findsOneWidget);
      expect(find.textContaining('Octubre'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));

      // Step 2: Baseline critical items (valve_clearance stays checked "No recuerdo")
      expect(
        find.byKey(const Key('onboarding_item_unknown_valve_clearance')),
        findsOneWidget,
      );
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));

      // Step 3: SOAT & CITV
      expect(
        find.byKey(const Key('onboarding_soat_expiry_btn')),
        findsOneWidget,
      );
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));

      // Step 4: Summary & Activate
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_finish')));

      expect(find.byKey(const Key('onboarding_wizard')), findsNothing);
      expect(find.byKey(const Key('preview_banner')), findsNothing);
      expect(find.textContaining('TST-007'), findsOneWidget);
      expect(find.byKey(const Key('milestone_120k_card')), findsOneWidget);
      expect(find.byKey(const Key('citv_window_card')), findsOneWidget);
      expect(harness.notifications.rescheduleCount, greaterThanOrEqualTo(1));

      // Sign-out cleanly returns to Preview Mode
      await _tapVisible(tester, find.byKey(const Key('btn_sign_out')));
      expect(find.byKey(const Key('preview_banner')), findsOneWidget);
      expect(harness.notifications.cancelCount, 1);
    },
  );

  testWidgets(
    'Journey 2: 1-tap Odometer modal (+500 chip & decreasing-km guard)',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness();

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('btn_update_odometer')));
      expect(find.byKey(const Key('odometer_modal')), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('odometer_chip_plus_500')));
      await _tapVisible(tester, find.byKey(const Key('odometer_btn_save')));

      expect(find.text('116,500 km'), findsOneWidget);

      // Reopen and enter decreasing reading -> Save disabled until confirmed
      await _tapVisible(tester, find.byKey(const Key('btn_update_odometer')));
      await tester.enterText(
        find.byKey(const Key('odometer_input_km')),
        '115000',
      );
      await tester.pumpAndSettle();

      final FilledButton disabledSave = tester.widget<FilledButton>(
        find.byKey(const Key('odometer_btn_save')),
      );
      expect(disabledSave.onPressed, isNull);

      await _tapVisible(
        tester,
        find.byKey(const Key('odometer_confirm_decrease_checkbox')),
      );
      final FilledButton enabledSave = tester.widget<FilledButton>(
        find.byKey(const Key('odometer_btn_save')),
      );
      expect(enabledSave.onPressed, isNotNull);

      await _tapVisible(tester, find.byKey(const Key('odometer_btn_save')));
      expect(find.text('115,000 km'), findsOneWidget);
    },
  );

  testWidgets(
    'Journey 3 & 4: Plan Marcar como realizado -> fractional parts S/ -> Historial search/filter/delete',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness();

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      // Switch to Plan tab and tap "Marcar como realizado" on lpg_filters
      await _tapVisible(tester, find.byKey(const Key('nav_tab_plan')));
      await _tapVisible(
        tester,
        find.byKey(const Key('plan_mark_done_lpg_filters')),
      );

      expect(find.byKey(const Key('record_form_sheet')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('record_input_workshop')),
        'Taller San Borja GLP',
      );
      await tester.enterText(
        find.byKey(const Key('record_input_labor')),
        '80',
      );

      await _tapVisible(tester, find.byKey(const Key('record_btn_add_part')));
      await tester.enterText(
        find.byKey(const Key('record_part_name_0')),
        'Aceite 5W-30',
      );
      await tester.enterText(
        find.byKey(const Key('record_part_qty_0')),
        '3.6',
      );
      await tester.enterText(
        find.byKey(const Key('record_part_unit_cost_0')),
        '45',
      );
      await tester.pumpAndSettle();

      // Live subtotal: 3.6 * 45 = S/ 162.00 + S/ 80.00 labor = S/ 242.00
      expect(find.text('S/ 162.00'), findsWidgets);
      expect(find.text('S/ 242.00'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('record_btn_save')));

      // Verify in Historial & search by workshop
      await _tapVisible(tester, find.byKey(const Key('nav_tab_history')));
      await tester.enterText(
        find.byKey(const Key('history_search_field')),
        'San Borja',
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.textContaining('Taller San Borja GLP'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Taller San Borja GLP'), findsOneWidget);
      expect(find.text('S/ 242.00'), findsOneWidget);

      // Delete the newly created record and confirm dialog
      await _tapVisible(tester, find.text('Eliminar').first);
      await _tapVisible(tester, find.text('Eliminar').last);

      expect(find.textContaining('Taller San Borja GLP'), findsNothing);
    },
  );

  testWidgets(
    'Journey 5: Plan customization, toggle active, and zero-interval validation guard',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness();

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('nav_tab_plan')));

      // Try creating a rule with empty intervals -> rejected inline
      await _tapVisible(tester, find.byKey(const Key('btn_add_plan_item')));
      await tester.enterText(
        find.byKey(const Key('plan_input_name')),
        'Regla inválida sin intervalos',
      );
      await _tapVisible(tester, find.byKey(const Key('plan_btn_save')));
      expect(find.byKey(const Key('plan_form_sheet')), findsOneWidget);

      // Provide valid intervalKm -> creates rule cleanly
      await tester.enterText(
        find.byKey(const Key('plan_input_interval_km')),
        '15000',
      );
      await _tapVisible(tester, find.byKey(const Key('plan_btn_save')));
      expect(find.byKey(const Key('plan_form_sheet')), findsNothing);

      // Edit spark_plugs_coils interval to 60000
      await _tapVisible(
        tester,
        find.byKey(const Key('plan_edit_spark_plugs_coils')),
      );
      await tester.enterText(
        find.byKey(const Key('plan_input_interval_km')),
        '60000',
      );
      await _tapVisible(tester, find.byKey(const Key('plan_btn_save')));
      expect(find.textContaining('60,000 km'), findsWidgets);

      // Toggle cabin_ac_filter inactive
      await _tapVisible(
        tester,
        find.byKey(const Key('plan_toggle_active_cabin_ac_filter')),
      );
      expect(find.text('Inactiva'), findsWidgets);
    },
  );

  testWidgets(
    'Journey 6: Costs & Backup exports, valid JSON restore, corrupt JSON rejection, and paste fallback',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness();

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('nav_tab_costs')));
      expect(find.text('S/ 492.00'), findsWidgets);

      // Trigger all 4 exports
      await _tapVisible(tester, find.byKey(const Key('btn_export_pdf')));
      await _tapVisible(tester, find.byKey(const Key('btn_export_ics')));
      await _tapVisible(tester, find.byKey(const Key('btn_export_csv')));
      await _tapVisible(tester, find.byKey(const Key('btn_export_json')));

      expect(harness.exports.pdfFiles, hasLength(1));
      expect(harness.exports.textFiles, hasLength(3));
      final String exportedJson = harness.exports.textFiles.last.content;

      // 1. Corrupt JSON via picker -> error dialog shown, data untouched
      harness.exports.pickedJson = '{"broken": true}';
      await _tapVisible(tester, find.byKey(const Key('btn_restore_json')));
      expect(
        find.byKey(const Key('restore_json_error_dialog')),
        findsOneWidget,
      );
      await _tapVisible(tester, find.text('Entendido'));

      // 2. Valid JSON via picker with distanceUnit 'mi' -> confirm dialog formats with 'mi' -> restores
      harness.exports.pickedJson = exportedJson
          .replaceFirst(
            '"currentOdometerKm": 116000',
            '"currentOdometerKm": 119200',
          )
          .replaceFirst('"distanceUnit": "km"', '"distanceUnit": "mi"');
      await _tapVisible(tester, find.byKey(const Key('btn_restore_json')));
      expect(
        find.byKey(const Key('restore_json_confirm_dialog')),
        findsOneWidget,
      );
      expect(find.textContaining('119,200 mi'), findsOneWidget);
      await _tapVisible(
        tester,
        find.byKey(const Key('restore_json_btn_confirm')),
      );

      await _tapVisible(tester, find.byKey(const Key('nav_tab_status')));
      expect(find.text('119,200 mi'), findsOneWidget);

      // 3. Android null-picker fallback -> opens paste JSON dialog cleanly
      await _tapVisible(tester, find.byKey(const Key('nav_tab_costs')));
      harness.exports.pickedJson = null;
      await _tapVisible(tester, find.byKey(const Key('btn_restore_json')));
      expect(
        find.byKey(const Key('restore_json_paste_dialog')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('restore_json_paste_input')),
        exportedJson,
      );
      await _tapVisible(tester, find.text('Validar respaldo'));
      expect(
        find.byKey(const Key('restore_json_confirm_dialog')),
        findsOneWidget,
      );
      await _tapVisible(
        tester,
        find.byKey(const Key('restore_json_btn_confirm')),
      );

      await _tapVisible(tester, find.byKey(const Key('nav_tab_status')));
      expect(find.text('116,000 km'), findsOneWidget);
    },
  );

  testWidgets(
    'Journey 7: Vehicle Profile (ABC-120 -> CITV Ene-Feb) & Preferences (Rojo Señal Light/Dark + Web notice)',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness(notificationsSupported: false);

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      // Verify exact Rojo Señal primary color tokens on MaterialApp themes
      final MaterialApp matApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(
        matApp.theme?.colorScheme.primary,
        const Color(AppConstants.rojoSenalLightHex),
      );
      expect(
        matApp.darkTheme?.colorScheme.primary,
        const Color(AppConstants.rojoSenalDarkHex),
      );
      expect(matApp.themeMode, ThemeMode.system);

      // Update vehicle plate to ABC-120 -> MTC window Enero y Febrero
      await _tapVisible(
        tester,
        find.byKey(const Key('btn_open_vehicle_profile')),
      );
      await tester.enterText(
        find.byKey(const Key('profile_input_plate')),
        'ABC-120',
      );
      await _tapVisible(tester, find.byKey(const Key('profile_btn_save')));
      expect(find.textContaining('Enero y Febrero'), findsOneWidget);

      // Open Preferences -> verify Web notification notice & switch to Dark theme
      await _tapVisible(tester, find.byKey(const Key('btn_open_preferences')));
      expect(
        find.byKey(const Key('prefs_web_notifications_notice')),
        findsOneWidget,
      );
      await _tapVisible(tester, find.text('Oscuro'));
      await _tapVisible(tester, find.byKey(const Key('prefs_btn_save')));

      final MaterialApp updatedMatApp = tester.widget<MaterialApp>(
        find.byType(MaterialApp),
      );
      expect(updatedMatApp.themeMode, ThemeMode.dark);
    },
  );

  testWidgets(
    'Journey 8: Responsive layout (360x800, 840x900, 1280x800 + textScaler 1.3), zero overflow, zero tech jargon',
    (WidgetTester tester) async {
      final List<({Size size, double scale, bool expectRail})> viewports =
          <({Size size, double scale, bool expectRail})>[
            (size: const Size(360, 800), scale: 1.0, expectRail: false),
            (size: const Size(360, 800), scale: 1.3, expectRail: false),
            (size: const Size(840, 900), scale: 1.0, expectRail: true),
            (size: const Size(1100, 900), scale: 1.0, expectRail: true),
            (size: const Size(1280, 800), scale: 1.3, expectRail: true),
          ];

      const List<({String key, String expectedHeading})> tabExpectations =
          <({String key, String expectedHeading})>[
            (key: 'nav_tab_status', expectedHeading: 'Odómetro actual'),
            (
              key: 'nav_tab_fuel',
              expectedHeading: 'Combustible GLP / Gasolina',
            ),
            (
              key: 'nav_tab_history',
              expectedHeading: 'Historial de mantenimientos',
            ),
            (key: 'nav_tab_plan', expectedHeading: 'Ciclo de vida y plan'),
            (key: 'nav_tab_costs', expectedHeading: 'Costos y respaldo'),
          ];

      const List<String> forbiddenJargon = <String>[
        'firestore',
        'firebase',
        'cloud run',
        'flutter',
        'dart',
      ];

      for (final viewport in viewports) {
        final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
        final void Function(FlutterErrorDetails)? oldHandler =
            FlutterError.onError;
        FlutterError.onError = (FlutterErrorDetails details) {
          errors.add(details);
        };

        try {
          await tester.binding.setSurfaceSize(viewport.size);
          final harness = buildHarness(
            appKey: ValueKey<String>('${viewport.size}_${viewport.scale}'),
          );

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: viewport.size,
                textScaler: TextScaler.linear(viewport.scale),
              ),
              child: harness.app,
            ),
          );
          await tester.pumpAndSettle();

          if (viewport.expectRail) {
            expect(find.byType(NavigationRail), findsOneWidget);
            expect(find.byType(NavigationBar), findsNothing);
          } else {
            expect(find.byType(NavigationBar), findsOneWidget);
            expect(find.byType(NavigationRail), findsNothing);
          }

          // Verify primary CTA touch target >= 48dp
          final Size odoBtnSize = tester.getSize(
            find.byKey(const Key('btn_update_odometer')),
          );
          expect(odoBtnSize.height, greaterThanOrEqualTo(48));
          expect(odoBtnSize.width, greaterThanOrEqualTo(48));

          // Verify tabular figures applied on primary odometer readout
          final Text odoText = tester.widget<Text>(find.text('116,000 km'));
          expect(
            odoText.style?.fontFeatures,
            contains(const FontFeature.tabularFigures()),
          );

          // Walk all 5 tabs and verify expected active tab heading + zero overflow
          for (final tab in tabExpectations) {
            await tester.tap(find.byKey(Key(tab.key)));
            await tester.pumpAndSettle();

            expect(
              find.text(tab.expectedHeading),
              findsOneWidget,
              reason:
                  'Expected "${tab.expectedHeading}" after tapping ${tab.key} at ${viewport.size}',
            );

            final String visibleText = tester
                .widgetList<Text>(find.byType(Text))
                .map((Text t) => t.data ?? '')
                .join(' ')
                .toLowerCase();

            for (final String term in forbiddenJargon) {
              expect(
                visibleText.contains(term),
                isFalse,
                reason:
                    'Forbidden tech jargon "$term" found on ${tab.key} at ${viewport.size}',
              );
            }
          }

          expect(
            errors,
            isEmpty,
            reason:
                'Unexpected FlutterError(s) at ${viewport.size} scale ${viewport.scale}: $errors',
          );
        } finally {
          FlutterError.onError = oldHandler;
          await tester.binding.setSurfaceSize(null);
        }
      }
    },
  );

  testWidgets(
    'Journey 9: PlanItemFormSheet & RecordFormSheet showDatePicker clamping, months=0 guard & live expiry refresh',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final FakeAuthRepository auth = FakeAuthRepository();
      final InMemoryGarageRepository cloud = InMemoryGarageRepository(
        clock: () => fixedNow,
      );
      final InMemoryGarageRepository preview = InMemoryGarageRepository.preview(
        clock: () => fixedNow,
      );
      final _FakeNotificationScheduler notifications =
          _FakeNotificationScheduler();
      final _FakeExportPlatform exports = _FakeExportPlatform();
      final AppController controller = AppController(
        authRepository: auth,
        cloudRepository: cloud,
        previewRepository: preview,
        notificationScheduler: notifications,
        fileExportPlatform: exports,
        clock: () => fixedNow,
      );
      addTearDown(() async {
        controller.dispose();
        await auth.dispose();
        await cloud.dispose();
        await preview.dispose();
      });

      // Wait for Preview Mode snapshot
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );

      // 1. Lapsed legal rule (lastDoneDate in 2020 -> expiry 2021 < firstDate 2024)
      final MaintenancePlanItem lapsedSoat = MaintenancePlanItem(
        id: 'soat',
        templateKey: 'soat',
        name: 'SOAT',
        category: MaintenanceCategory.legal,
        actionType: MaintenanceActionType.legal,
        intervalMonths: 12,
        criticality: Criticality.high,
        lastDoneDate: DateTime.utc(2020, 1, 15),
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es', 'PE'),
          supportedLocales: const <Locale>[Locale('es', 'PE'), Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: PlanItemFormSheet(
              controller: controller,
              existingItem: lapsedSoat,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vence: 15/01/2021'), findsOneWidget);

      Future<void> tapDatePickerButton({required bool confirm}) async {
        expect(find.byType(DatePickerDialog), findsOneWidget);
        final MaterialLocalizations l10n = MaterialLocalizations.of(
          tester.element(find.byType(DatePickerDialog)),
        );
        final String label = confirm
            ? l10n.okButtonLabel
            : l10n.cancelButtonLabel;
        await _tapVisible(
          tester,
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text(label),
          ),
        );
      }

      // Opening expiry picker for lapsed 2021 date must clamp cleanly (zero AssertionError).
      await _tapVisible(tester, find.byKey(const Key('plan_btn_expiry_date')));
      await tapDatePickerButton(confirm: false);

      // 2. Setting intervalMonths = 240 refreshes derived expiry live (2040 > lastDate 2036)
      // and opening expiry picker clamps cleanly!
      await tester.enterText(
        find.byKey(const Key('plan_input_interval_months')),
        '240',
      );
      await tester.pumpAndSettle();
      expect(find.text('Vence: 15/01/2040'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('plan_btn_expiry_date')));
      await tapDatePickerButton(confirm: false);

      // 3. Setting intervalMonths = '0' falls back to 12 months on expiry pick
      await tester.enterText(
        find.byKey(const Key('plan_input_interval_months')),
        '0',
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('plan_btn_expiry_date')));
      await tapDatePickerButton(confirm: true);
      // With months == '0' guarded to 12, lastDoneDate must be 12 months before picked expiry
      // (picked was clamped to 2024-01-01 -> lastDoneDate = 2023-01-01, NOT 2024-01-01!)
      expect(find.text('Última fecha: 01/01/2023'), findsOneWidget);

      // Also verify _pickExpiryDate (+3y) -> _pickLastDoneDate round-trip clamping:
      final MaintenancePlanItem futureLegal = lapsedSoat.copyWith(
        intervalMonths: 12,
        lastDoneDate: DateTime.utc(2028, 6, 15), // > now.year + 1 (2027)
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es', 'PE'),
          supportedLocales: const <Locale>[Locale('es', 'PE'), Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: PlanItemFormSheet(
              key: const Key('plan_form_sheet_future'),
              controller: controller,
              existingItem: futureLegal,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tapVisible(
        tester,
        find.byKey(const Key('plan_btn_last_done_date')),
      );
      await tapDatePickerButton(confirm: false);

      // 4. RecordFormSheet editing a valid now + 1 day record opens showDatePicker cleanly
      final MaintenanceRecord tomorrowRecord = MaintenanceRecord.create(
        id: 'rec_tomorrow',
        date: addCalendarDays(normalizeCalendarDate(fixedNow, utc: true), 1),
        odometerKm: 116000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Servicio nocturno Lima',
        laborCost: 50,
        parts: const <MaintenancePart>[],
        createdAt: fixedNow,
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es', 'PE'),
          supportedLocales: const <Locale>[Locale('es', 'PE'), Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: RecordFormSheet(
              controller: controller,
              existingRecord: tomorrowRecord,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('record_date_btn')));
      await tapDatePickerButton(confirm: false);
    },
  );

  testWidgets(
    'Journey 10: Initial cloud error shows ErrorBanner + Reintentar (NOT Onboarding), and onboarding completion resets tab to Estado',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));

      // Part A: Initial cloud stream error surfaces retry UI instead of onboarding
      final harnessA = buildHarness(appKey: const ValueKey<String>('retry'));
      const String uid = 'demo-user-1';
      final GarageSnapshot seeded = KiaRio2012GlpTemplate.createPreviewSeed(
        now: fixedNow,
      );
      await tester.runAsync(
        () => harnessA.rawCloud.initializeVehicleWorkspace(
          uid: uid,
          preferences: seeded.preferences.copyWith(uid: uid),
          vehicle: seeded.vehicle!,
          planItems: seeded.planItems,
          initialOdometerLog: seeded.odometerLogs.last,
        ),
      );
      harnessA.cloud.watchOverride = (String targetUid, int attempt) {
        if (attempt == 1) {
          return Stream<GarageSnapshot>.error(Exception('network timeout'));
        }
        return harnessA.rawCloud.watchWorkspace(targetUid);
      };

      await tester.pumpWidget(harnessA.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('btn_google_signin')));

      expect(find.byKey(const Key('onboarding_wizard')), findsNothing);
      expect(find.byKey(const Key('error_banner')), findsOneWidget);
      expect(
        find.byKey(const Key('workspace_load_error_view')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('btn_retry_workspace')), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('btn_retry_workspace')));

      expect(find.byKey(const Key('workspace_load_error_view')), findsNothing);
      expect(find.byKey(const Key('onboarding_wizard')), findsNothing);
      expect(find.text('116,000 km'), findsOneWidget);

      // Part B: Entering onboarding from non-zero tab (Costos) resets to Tab 0 (Estado)
      final harnessB = buildHarness(appKey: const ValueKey<String>('tabreset'));
      await tester.pumpWidget(harnessB.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('nav_tab_costs')));
      expect(find.text('Costos y respaldo'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('btn_google_signin')));
      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
      // Step 2: Uncheck "No recuerdo" on engine_oil without filling km or date ->
      // Step 4 must still report "0 servicios" con línea base inicial.
      await _tapVisible(
        tester,
        find.byKey(const Key('onboarding_item_unknown_engine_oil')),
      );
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
      expect(find.text('0 servicios'), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_finish')));

      expect(find.byKey(const Key('onboarding_wizard')), findsNothing);
      expect(find.text('Odómetro actual'), findsOneWidget);
      expect(find.byKey(const Key('milestone_120k_card')), findsOneWidget);
      // With 7 unverified critical items, Milestone120kCard displays "+3 más en la pestaña Plan"
      expect(find.textContaining('más en la pestaña Plan'), findsWidgets);
    },
  );

  testWidgets(
    'Journey 11: Extreme max-length strings, empty workspace & ALL 5 modals + Onboarding at 360x800 @ 1.3x with ZERO RenderFlex overflow',
    (WidgetTester tester) async {
      final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
      final void Function(FlutterErrorDetails)? oldHandler =
          FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        errors.add(details);
      };

      try {
        await tester.binding.setSurfaceSize(const Size(360, 800));

        // Build extreme max-length workspace (120-char item name, 140-char record title,
        // 120-char workshop, 600-char specNote, 2000-char notes, 1,999,999 km, S/ 999,999.99)
        final String maxPlanName =
            'Cambio completo de sistema de lubricación sintética y verificación integral de componentes críticos de motor ${'X' * 30}';
        final String maxRecordTitle =
            'Mantenimiento mayor preventivo integral de motor Gamma 1.4 GLP con calibración completa de válvulas y transmisión automática ${'A' * 30}';
        final String maxWorkshop =
            'Centro de Servicio Automotriz Especializado Multimarca Lima Metropolitana Sucursal Principal San Borja ${'W' * 30}';
        final String maxSpecNote =
            'Especificación técnica extendida de laboratorio y fábrica para servicio mayor. ' *
            10;
        final String maxNotes =
            'Observaciones detalladas del mecánico en taller con mediciones exactas de holgura y presión. ' *
            25;

        final Vehicle extremeVehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: fixedNow,
          currentOdometerKm: 1999999,
          baselineCompleted: true,
        ).copyWith(plate: 'TST-007');
        final UserPreferences extremePrefs = UserPreferences.defaults(
          uid: AppConstants.previewUserUid,
          now: fixedNow,
          onboardingCompleted: true,
        );
        final List<MaintenancePlanItem> extremePlan = <MaintenancePlanItem>[
          for (int i = 0; i < 6; i++)
            MaintenancePlanItem(
              id: 'extreme_$i',
              name: i == 0 ? maxPlanName.substring(0, 120) : 'Crítico #$i',
              category: MaintenanceCategory.engine,
              actionType: MaintenanceActionType.replace,
              intervalKm: 10000,
              intervalMonths: 12,
              specNote: maxSpecNote.substring(0, 600),
              criticality: Criticality.high,
              lastDoneKm: i == 0 ? 1980000 : null,
              lastDoneDate: i == 0 ? DateTime.utc(2025, 1, 1) : null,
              sortOrder: i,
              createdAt: fixedNow,
              updatedAt: fixedNow,
            ),
          MaintenancePlanItem(
            id: 'soat',
            templateKey: 'soat',
            name: 'SOAT',
            category: MaintenanceCategory.legal,
            actionType: MaintenanceActionType.legal,
            intervalMonths: 12,
            criticality: Criticality.high,
            lastDoneDate: DateTime.utc(2025, 7, 1),
            sortOrder: 10,
            createdAt: fixedNow,
            updatedAt: fixedNow,
          ),
          MaintenancePlanItem(
            id: 'citv',
            templateKey: 'citv',
            name: 'Revisión Técnica CITV',
            category: MaintenanceCategory.legal,
            actionType: MaintenanceActionType.legal,
            intervalMonths: 12,
            criticality: Criticality.high,
            lastDoneDate: DateTime.utc(2025, 7, 1),
            sortOrder: 11,
            createdAt: fixedNow,
            updatedAt: fixedNow,
          ),
        ];
        final MaintenanceRecord extremeRecord = MaintenanceRecord.create(
          id: 'rec_extreme',
          date: DateTime.utc(2026, 6, 1),
          odometerKm: 1999999,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          title: maxRecordTitle.substring(0, 140),
          workshop: maxWorkshop.substring(0, 120),
          laborCost: 499999.99,
          parts: <MaintenancePart>[
            MaintenancePart.create(
              name: 'Kit completo de distribución, filtros y empaquetaduras OEM',
              brand: 'Kia Genuine',
              partNumber: 'OEM-99999',
              quantity: 1.0,
              unitCost: 500000.00,
            ),
          ],
          linkedPlanItemIds: const <String>['extreme_0'],
          notes: maxNotes.substring(0, 2000),
          createdAt: fixedNow,
        );

        final FakeAuthRepository auth = FakeAuthRepository();
        final InMemoryGarageRepository cloud = InMemoryGarageRepository(
          clock: () => fixedNow,
        );
        final InMemoryGarageRepository extremePreview =
            InMemoryGarageRepository(
              initialWorkspaces: <String, GarageSnapshot>{
                AppConstants.previewUserUid: GarageSnapshot(
                  preferences: extremePrefs,
                  vehicle: extremeVehicle,
                  planItems: extremePlan,
                  records: <MaintenanceRecord>[extremeRecord],
                  odometerLogs: <OdometerLog>[
                    OdometerLog(
                      id: 'odo_1',
                      date: DateTime.utc(2026, 5, 1),
                      odometerKm: 1995000,
                      source: OdometerLogSource.manual,
                      createdAt: fixedNow,
                    ),
                    OdometerLog(
                      id: 'odo_2',
                      date: DateTime.utc(2026, 6, 1),
                      odometerKm: 1999999,
                      source: OdometerLogSource.manual,
                      createdAt: fixedNow,
                    ),
                  ],
                ),
              },
              clock: () => fixedNow,
            );
        final _FakeNotificationScheduler notifications =
            _FakeNotificationScheduler();
        final _FakeExportPlatform exports = _FakeExportPlatform();
        addTearDown(() async {
          await auth.dispose();
          await cloud.dispose();
          await extremePreview.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.3),
            ),
            child: GarageApp(
              key: const ValueKey<String>('extreme_360_1_3'),
              authRepository: auth,
              cloudRepository: cloud,
              previewRepository: extremePreview,
              notificationScheduler: notifications,
              fileExportPlatform: exports,
              clock: () => fixedNow,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Walk all 4 tabs with extreme strings & 1,999,999 km / S/ 999,999.99
        for (final String tabKey in const <String>[
          'nav_tab_status',
          'nav_tab_history',
          'nav_tab_plan',
          'nav_tab_costs',
        ]) {
          await tester.tap(find.byKey(Key(tabKey)));
          await tester.pumpAndSettle();
        }

        // Open ALL 5 modals at 360x800 @ 1.3x!
        await tester.tap(find.byKey(const Key('nav_tab_status')));
        await tester.pumpAndSettle();

        // 1. OdometerQuickModal
        await _tapVisible(tester, find.byKey(const Key('btn_update_odometer')));
        expect(find.byKey(const Key('odometer_modal')), findsOneWidget);
        await _tapVisible(tester, find.text('Cancelar'));

        // 2. RecordFormSheet (with added part row)
        await _tapVisible(tester, find.byKey(const Key('btn_add_record')));
        expect(find.byKey(const Key('record_form_sheet')), findsOneWidget);
        await _tapVisible(tester, find.byKey(const Key('record_btn_add_part')));
        expect(find.byKey(const Key('record_part_name_0')), findsOneWidget);
        await _tapVisible(tester, find.text('Cancelar'));

        // 3. PlanItemFormSheet
        await tester.tap(find.byKey(const Key('nav_tab_plan')));
        await tester.pumpAndSettle();
        await _tapVisible(tester, find.byKey(const Key('btn_add_plan_item')));
        expect(find.byKey(const Key('plan_form_sheet')), findsOneWidget);
        await _tapVisible(tester, find.text('Cancelar'));

        // 4. VehicleProfileSheet
        await _tapVisible(
          tester,
          find.byKey(const Key('btn_open_vehicle_profile')),
        );
        expect(find.byKey(const Key('vehicle_profile_sheet')), findsOneWidget);
        await _tapVisible(tester, find.text('Cancelar'));

        // 5. PreferencesSheet
        await _tapVisible(
          tester,
          find.byKey(const Key('btn_open_preferences')),
        );
        expect(find.byKey(const Key('preferences_sheet')), findsOneWidget);
        await _tapVisible(tester, find.text('Cancelar'));

        // 6. All 4 steps of OnboardingWizardScreen at 360x800 @ 1.3x + empty 0-record/0-log workspace
        await _tapVisible(tester, find.byKey(const Key('btn_google_signin')));
        expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);
        await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
        await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
        await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
        await _tapVisible(
          tester,
          find.byKey(const Key('onboarding_btn_finish')),
        );

        // Now authenticated with 0 records across all 4 tabs
        for (final String tabKey in const <String>[
          'nav_tab_status',
          'nav_tab_history',
          'nav_tab_plan',
          'nav_tab_costs',
        ]) {
          await tester.tap(find.byKey(Key(tabKey)));
          await tester.pumpAndSettle();
        }

        expect(
          errors,
          isEmpty,
          reason: 'Unexpected overflow/FlutterError at 360x800 @ 1.3x: $errors',
        );
      } finally {
        FlutterError.onError = oldHandler;
        await tester.binding.setSurfaceSize(null);
      }
    },
  );

  testWidgets(
    'Journey 12: Async completeOnboarding stays mounted (zero flash), preserves Steps 1-4 inputs & shows error on failure, surfaces signOut error, and succeeds on retry',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness(
        notificationsSupported: true,
        appKey: const ValueKey<String>('async_onboarding_retry'),
      );

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      // Sign in as new user -> enters OnboardingWizardScreen
      await _tapVisible(tester, find.byKey(const Key('btn_google_signin')));
      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);

      // Step 1: Enter custom odometer & plate
      await tester.enterText(
        find.byKey(const Key('onboarding_input_odometer')),
        '116250',
      );
      await tester.enterText(
        find.byKey(const Key('onboarding_input_plate')),
        'TST-007',
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));

      // Step 2: Configure engine_oil baseline
      await _tapVisible(
        tester,
        find.byKey(const Key('onboarding_item_unknown_engine_oil')),
      );
      await tester.enterText(
        find.byKey(const Key('onboarding_item_km_engine_oil')),
        '111000',
      );
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));

      // Step 3 -> Step 4
      await _tapVisible(tester, find.byKey(const Key('onboarding_btn_next')));
      expect(find.textContaining('Paso 4 de 4'), findsOneWidget);
      expect(find.text('116,250 km'), findsOneWidget);
      expect(find.text('TST-007'), findsOneWidget);
      expect(find.text('1 servicios'), findsOneWidget);

      // Gate first submit so it stays in-flight and then fails once
      final Completer<void> firstAttemptGate = Completer<void>();
      harness.cloud.nextInitGate = firstAttemptGate;
      harness.cloud.nextInitError = Exception('network write timeout');

      final Finder finishBtn = find.byKey(const Key('onboarding_btn_finish'));
      await tester.ensureVisible(finishBtn);
      await tester.pumpAndSettle();
      await tester.tap(finishBtn);
      // Pump several frames while write is in-flight
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Wizard MUST stay mounted (zero 'Sin vehículo configurado.' flash!)
      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);
      expect(find.text('Sin vehículo configurado.'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Trigger failure on first attempt
      firstAttemptGate.complete();
      await tester.pumpAndSettle();

      // Wizard MUST remain on Step 4 with all inputs preserved & Spanish error surfaced
      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);
      expect(find.textContaining('Paso 4 de 4'), findsOneWidget);
      expect(find.text('116,250 km'), findsOneWidget);
      expect(find.text('TST-007'), findsOneWidget);
      expect(find.text('1 servicios'), findsOneWidget);
      expect(find.byKey(const Key('onboarding_error_banner')), findsOneWidget);
      expect(
        find.text('No se pudo activar tu plan inicial de mantenimiento.'),
        findsOneWidget,
      );

      // Bonus: Failed signOut() directly after failed onboarding surfaces sign-out error cleanly
      harness.auth.setNextSignOutError(Exception('signOut transient failure'));
      await _tapVisible(tester, find.byKey(const Key('btn_sign_out')));
      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);
      expect(find.byKey(const Key('onboarding_error_banner')), findsOneWidget);
      expect(
        find.text('No se pudo cerrar sesión en este momento.'),
        findsOneWidget,
      );

      // Retry submit with second async Completer that succeeds
      final Completer<void> retryGate = Completer<void>();
      harness.cloud.nextInitGate = retryGate;
      await tester.ensureVisible(finishBtn);
      await tester.pumpAndSettle();
      await tester.tap(finishBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('onboarding_wizard')), findsOneWidget);
      expect(find.text('Sin vehículo configurado.'), findsNothing);

      retryGate.complete();
      await tester.pumpAndSettle();

      // Cleanly transitions to Tab 0 (Estado) with preserved values
      expect(find.byKey(const Key('onboarding_wizard')), findsNothing);
      expect(find.text('Odómetro actual'), findsOneWidget);
      expect(find.text('116,250 km'), findsOneWidget);
      expect(find.textContaining('TST-007'), findsOneWidget);
    },
  );

  testWidgets(
    'Journey 13: PlanItemFormSheet handles 3300000 and 4000000 in interval_months with zero ArgumentError crash',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final FakeAuthRepository auth = FakeAuthRepository();
      final InMemoryGarageRepository cloud = InMemoryGarageRepository(
        clock: () => fixedNow,
      );
      final InMemoryGarageRepository preview = InMemoryGarageRepository.preview(
        clock: () => fixedNow,
      );
      final AppController controller = AppController(
        authRepository: auth,
        cloudRepository: cloud,
        previewRepository: preview,
        notificationScheduler: _FakeNotificationScheduler(),
        fileExportPlatform: _FakeExportPlatform(),
        clock: () => fixedNow,
      );
      addTearDown(() async {
        controller.dispose();
        await auth.dispose();
        await cloud.dispose();
        await preview.dispose();
      });

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );

      final MaintenancePlanItem legalItem = MaintenancePlanItem(
        id: 'soat',
        templateKey: 'soat',
        name: 'SOAT',
        category: MaintenanceCategory.legal,
        actionType: MaintenanceActionType.legal,
        intervalMonths: 12,
        criticality: Criticality.high,
        lastDoneDate: DateTime.utc(2026, 1, 1),
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('es', 'PE'),
          supportedLocales: const <Locale>[Locale('es', 'PE'), Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: PlanItemFormSheet(
              controller: controller,
              existingItem: legalItem,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> dismissDatePicker() async {
        expect(find.byType(DatePickerDialog), findsOneWidget);
        final MaterialLocalizations l10n = MaterialLocalizations.of(
          tester.element(find.byType(DatePickerDialog)),
        );
        await _tapVisible(
          tester,
          find.descendant(
            of: find.byType(DatePickerDialog),
            matching: find.text(l10n.cancelButtonLabel),
          ),
        );
      }

      // 1. Entering '3300000' must NOT throw ArgumentError in build() or _pickExpiryDate()
      await tester.enterText(
        find.byKey(const Key('plan_input_interval_months')),
        '3300000',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Ingresar fecha de vencimiento'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('plan_btn_expiry_date')));
      await dismissDatePicker();

      // 2. Entering '4000000' must NOT overflow DateTime or show corrupt negative year
      await tester.enterText(
        find.byKey(const Key('plan_input_interval_months')),
        '4000000',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Ingresar fecha de vencimiento'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('plan_btn_expiry_date')));
      await dismissDatePicker();

      // 3. Saving still runs domain validation cleanly without crashing
      await _tapVisible(tester, find.byKey(const Key('plan_btn_save')));
      expect(find.byKey(const Key('plan_form_sheet')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Journey 14: 360x800 @ 1.3x legal-max S/ 1,004,226.24, S/ 1,000,000 part subtotal & S/ 12,000,000+ cumulative render with ZERO RenderFlex overflow across History, RecordFormSheet & Costs',
    (WidgetTester tester) async {
      final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
      final void Function(FlutterErrorDetails)? oldHandler =
          FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        errors.add(details);
      };

      try {
        await tester.binding.setSurfaceSize(const Size(360, 800));

        final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
          now: fixedNow,
          currentOdometerKm: 120000,
          baselineCompleted: true,
        );
        final UserPreferences prefs = UserPreferences.defaults(
          uid: AppConstants.previewUserUid,
          now: fixedNow,
          onboardingCompleted: true,
        );
        final List<MaintenancePlanItem> plan =
            KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);

        // 6 legal-max records of S/ 2,000,000.00 each (S/ 12,000,000.00 cumulative)
        // + 1 legal-bound record of S/ 1,004,226.24 (labor 999,999.99 + parts)
        final List<MaintenanceRecord> maxCurrencyRecords = <MaintenanceRecord>[
          MaintenanceRecord.create(
            id: 'rec_max_million_plus',
            date: DateTime.utc(2026, 6, 10),
            odometerKm: 120000,
            type: MaintenanceRecordType.preventive,
            category: MaintenanceCategory.engine,
            title:
                'Reparación mayor integral de motor Gamma 1.4 GLP y sistema completo',
            workshop: 'Taller Especializado Lima Metropolitana',
            laborCost: 999999.99,
            parts: <MaintenancePart>[
              MaintenancePart.create(
                name: 'Kit completo de empaques y válvulas',
                brand: 'Kia OEM',
                quantity: 1.0,
                unitCost: 4226.25,
              ),
            ],
            createdAt: fixedNow,
          ),
          for (int i = 0; i < 6; i++)
            MaintenanceRecord.create(
              id: 'rec_max_2m_$i',
              date: DateTime.utc(2026, 6, 9 - i),
              odometerKm: 119000 - (i * 100),
              type: MaintenanceRecordType.preventive,
              category: MaintenanceCategory.engine,
              title: 'Servicio máximo legal #$i',
              workshop: 'Taller Central',
              laborCost: 1000000.0,
              parts: <MaintenancePart>[
                MaintenancePart.create(
                  name: 'Conjunto mayor completo #$i',
                  quantity: 1000.0,
                  unitCost: 1000.0,
                ),
              ],
              createdAt: fixedNow,
            ),
        ];

        final FakeAuthRepository auth = FakeAuthRepository();
        final InMemoryGarageRepository cloud = InMemoryGarageRepository(
          clock: () => fixedNow,
        );
        final InMemoryGarageRepository preview = InMemoryGarageRepository(
          initialWorkspaces: <String, GarageSnapshot>{
            AppConstants.previewUserUid: GarageSnapshot(
              preferences: prefs,
              vehicle: vehicle,
              planItems: plan,
              records: maxCurrencyRecords,
              odometerLogs: <OdometerLog>[
                OdometerLog(
                  id: 'odo_1',
                  date: DateTime.utc(2026, 5, 1),
                  odometerKm: 116000,
                  source: OdometerLogSource.manual,
                  createdAt: fixedNow,
                ),
                OdometerLog(
                  id: 'odo_2',
                  date: DateTime.utc(2026, 6, 10),
                  odometerKm: 120000,
                  source: OdometerLogSource.manual,
                  createdAt: fixedNow,
                ),
              ],
            ),
          },
          clock: () => fixedNow,
        );
        addTearDown(() async {
          await auth.dispose();
          await cloud.dispose();
          await preview.dispose();
        });

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.3),
            ),
            child: GarageApp(
              key: const ValueKey<String>('max_currency_360_1_3'),
              authRepository: auth,
              cloudRepository: cloud,
              previewRepository: preview,
              notificationScheduler: _FakeNotificationScheduler(),
              fileExportPlatform: _FakeExportPlatform(),
              clock: () => fixedNow,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. HistoryScreen: verify S/ 1,004,226.24 and S/ 2,000,000.00 cards render cleanly
        await tester.tap(find.byKey(const Key('nav_tab_history')));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const Key('history_record_card_rec_max_million_plus')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('S/ 1,004,226.24'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('history_record_card_rec_max_2m_0')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('S/ 2,000,000.00'), findsWidgets);
        expect(find.text('S/ 1,000,000.00'), findsWidgets);

        // 2. Open RecordFormSheet editing S/ 2,000,000.00 record (part subtotal S/ 1,000,000.00)
        final Finder edit2mBtn = find.descendant(
          of: find.byKey(const Key('history_record_card_rec_max_2m_0')),
          matching: find.text('Editar'),
        );
        await _tapVisible(tester, edit2mBtn);
        expect(find.byKey(const Key('record_form_sheet')), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('record_part_name_0')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Total del servicio'));
        await tester.pumpAndSettle();
        expect(find.text('S/ 2,000,000.00'), findsWidgets);
        await _tapVisible(tester, find.text('Cancelar'));

        // 3. CostsBackupScreen: S/ 13,004,226.24 cumulative across Preventivo, Gasto anual & Gasto mensual
        await tester.tap(find.byKey(const Key('nav_tab_costs')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Gasto anual en servicios'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text('Gasto mensual reciente en servicios'),
        );
        await tester.pumpAndSettle();
        expect(find.text('S/ 13,004,226.24'), findsWidgets);

        expect(
          errors,
          isEmpty,
          reason:
              'Unexpected RenderFlex overflow / FlutterError on large S/ amounts at 360x800 @ 1.3x: $errors',
        );
      } finally {
        FlutterError.onError = oldHandler;
        await tester.binding.setSurfaceSize(null);
      }
    },
  );

  testWidgets(
    'Journey 15: Fuel logging & 42 L 80% GLP overfill alert',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness();

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('nav_tab_fuel')));
      expect(find.text('Combustible GLP / Gasolina'), findsOneWidget);

      await _tapVisible(tester, find.byKey(const Key('fab_add_fuel')));
      expect(find.byKey(const Key('fuel_form_sheet')), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('fuel_input_odometer')),
        '116300',
      );
      await tester.enterText(
        find.byKey(const Key('fuel_input_cost')),
        '65.00',
      );
      await tester.enterText(
        find.byKey(const Key('fuel_input_volume')),
        '9.5',
      );
      await tester.enterText(
        find.byKey(const Key('fuel_input_station')),
        'Grifo Surquillo Demo',
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('fuel_overfill_warning')), findsOneWidget);
      await _tapVisible(tester, find.byKey(const Key('fuel_btn_save')));

      expect(find.byKey(const Key('fuel_form_sheet')), findsNothing);
      expect(find.byKey(const Key('fuel_overfill_alert_card')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('Grifo Surquillo Demo'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Grifo Surquillo Demo'), findsOneWidget);
    },
  );

  testWidgets(
    'Journey 16: Quick tools grid, 120k parts filter, odometer history & zero overflow at 360x800 @ 1.3x',
    (WidgetTester tester) async {
      final List<FlutterErrorDetails> errors = <FlutterErrorDetails>[];
      final void Function(FlutterErrorDetails)? oldHandler =
          FlutterError.onError;
      FlutterError.onError = (FlutterErrorDetails details) {
        errors.add(details);
      };

      try {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        final harness = buildHarness();

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.3),
            ),
            child: harness.app,
          ),
        );
        await tester.pumpAndSettle();

        // Parts catalog + 120k list filter
        await _tapVisible(tester, find.byKey(const Key('btn_tool_parts')));
        expect(find.byKey(const Key('parts_filter_120k')), findsOneWidget);
        await _tapVisible(tester, find.byKey(const Key('parts_filter_120k')));
        await _tapVisible(tester, find.byType(BackButton).first);

        // Vault screen
        await _tapVisible(tester, find.byKey(const Key('btn_tool_vault')));
        await tester.scrollUntilVisible(
          find.byKey(const Key('vault_btn_save')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('vault_btn_save')), findsOneWidget);
        await _tapVisible(tester, find.byType(BackButton).first);

        // Check items ("Por revisar")
        await _tapVisible(tester, find.byKey(const Key('btn_tool_checks')));
        expect(find.byKey(const Key('fab_add_check_item')), findsOneWidget);
        await _tapVisible(tester, find.byType(BackButton).first);

        // Workshops directory
        await _tapVisible(tester, find.byKey(const Key('btn_tool_workshops')));
        expect(find.byKey(const Key('fab_add_workshop')), findsOneWidget);
        await _tapVisible(tester, find.byType(BackButton).first);

        // Odometer history sheet
        await _tapVisible(
          tester,
          find.byKey(const Key('btn_edit_odometer_history')),
        );
        expect(find.byKey(const Key('odometer_history_sheet')), findsOneWidget);
        Navigator.of(
          tester.element(find.byKey(const Key('odometer_history_sheet'))),
        ).pop();
        await tester.pumpAndSettle();

        expect(
          errors,
          isEmpty,
          reason:
              'Unexpected FlutterError(s) across Phase 2 tool screens at 360x800 @ 1.3x: $errors',
        );
      } finally {
        FlutterError.onError = oldHandler;
        await tester.binding.setSurfaceSize(null);
      }
    },
  );

  testWidgets(
    'Journey 17: Costs TCO card, PDF receipt photo switch & Fuel CSV export',
    (WidgetTester tester) async {
      await _setSurfaceSize(tester, const Size(412, 915));
      final harness = buildHarness();

      await tester.pumpWidget(harness.app);
      await tester.pumpAndSettle();

      await _tapVisible(tester, find.byKey(const Key('nav_tab_costs')));
      expect(find.byKey(const Key('costs_tco_card')), findsOneWidget);
      expect(
        find.byKey(const Key('costs_switch_include_receipt_photos')),
        findsOneWidget,
      );

      await _tapVisible(tester, find.byKey(const Key('btn_export_fuel_csv')));
      expect(
        harness.exports.textFiles.any(
          (f) => f.filename.contains('tanqueadas') && f.filename.endsWith('.csv'),
        ),
        isTrue,
      );
    },
  );
}
