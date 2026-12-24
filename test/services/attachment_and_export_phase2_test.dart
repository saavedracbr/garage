import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';
import 'package:garage/services/attachment_processor.dart';
import 'package:garage/services/export_service.dart';
import 'package:image/image.dart' as img;

void main() {
  const ExportService exportService = ExportService();
  final DateTime fixedNow = DateTime.utc(2026, 6, 15, 14, 0);

  Uint8List makeSamplePng({int width = 80, int height = 60}) {
    final img.Image image = img.Image(width: width, height: height);
    img.fill(image, color: img.ColorRgb8(180, 32, 32));
    return Uint8List.fromList(img.encodePng(image));
  }

  group('AttachmentProcessor & InMemoryAttachmentRepository', () {
    test('buildStorageObjectName stays <= 120 chars and matches Storage/Firestore regex even for huge accented filenames', () {
      final RegExp rulesRegex = RegExp(r'^[a-zA-Z0-9._-]{1,120}$');
      final String longFilename =
          'boleta_revisión_técnica_vehicular_${'x' * 200}_final.jpeg';
      final String objectName = AttachmentProcessor.buildStorageObjectName(
        'att_1234567890_abcdef',
        longFilename,
      );
      expect(objectName.length, lessThanOrEqualTo(120));
      expect(rulesRegex.hasMatch(objectName), isTrue);
      expect(objectName.endsWith('.jpeg'), isTrue);
      expect(objectName, isNot('.'));
      expect(objectName, isNot('..'));

      final String dotName = AttachmentProcessor.buildStorageObjectName(
        '..',
        '..',
      );
      expect(rulesRegex.hasMatch(dotName), isTrue);
      expect(dotName, isNot('.'));
      expect(dotName, isNot('..'));
    });

    test('processForUpload converts PNG to JPEG and resizes oversized dimensions', () {
      final Uint8List pngBytes = makeSamplePng(width: 240, height: 120);
      final processed = AttachmentProcessor.processForUpload(
        bytes: pngBytes,
        filename: 'boleta.png',
        mimeType: 'image/png',
        compressImage: true,
        maxDimension: 120,
        jpegQuality: 80,
      );
      expect(processed.mimeType, 'image/jpeg');
      expect(processed.filename, 'boleta.jpg');
      final img.Image? decoded = img.decodeImage(processed.bytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 120);
      expect(decoded.height, 60);
    });

    test('InMemoryAttachmentRepository round-trips upload -> downloadBytes -> delete', () async {
      final InMemoryAttachmentRepository repo = InMemoryAttachmentRepository(
        clock: () => fixedNow,
      );
      final Uint8List bytes = makeSamplePng(width: 40, height: 40);
      final AttachmentRef ref = await repo.uploadAttachment(
        uid: 'demo-user-1',
        vehicleId: 'primary',
        attachmentId: 'att_01',
        payload: AttachmentUploadPayload(
          bytes: bytes,
          filename: 'boleta_taller.png',
          mimeType: 'image/png',
          label: 'Boleta Taller',
        ),
      );
      expect(repo.objectCount, 1);
      expect(
        ref.storagePath,
        startsWith('users/demo-user-1/vehicles/primary/attachments/'),
      );
      final Uint8List downloaded = await repo.downloadBytes(ref);
      expect(downloaded, bytes);
      await repo.deleteAttachment(ref);
      expect(repo.objectCount, 0);
    });
  });

  group('ExportService — Fuel CSV, Backup v1->v2 Compatibility & PDF with Receipts', () {
    test('generateFuelCsv emits UTF-8 BOM and expected columns/values', () {
      final FuelLog log = FuelLog.create(
        id: 'fuel_1',
        date: DateTime.utc(2026, 6, 12),
        odometerKm: 116400,
        fuelKind: FuelKind.glp,
        volumeGallons: 7.5,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 52.5,
        fullTank: true,
        station: 'Grifo "El Sol", Surquillo',
        notes: 'Sin novedades',
        createdAt: fixedNow,
      );
      final String csv = exportService.generateFuelCsv(fuelLogs: <FuelLog>[log]);
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains('Fecha'));
      expect(csv, contains('GLP'));
      expect(csv, contains('52.50'));
      expect(csv, contains('""El Sol""'));
    });

    test('parses legacy Phase 1 JSON backup (schemaVersion: 1, 5 sections, 18-key vehicle, 14-key record) seamlessly', () {
      final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
        now: fixedNow,
      );
      final Map<String, dynamic> v1Vehicle = <String, dynamic>{
        'id': seed.vehicle!.id,
        ...seed.vehicle!.toJson(),
      }..removeWhere(
          (String k, Object? _) =>
              k != 'id' && !Vehicle.requiredFirestoreFields.contains(k),
        );
      final Map<String, dynamic> v1Record = <String, dynamic>{
        'id': seed.records.first.id,
        ...seed.records.first.toJson(),
      }..remove('attachments');

      final Map<String, dynamic> v1Payload = <String, dynamic>{
        'schemaVersion': 1,
        'app': 'garage-saavedracbr',
        'exportedAt': fixedNow.toIso8601String(),
        'preferences': seed.preferences.toJson(),
        'vehicle': v1Vehicle,
        'maintenancePlan': seed.planItems
            .map((MaintenancePlanItem p) => <String, dynamic>{
                  'id': p.id,
                  ...p.toJson(),
                })
            .toList(),
        'maintenanceRecords': <Map<String, dynamic>>[v1Record],
        'odometerLogs': seed.odometerLogs
            .map((OdometerLog o) => <String, dynamic>{
                  'id': o.id,
                  ...o.toJson(),
                })
            .toList(),
      };

      final BackupParseResult result = exportService.parseAndValidateBackupJson(
        jsonEncode(v1Payload),
      );
      expect(result.isValid, isTrue, reason: '${result.errors}');
      expect(result.bundle!.fuelLogs, isEmpty);
      expect(result.bundle!.partCatalog, isEmpty);
      expect(result.bundle!.checkItems, isEmpty);
      expect(result.bundle!.workshops, isEmpty);
      expect(result.bundle!.vehicle.vaultAttachments, isEmpty);
      expect(result.bundle!.maintenanceRecords.first.attachments, isEmpty);
    });

    test('generates PDF report including fuelAnalytics, tcoAnalytics, and embedded receipt photo', () async {
      final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
        now: fixedNow,
      );
      final img.Image jpegImg = img.Image(width: 60, height: 40);
      img.fill(jpegImg, color: img.ColorRgb8(40, 120, 200));
      final Uint8List jpegBytes = Uint8List.fromList(img.encodeJpg(jpegImg));

      final AttachmentRef att = AttachmentRef(
        id: 'att_pdf_1',
        name: 'boleta.jpg',
        storagePath: 'users/preview/vehicles/primary/attachments/att_pdf_1_boleta.jpg',
        mimeType: 'image/jpeg',
        sizeBytes: jpegBytes.length,
        label: 'Boleta Servicio',
        uploadedAt: fixedNow,
      );
      final List<MaintenanceRecord> recordsWithPhoto = <MaintenanceRecord>[
        seed.records.first.copyWith(attachments: <AttachmentRef>[att]),
        ...seed.records.skip(1),
      ];
      final FuelLog fuel = FuelLog.create(
        id: 'f1',
        date: fixedNow,
        odometerKm: 116200,
        fuelKind: FuelKind.glp,
        volumeGallons: 7.5,
        inputUnit: FuelVolumeUnit.gallons,
        totalCost: 52.5,
        fullTank: true,
        createdAt: fixedNow,
      );
      final List<EvaluatedPlanItem> evals = evaluateAndSortPlan(
        seed.planItems,
        currentOdometerKm: seed.vehicle!.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: seed.vehicle!.avgKmPerDay,
      );
      final Uint8List pdf = await exportService.generatePdfReport(
        vehicle: seed.vehicle!,
        preferences: seed.preferences,
        evaluatedPlan: evals,
        records: recordsWithPhoto,
        analytics: computeCostAnalytics(
          records: recordsWithPhoto,
          odometerLogs: seed.odometerLogs,
        ),
        fuelAnalytics: computeFuelAnalytics(
          fuelLogs: <FuelLog>[fuel],
          odometerLogs: seed.odometerLogs,
        ),
        tcoAnalytics: computeTcoAnalytics(
          records: recordsWithPhoto,
          fuelLogs: <FuelLog>[fuel],
          odometerLogs: seed.odometerLogs,
        ),
        attachmentImages: <String, Uint8List>{att.storagePath: jpegBytes},
        now: fixedNow,
      );
      final String raw = latin1.decode(pdf);
      expect(raw.startsWith('%PDF-'), isTrue);
      expect(raw.trimRight().endsWith('%%EOF'), isTrue);
    });
  });
}
