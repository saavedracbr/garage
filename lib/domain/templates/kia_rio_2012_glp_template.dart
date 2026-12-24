import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/enums.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_part.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';
import 'package:garage/domain/repositories/garage_repository.dart';

/// Preloaded editable maintenance lifecycle template and zero-PII Preview Mode
/// seed for the **Kia Rio Hatchback UB 2012 (1.4L Gamma G4FA AT Bi-combustible GLP, Lima, Perú)**.
///
/// PRIVACY: NEVER contains real license plates, VINs, engine serial numbers,
/// registration IDs, GLP cylinder serials, phone numbers, or personal emails.
abstract final class KiaRio2012GlpTemplate {
  /// Exact number of preloaded Kia Rio 2012 GLP maintenance rules.
  static const int itemCount = 20;

  /// Canonical ordered list of all 20 `templateKey` identifiers (`sortOrder 1..20`).
  static const List<String> templateKeys = <String>[
    'engine_oil',
    'lpg_filters',
    'lpg_calibration',
    'valve_clearance',
    'spark_plugs_coils',
    'atf_sp3',
    'brake_pads_rotors',
    'brake_fluid',
    'coolant_glp_hoses',
    'engine_air_filter',
    'cabin_ac_filter',
    'fuel_filter_tank',
    'serpentine_belt',
    'throttle_body',
    'tires_alignment',
    'battery_lifecycle',
    'soat',
    'citv',
    'stag_r02_diaphragms',
    'glp_tank_retest',
  ];

  /// Critical template keys monitored closely by the 120,000 km Milestone Radar.
  static const Set<String> milestone120kCriticalKeys = <String>{
    'valve_clearance',
    'brake_fluid',
    'fuel_filter_tank',
    'serpentine_belt',
    'throttle_body',
    'atf_sp3',
    'coolant_glp_hoses',
    'lpg_calibration',
    'lpg_filters',
  };

  /// Returns template plan items missing from [existing] (for 1-tap migration
  /// of Phase 1 workspaces).
  static List<MaintenancePlanItem> missingTemplatePlanItems(
    List<MaintenancePlanItem> existing, {
    required DateTime now,
  }) {
    final Set<String> existingKeys = <String>{
      for (final MaintenancePlanItem item in existing) ...<String>[
        item.id,
        if (item.templateKey != null) item.templateKey!,
      ],
    };
    return List<MaintenancePlanItem>.unmodifiable(
      defaultPlanItems(now: now).where(
        (MaintenancePlanItem item) =>
            !existingKeys.contains(item.id) &&
            (item.templateKey == null ||
                !existingKeys.contains(item.templateKey)),
      ),
    );
  }

  /// Returns a non-PII default Kia Rio UB 2012 GLP [Vehicle] (`plate`, `vin`,
  /// and `engineSerial` are strictly empty `''`).
  static Vehicle defaultVehicle({
    required DateTime now,
    String id = AppConstants.defaultVehicleDocId,
    int currentOdometerKm = AppConstants.defaultBaselineOdometerKm,
    bool baselineCompleted = false,
  }) {
    final DateTime utcNow = now.toUtc();
    final DateTime todayUtc = DateTime.utc(now.year, now.month, now.day);
    return Vehicle(
      id: id,
      make: AppConstants.defaultVehicleMake,
      model: AppConstants.defaultVehicleModel,
      trim: AppConstants.defaultVehicleTrim,
      yearFabrication: AppConstants.defaultVehicleYearFabrication,
      yearModel: AppConstants.defaultVehicleYearModel,
      color: AppConstants.defaultVehicleColor,
      fuelType: AppConstants.defaultVehicleFuelType,
      engineCode: AppConstants.defaultVehicleEngineCode,
      transmission: AppConstants.defaultVehicleTransmission,
      plate: '',
      vin: '',
      engineSerial: '',
      currentOdometerKm: currentOdometerKm,
      lastOdometerDate: todayUtc,
      avgKmPerDay: AppConstants.defaultKmPerDay,
      baselineCompleted: baselineCompleted,
      createdAt: utcNow,
      updatedAt: utcNow,
    );
  }

