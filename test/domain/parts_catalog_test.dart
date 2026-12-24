import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/domain/domain.dart';
import 'package:garage/state/garage_state.dart';

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 6, 15, 12, 0);

  group('KiaRio2012PartsCatalog — 26-Item Catalog & 120k List', () {
    test('contains exactly 26 unique valid items with zero PII', () {
      final List<SparePartItem> items = KiaRio2012PartsCatalog.defaults(
        now: fixedNow,
      );

      expect(items, hasLength(KiaRio2012PartsCatalog.itemCount));
      expect(items, hasLength(26));
      expect(items.map((SparePartItem p) => p.id).toSet(), hasLength(26));
      expect(
        items.map((SparePartItem p) => p.catalogKey).toSet(),
        hasLength(26),
      );

      for (final SparePartItem part in items) {
        expect(part.isCustom, isFalse);
        expect(part.catalogKey, isNotNull);
        expect(
          DomainValidators.validateSparePartItem(part).isValid,
          isTrue,
          reason: 'Catalog item ${part.id} must pass DomainValidators',
        );
      }

      // Zero-PII check across serialized catalog
      final String encoded = jsonEncode(
        items.map((SparePartItem p) => p.toJson()).toList(),
      );
      expect(encoded, isNot(contains('@gmail.com')));
      expect(
        RegExp(r'\b(?:KN|KM|3KP)[A-HJ-NPR-Z0-9]{14,15}\b').hasMatch(encoded),
        isFalse,
      );
      expect(
        RegExp(r'\bG4FA[A-Z0-9]{6,}\b').hasMatch(encoded),
        isFalse,
      );
      expect(
        RegExp(r'\b[A-Z0-9]{3}-\d{3}\b').hasMatch(encoded),
        isFalse,
      );
    });

    test('120k shopping list has positive estimated budget and quickCombos build valid drafts', () {
      final List<SparePartItem> catalog = KiaRio2012PartsCatalog.defaults(
        now: fixedNow,
      );
      final List<SparePartItem> list120k = catalog
          .where((SparePartItem p) => p.includeIn120kList)
          .toList();
      expect(list120k, isNotEmpty);

      final double budget = list120k.fold<double>(
        0.0,
        (double sum, SparePartItem p) => sum + p.estimatedServiceTotalPen,
      );
      expect(budget, greaterThan(0.0));

      final Vehicle vehicle = KiaRio2012GlpTemplate.defaultVehicle(
        now: fixedNow,
        currentOdometerKm: 119800,
      );
      final List<MaintenancePlanItem> plan =
          KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow);
      expect(KiaRio2012PartsCatalog.quickCombos, isNotEmpty);

      for (final MaintenanceQuickCombo combo
          in KiaRio2012PartsCatalog.quickCombos) {
        final MaintenanceRecord draft = combo.buildDraft(
          vehicle: vehicle,
          now: fixedNow,
          catalog: catalog,
          planItems: plan,
        );
        expect(draft.title, isNotEmpty);
        expect(draft.odometerKm, 119800);
        expect(draft.parts, isNotEmpty);
        expect(draft.linkedPlanItemIds, isNotEmpty);
      }
    });

    test('GarageState.mergePartsCatalog overrides built-in entries by catalogKey and appends custom items', () {
      final List<SparePartItem> defaults = KiaRio2012PartsCatalog.defaults(
        now: fixedNow,
      );
      final SparePartItem base = defaults.first;
      final SparePartItem override = base.copyWith(
        referencePricePen: 99.5,
        preferredBrand: 'Mobil 1',
      );
      final SparePartItem custom = SparePartItem(
        id: 'custom_wiper',
        name: 'Plumillas Bosch Aerotwin',
        category: MaintenanceCategory.other,
        unitLabel: 'par',
        referencePricePen: 65.0,
        isCustom: true,
        createdAt: fixedNow,
        updatedAt: fixedNow,
      );

      final List<SparePartItem> merged = GarageState.mergePartsCatalog(
        defaults: defaults,
        overridesAndCustom: <SparePartItem>[override, custom],
      );

      expect(merged, hasLength(27));
      final SparePartItem mergedOverride = merged.firstWhere(
        (SparePartItem p) => p.catalogKey == base.catalogKey,
      );
      expect(mergedOverride.referencePricePen, 99.5);
      expect(mergedOverride.preferredBrand, 'Mobil 1');
      expect(
        merged.any((SparePartItem p) => p.id == 'custom_wiper'),
        isTrue,
      );
    });
  });
}