  /// Returns a fresh unmodifiable list of all 18 Kia Rio UB 2012 GLP
  /// [MaintenancePlanItem]s (`active: true`, `lastDoneKm: null`, `lastDoneDate: null`).
  static List<MaintenancePlanItem> defaultPlanItems({required DateTime now}) {
    final DateTime utcNow = now.toUtc();
    return List<MaintenancePlanItem>.unmodifiable(<MaintenancePlanItem>[
      MaintenancePlanItem(
        id: 'engine_oil',
        templateKey: 'engine_oil',
        name: 'Aceite de motor y filtro',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.replace,
        intervalKm: 7000,
        intervalMonths: 6,
        specNote:
            '3.6 L 5W-30 API SN/SP o ACEA A5; proteger tensor hidráulico de cadena de distribución en motor Gamma G4FA (servicio severo Lima).',
        criticality: Criticality.high,
        sortOrder: 1,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'lpg_filters',
        templateKey: 'lpg_filters',
        name: 'Filtros GLP fase líquida y gaseosa',
        category: MaintenanceCategory.lpg,
        actionType: MaintenanceActionType.replace,
        intervalKm: 12000,
        intervalMonths: 12,
        specNote:
            'Reemplazar filtro fase líquida (electroválvula/reductor) y filtro fase gaseosa (hacia inyectores GLP) por impurezas del gas local.',
        criticality: Criticality.high,
        sortOrder: 2,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'lpg_calibration',
        templateKey: 'lpg_calibration',
        name: 'Escaneo, calibración GLP y revisión de mangueras/fugas',
        category: MaintenanceCategory.lpg,
        actionType: MaintenanceActionType.service,
        intervalKm: 20000,
        intervalMonths: 12,
        specNote:
            'Escaneo OBD-II y centralita GLP, calibración de mezcla (evitar mezcla pobre) y prueba de estanqueidad en mangueras y abrazaderas.',
        criticality: Criticality.high,
        sortOrder: 3,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'valve_clearance',
        templateKey: 'valve_clearance',
        name: 'Revisión de luz de válvulas',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.inspect,
        intervalKm: 40000,
        intervalMonths: 36,
        specNote:
            'Crítico en G4FA a GLP: motor sin taqués hidráulicos (usa vasos mecánicos). Verificar holgura en frío y regular si está fuera de tolerancia.',
        criticality: Criticality.high,
        sortOrder: 4,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'spark_plugs_coils',
        templateKey: 'spark_plugs_coils',
        name: 'Bujías y revisión de bobinas',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.replace,
        intervalKm: 25000,
        intervalMonths: 24,
        specNote:
            'Degradación acelerada en GLP por mayor exigencia de chispa; intervalo editable a 60,000 km si usa bujías de Iridio. Revisar bobinas individuales.',
        criticality: Criticality.high,
        sortOrder: 5,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'atf_sp3',
        templateKey: 'atf_sp3',
        name: 'Aceite de caja automática ATF SP-III',
        category: MaintenanceCategory.transmission,
        actionType: MaintenanceActionType.replace,
        intervalKm: 50000,
        intervalMonths: 48,
        specNote:
            'Caja automática 4AT A4CF1: usar exclusivamente ATF SP-III (~6.8 L capacidad total / ~3.5-4.0 L en cambio parcial por drenaje).',
        criticality: Criticality.high,
        sortOrder: 6,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'brake_pads_rotors',
        templateKey: 'brake_pads_rotors',
        name: 'Inspección pastillas y discos de freno',
        category: MaintenanceCategory.brakes,
        actionType: MaintenanceActionType.inspect,
        intervalKm: 10000,
        intervalMonths: 6,
        specNote:
            'Tráfico intenso de Lima: medir espesor de pastillas delanteras/traseras, estado de discos, guías de caliper y freno de mano.',
        criticality: Criticality.high,
        sortOrder: 7,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'brake_fluid',
        templateKey: 'brake_fluid',
        name: 'Líquido de frenos DOT 3/DOT 4',
        category: MaintenanceCategory.brakes,
        actionType: MaintenanceActionType.replace,
        intervalKm: 40000,
        intervalMonths: 24,
        specNote:
            'Cambio completo y purga DOT 3 o DOT 4; absorbe humedad ambiental de Lima y protege bomba y módulo ABS.',
        criticality: Criticality.high,
        sortOrder: 8,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'coolant_glp_hoses',
        templateKey: 'coolant_glp_hoses',
        name: 'Refrigerante (Coolant) y mangueras T de GLP',
        category: MaintenanceCategory.cooling,
        actionType: MaintenanceActionType.replace,
        intervalKm: 45000,
        intervalMonths: 24,
        specNote:
            'Refrigerante etilenglicol base fosfato para aluminio (50/50); inspeccionar conexiones en "T" del vaporizador GLP por fugas o resequedad.',
        criticality: Criticality.high,
        sortOrder: 9,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'engine_air_filter',
        templateKey: 'engine_air_filter',
        name: 'Filtro de aire de motor',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.replace,
        intervalKm: 15000,
        intervalMonths: 12,
        specNote:
            'Reemplazar por polvo urbano de Lima; la operación en GLP es sensible a obstrucciones de admisión.',
        criticality: Criticality.medium,
        sortOrder: 10,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'cabin_ac_filter',
        templateKey: 'cabin_ac_filter',
        name: 'Filtro de cabina A/C',
        category: MaintenanceCategory.cabinAc,
        actionType: MaintenanceActionType.replace,
        intervalKm: 15000,
        intervalMonths: 12,
        specNote:
            'Filtro antipolen detrás de la guantera; mantiene flujo del A/C y protege el evaporador.',
        criticality: Criticality.low,
        sortOrder: 11,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'fuel_filter_tank',
        templateKey: 'fuel_filter_tank',
        name: 'Filtro de combustible en tanque',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.replace,
        intervalKm: 60000,
        intervalMonths: 48,
        specNote:
            'Filtro integrado en el conjunto de bomba en tanque de gasolina; previene obstrucción y fallas de arranque en frío.',
        criticality: Criticality.medium,
        sortOrder: 12,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'serpentine_belt',
        templateKey: 'serpentine_belt',
        name: 'Faja de accesorios / serpentina',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.replace,
        intervalKm: 60000,
        intervalMonths: 48,
        specNote:
            'Revisar grietas, tensión y poleas (alternador, A/C, bomba de agua). Nota: distribución es por cadena metálica.',
        criticality: Criticality.medium,
        sortOrder: 13,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'throttle_body',
        templateKey: 'throttle_body',
        name: 'Limpieza de cuerpo de aceleración',
        category: MaintenanceCategory.engine,
        actionType: MaintenanceActionType.service,
        intervalKm: 40000,
        intervalMonths: 24,
        specNote:
            'Limpieza de cuerpo de aceleración electrónico y ajuste de ralentí; evita oscilaciones al conmutar entre gasolina y GLP.',
        criticality: Criticality.medium,
        sortOrder: 14,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'tires_alignment',
        templateKey: 'tires_alignment',
        name: 'Rotación, alineamiento y balanceo',
        category: MaintenanceCategory.tiresSuspension,
        actionType: MaintenanceActionType.service,
        intervalKm: 10000,
        intervalMonths: 6,
        specNote:
            'Rotación de 4 llantas, alineamiento y balanceo; revisar desgaste parejo y rótulas/terminales por baches de Lima.',
        criticality: Criticality.medium,
        sortOrder: 15,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'battery_lifecycle',
        templateKey: 'battery_lifecycle',
        name: 'Revisión / ciclo de vida de batería',
        category: MaintenanceCategory.electrical,
        actionType: MaintenanceActionType.inspect,
        intervalKm: null,
        intervalMonths: 24,
        specNote:
            'Prueba de carga, voltaje de alternador (13.8-14.4 V) y limpieza de bornes; vida útil típica en Lima: 24-36 meses.',
        criticality: Criticality.medium,
        sortOrder: 16,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'soat',
        templateKey: 'soat',
        name: 'SOAT',
        category: MaintenanceCategory.legal,
        actionType: MaintenanceActionType.legal,
        intervalKm: null,
        intervalMonths: 12,
        specNote:
            'Seguro Obligatorio de Accidentes de Tránsito (Perú). Renovación anual obligatoria para circular.',
        criticality: Criticality.high,
        sortOrder: 17,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'citv',
        templateKey: 'citv',
        name: 'Revisión Técnica Vehicular CITV',
        category: MaintenanceCategory.legal,
        actionType: MaintenanceActionType.legal,
        intervalKm: null,
        intervalMonths: 12,
        specNote:
            'CITV anual obligatorio MTC Perú (categoría M1 particular). Incluye verificación/certificación anual GLP (requisito indispensable). Ventana referencial MTC según último dígito de placa.',
        criticality: Criticality.high,
        sortOrder: 18,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'stag_r02_diaphragms',
        templateKey: 'stag_r02_diaphragms',
        name: 'Kit de membranas reductor STAG AC R02',
        category: MaintenanceCategory.lpg,
        actionType: MaintenanceActionType.service,
        intervalKm: 60000,
        intervalMonths: 48,
        specNote:
            'Mantenimiento mayor del vaporizador/reductor AC STAG R02 / R02 EL: cambio de membranas, juntas y recalibración de presión GLP.',
        criticality: Criticality.medium,
        sortOrder: 19,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
      MaintenancePlanItem(
        id: 'glp_tank_retest',
        templateKey: 'glp_tank_retest',
        name: 'Vigencia / reprueba de cilindro GLP',
        category: MaintenanceCategory.lpg,
        actionType: MaintenanceActionType.legal,
        intervalKm: null,
        intervalMonths: 60,
        specNote:
            'Control periódico de cilindro toroidal GLP (fecha de fabricación en bóveda privada). Verificar normativa MTC/OSINERGMIN vigente y estado de multiválvula.',
        criticality: Criticality.high,
        sortOrder: 20,
        createdAt: utcNow,
        updatedAt: utcNow,
      ),
    ]);
  }

  /// Creates a deterministic, zero-PII Preview Mode workspace at `116,000 km`
  /// showcasing overdue, due-soon, OK, and uninitialized items, 120k radar,
  /// `40.0 km/día` rate, and itemized Lima `S/` service history.
  static GarageSnapshot createPreviewSeed({required DateTime now}) {
    final DateTime utcNow = now.toUtc();
    final DateTime today = DateTime.utc(now.year, now.month, now.day);
    DateTime daysAgo(int days) => today.subtract(Duration(days: days));

    final UserPreferences preferences = UserPreferences.defaults(
      uid: AppConstants.previewUserUid,
      now: utcNow,
      onboardingCompleted: true,
    );

    final Vehicle vehicle = defaultVehicle(
      now: now,
      currentOdometerKm: AppConstants.defaultBaselineOdometerKm,
      baselineCompleted: true,
    ).copyWith(avgKmPerDay: 40.0);

    final List<OdometerLog> odometerLogs = List<OdometerLog>.unmodifiable(
      <OdometerLog>[
        OdometerLog(
          id: 'preview_odo_1',
          date: daysAgo(90),
          odometerKm: 112400,
          source: OdometerLogSource.onboarding,
          createdAt: daysAgo(90),
        ),
        OdometerLog(
          id: 'preview_odo_2',
          date: daysAgo(60),
          odometerKm: 113600,
          source: OdometerLogSource.maintenance,
          createdAt: daysAgo(60),
        ),
        OdometerLog(
          id: 'preview_odo_3',
          date: daysAgo(30),
          odometerKm: 114800,
          source: OdometerLogSource.manual,
          createdAt: daysAgo(30),
        ),
        OdometerLog(
          id: 'preview_odo_4',
          date: today,
          odometerKm: AppConstants.defaultBaselineOdometerKm,
          source: OdometerLogSource.manual,
          createdAt: utcNow,
        ),
      ],
    );

    final Map<String, ({int? km, DateTime? date})> baselineOverrides =
        <String, ({int? km, DateTime? date})>{
          // Overdue (2)
          'lpg_filters': (km: 103500, date: daysAgo(395)),
          'brake_pads_rotors': (km: 105500, date: daysAgo(215)),
          // Due Soon (3)
          'engine_oil': (km: 109600, date: daysAgo(120)),
          'soat': (km: null, date: daysAgo(345)),
          'tires_alignment': (km: 106800, date: daysAgo(150)),
          // OK (7)
          'lpg_calibration': (km: 100000, date: daysAgo(240)),
          'spark_plugs_coils': (km: 102000, date: daysAgo(330)),
          'atf_sp3': (km: 70000, date: daysAgo(900)),
          'coolant_glp_hoses': (km: 90000, date: daysAgo(420)),
          'engine_air_filter': (km: 113600, date: daysAgo(60)),
          'cabin_ac_filter': (km: 113600, date: daysAgo(60)),
          'citv': (km: null, date: daysAgo(180)),
          // Uninitialized (6): valve_clearance, brake_fluid, fuel_filter_tank,
          // serpentine_belt, throttle_body, battery_lifecycle
        };

    final List<MaintenancePlanItem> planItems =
        List<MaintenancePlanItem>.unmodifiable(
          defaultPlanItems(now: utcNow).map((MaintenancePlanItem item) {
            final ({int? km, DateTime? date})? baseline =
                baselineOverrides[item.id];
            if (baseline == null) return item;
            return item.copyWith(
              lastDoneKm: baseline.km,
              lastDoneDate: baseline.date,
            );
          }),
        );

    final List<MaintenanceRecord> records =
        List<MaintenanceRecord>.unmodifiable(<MaintenanceRecord>[
          MaintenanceRecord.create(
            id: 'preview_rec_1',
            date: daysAgo(60),
            odometerKm: 113600,
            type: MaintenanceRecordType.preventive,
            category: MaintenanceCategory.engine,
            title: 'Cambio de filtros de aire y cabina + revisión preventiva',
            workshop: 'Taller Demo Surquillo',
            laborCost: 45.00,
            parts: <MaintenancePart>[
              MaintenancePart.create(
                name: 'Filtro de aire de motor',
                brand: 'Hyundai/Kia OEM',
                partNumber: '28113-1W100',
                quantity: 1.0,
                unitCost: 48.00,
              ),
              MaintenancePart.create(
                name: 'Filtro de cabina A/C',
                brand: 'Bosch',
                partNumber: '0986AF5012',
                quantity: 1.0,
                unitCost: 37.00,
              ),
            ],
            linkedPlanItemIds: const <String>[
              'engine_air_filter',
              'cabin_ac_filter',
            ],
            notes:
                'Limpieza de caja de filtro y verificación visual de mangueras de admisión.',
            createdAt: daysAgo(60),
            updatedAt: daysAgo(60),
          ),
          MaintenanceRecord.create(
            id: 'preview_rec_2',
            date: daysAgo(120),
            odometerKm: 109600,
            type: MaintenanceRecordType.preventive,
            category: MaintenanceCategory.engine,
            title: 'Cambio de aceite 5W-30 sintético y filtro',
            workshop: 'Lubricentro Demo San Borja',
            laborCost: 50.00,
            parts: <MaintenancePart>[
              MaintenancePart.create(
                name: 'Aceite sintético 5W-30 API SP',
                brand: 'Liqui Moly',
                partNumber: 'LM-5W30-SP',
                quantity: 3.6,
                unitCost: 45.00,
              ),
              MaintenancePart.create(
                name: 'Filtro de aceite motor G4FA',
                brand: 'Kia Genuine',
                partNumber: '26300-35505',
                quantity: 1.0,
                unitCost: 35.00,
              ),
              MaintenancePart.create(
                name: 'Arandela tapón de cárter',
                brand: 'Kia Genuine',
                partNumber: '21513-23001',
                quantity: 1.0,
                unitCost: 5.00,
              ),
            ],
            linkedPlanItemIds: const <String>['engine_oil'],
            notes: 'Nivel exacto en varilla tras calentamiento del motor.',
            createdAt: daysAgo(120),
            updatedAt: daysAgo(120),
          ),
          MaintenanceRecord.create(
            id: 'preview_rec_3',
            date: daysAgo(20),
            odometerKm: 115200,
            type: MaintenanceRecordType.corrective,
            category: MaintenanceCategory.cooling,
            title: 'Cambio de abrazaderas y purga en manguera T de GLP',
            workshop: 'Servicio GLP Demo Lima',
            laborCost: 60.00,
            parts: <MaintenancePart>[
              MaintenancePart.create(
                name: 'Abrazaderas reforzadas de acero inox.',
                brand: 'Norma',
                partNumber: 'ABZ-16MM',
                quantity: 4.0,
                unitCost: 6.50,
              ),
              MaintenancePart.create(
                name: 'Refrigerante 50/50 para aluminio (1 L)',
                brand: 'Prestone',
                partNumber: 'PR-5050-1L',
                quantity: 1.0,
                unitCost: 24.00,
              ),
            ],
            linkedPlanItemIds: const <String>[],
            notes:
                'Eliminación de microfuga en derivación T hacia el reductor GLP y prueba de presión en caliente.',
            createdAt: daysAgo(20),
            updatedAt: daysAgo(20),
          ),
        ]);

    final List<FuelLog> fuelLogs = List<FuelLog>.unmodifiable(<FuelLog>[
      FuelLog.create(
        id: 'preview_fuel_1',
        date: daysAgo(28),
        odometerKm: 114950,
        fuelKind: FuelKind.glp,
        volumeGallons: 7.45,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 52.15,
        fullTank: true,
        station: 'Primax Av. Aviación',
        notes: 'Tanque lleno automático',
        createdAt: daysAgo(28),
        updatedAt: daysAgo(28),
      ),
      FuelLog.create(
        id: 'preview_fuel_2',
        date: daysAgo(18),
        odometerKm: 115210,
        fuelKind: FuelKind.gasoline,
        octane: 'Regular',
        volumeGallons: 2.50,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 39.50,
        fullTank: false,
        station: 'Repsol Surquillo',
        notes: 'Gasolina de arranque en frío',
        createdAt: daysAgo(18),
        updatedAt: daysAgo(18),
      ),
      FuelLog.create(
        id: 'preview_fuel_3',
        date: daysAgo(14),
        odometerKm: 115480,
        fuelKind: FuelKind.glp,
        volumeGallons: 5.20,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 36.40,
        fullTank: false,
        station: 'Pecsa Angamos',
        notes: 'Recarga parcial en ruta',
        createdAt: daysAgo(14),
        updatedAt: daysAgo(14),
      ),
      FuelLog.create(
        id: 'preview_fuel_4',
        date: daysAgo(2),
        odometerKm: 115920,
        fuelKind: FuelKind.glp,
        volumeGallons: 7.80,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 55.38,
        fullTank: true,
        station: 'Primax Av. Aviación',
        notes: 'Cierre de ciclo GLP tanque lleno',
        createdAt: daysAgo(2),
        updatedAt: daysAgo(2),
      ),
    ]);

    final List<CheckItem> checkItems = List<CheckItem>.unmodifiable(<CheckItem>[
      CheckItem(
        id: 'preview_chk_1',
        title: 'Leve tirón al conmutar de gasolina a GLP en frío',
        category: MaintenanceCategory.lpg,
        priority: Criticality.medium,
        status: CheckItemStatus.open,
        reportedDate: daysAgo(7),
        reportedOdometerKm: 115700,
        notes: 'Revisar presión del reductor STAG R02 y calibración de bujías.',
        createdAt: daysAgo(7),
        updatedAt: daysAgo(7),
      ),
      CheckItem(
        id: 'preview_chk_2',
        title: 'Ruido leve en baches por suspensión delantera izquierda',
        category: MaintenanceCategory.tiresSuspension,
        priority: Criticality.low,
        status: CheckItemStatus.open,
        reportedDate: daysAgo(15),
        reportedOdometerKm: 115350,
        notes: 'Verificar bieleta y tope de amortiguador en próxima rotación.',
        createdAt: daysAgo(15),
        updatedAt: daysAgo(15),
      ),
    ]);

    final List<Workshop> workshops = List<Workshop>.unmodifiable(<Workshop>[
      Workshop(
        id: 'preview_shop_1',
        name: 'Taller GLP Demo Lima',
        district: 'Surquillo',
        address: 'Av. Demo 123',
        phone: '',
        whatsapp: '',
        specialties: const <String>['GLP', 'Motor'],
        isFavorite: true,
        notes: 'Especialista referencial en calibración STAG y filtros.',
        createdAt: daysAgo(90),
        updatedAt: daysAgo(90),
      ),
      Workshop(
        id: 'preview_shop_2',
        name: 'Centro Automotriz Demo San Borja',
        district: 'San Borja',
        address: 'Av. Ejemplo 456',
        phone: '',
        whatsapp: '',
        specialties: const <String>['Caja AT', 'Frenos', 'Alineamiento'],
        isFavorite: false,
        notes: 'Cambio de ATF SP-III y revisión de frenos.',
        createdAt: daysAgo(90),
        updatedAt: daysAgo(90),
      ),
    ]);

    return GarageSnapshot(
      preferences: preferences,
      vehicle: vehicle,
      planItems: planItems,
      records: records,
      odometerLogs: odometerLogs,
      fuelLogs: fuelLogs,
      checkItems: checkItems,
      workshops: workshops,
    );
  }
}
