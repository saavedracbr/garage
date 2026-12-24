import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/domain.dart';

void main() {
  group('firebase-blueprint.json schema parity', () {
    late Map<String, dynamic> blueprint;
    late String rawBlueprint;

    setUpAll(() {
      final File file = File('firebase-blueprint.json');
      expect(file.existsSync(), isTrue);
      rawBlueprint = file.readAsStringSync();
      blueprint = jsonDecode(rawBlueprint) as Map<String, dynamic>;
    });

    test('contains all 11 entities and maps all 9 Firestore paths cleanly', () {
      final Map<String, dynamic> entities =
          blueprint['entities'] as Map<String, dynamic>;
      final Map<String, dynamic> firestore =
          blueprint['firestore'] as Map<String, dynamic>;

      expect(
        entities.keys.toSet(),
        <String>{
          'UserPreferences',
          'AttachmentRef',
          'Vehicle',
          'MaintenancePlanItem',
          'MaintenancePart',
          'MaintenanceRecord',
          'OdometerLog',
          'FuelLog',
          'SparePartItem',
          'CheckItem',
          'Workshop',
        },
      );

      expect(firestore, <String, dynamic>{
        '/users/{userId}': <String, dynamic>{
          'schema': 'UserPreferences',
          'description': anything,
        },
        '/users/{userId}/vehicles/{vehicleId}': <String, dynamic>{
          'schema': 'Vehicle',
          'description': anything,
        },
        '/users/{userId}/vehicles/{vehicleId}/maintenancePlan/{itemId}':
            <String, dynamic>{
              'schema': 'MaintenancePlanItem',
              'description': anything,
            },
        '/users/{userId}/vehicles/{vehicleId}/maintenanceRecords/{recordId}':
            <String, dynamic>{
              'schema': 'MaintenanceRecord',
              'description': anything,
            },
        '/users/{userId}/vehicles/{vehicleId}/odometerLogs/{logId}':
            <String, dynamic>{
              'schema': 'OdometerLog',
              'description': anything,
            },
        '/users/{userId}/vehicles/{vehicleId}/fuelLogs/{fuelLogId}':
            <String, dynamic>{
              'schema': 'FuelLog',
              'description': anything,
            },
        '/users/{userId}/vehicles/{vehicleId}/partCatalog/{partId}':
            <String, dynamic>{
              'schema': 'SparePartItem',
              'description': anything,
            },
        '/users/{userId}/vehicles/{vehicleId}/checkItems/{checkId}':
            <String, dynamic>{
              'schema': 'CheckItem',
              'description': anything,
            },
        '/users/{userId}/vehicles/{vehicleId}/workshops/{workshopId}':
            <String, dynamic>{
              'schema': 'Workshop',
              'description': anything,
            },
      });
    });

    test('entity property sets match domain *.firestoreFields & wireFields 1:1', () {
      final Map<String, dynamic> entities =
          blueprint['entities'] as Map<String, dynamic>;

      Set<String> propsOf(String entityName) =>
          ((entities[entityName] as Map<String, dynamic>)['properties']
                  as Map<String, dynamic>)
              .keys
              .toSet();

      expect(propsOf('UserPreferences'), UserPreferences.firestoreFields);
      expect(propsOf('AttachmentRef'), AttachmentRef.wireFields);
      expect(propsOf('Vehicle'), Vehicle.firestoreFields);
      expect(propsOf('MaintenancePlanItem'), MaintenancePlanItem.firestoreFields);
      expect(propsOf('MaintenancePart'), MaintenancePart.wireFields);
      expect(propsOf('MaintenanceRecord'), MaintenanceRecord.firestoreFields);
      expect(propsOf('OdometerLog'), OdometerLog.firestoreFields);
      expect(propsOf('FuelLog'), FuelLog.firestoreFields);
      expect(propsOf('SparePartItem'), SparePartItem.firestoreFields);
      expect(propsOf('CheckItem'), CheckItem.firestoreFields);
      expect(propsOf('Workshop'), Workshop.firestoreFields);

      // Verify enums & key limits align with AppConstants.
      final Map<String, dynamic> prefsProps =
          (entities['UserPreferences'] as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      expect(
        (prefsProps['currency'] as Map<String, dynamic>)['enum'],
        AppConstants.supportedCurrencies,
      );
      expect(
        (prefsProps['distanceUnit'] as Map<String, dynamic>)['enum'],
        AppConstants.supportedDistanceUnits,
      );
      expect(
        (prefsProps['themeMode'] as Map<String, dynamic>)['enum'],
        AppConstants.supportedThemeModes,
      );

      final Map<String, dynamic> planProps =
          (entities['MaintenancePlanItem'] as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      expect(
        (planProps['category'] as Map<String, dynamic>)['enum'],
        AppConstants.maintenanceCategories,
      );
      expect(
        (planProps['actionType'] as Map<String, dynamic>)['enum'],
        AppConstants.maintenanceActionTypes,
      );
      expect(
        (planProps['criticality'] as Map<String, dynamic>)['enum'],
        AppConstants.criticalities,
      );

      final Map<String, dynamic> recProps =
          (entities['MaintenanceRecord'] as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      expect(
        (recProps['type'] as Map<String, dynamic>)['enum'],
        AppConstants.maintenanceRecordTypes,
      );
      expect(
        (recProps['parts'] as Map<String, dynamic>)['maxItems'],
        AppConstants.maxPartsPerRecord,
      );
      expect(
        (recProps['linkedPlanItemIds'] as Map<String, dynamic>)['maxItems'],
        AppConstants.maxLinkedPlanItemsPerRecord,
      );

      final Map<String, dynamic> odoProps =
          (entities['OdometerLog'] as Map<String, dynamic>)['properties']
              as Map<String, dynamic>;
      expect(
        (odoProps['source'] as Map<String, dynamic>)['enum'],
        AppConstants.odometerLogSources,
      );
    });

    test('contains zero PII or email addresses', () {
      expect(rawBlueprint.toLowerCase(), isNot(contains('@gmail.com')));
      expect(rawBlueprint.toLowerCase(), isNot(contains('.jks')));
      expect(
        RegExp(r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}')
            .hasMatch(rawBlueprint),
        isFalse,
      );
    });
  });

  group('firestore.rules structural, CEL & Zero-PII invariants', () {
    late String rawRules;
    late List<String> lines;

    setUpAll(() {
      final File file = File('firestore.rules');
      expect(file.existsSync(), isTrue);
      rawRules = file.readAsStringSync();
      lines = rawRules.split('\n');
    });

    test('declares rules_version = 2 once on line 1 with balanced delimiters', () {
      expect(lines.first.trim(), "rules_version = '2';");
      expect(
        RegExp(r"rules_version\s*=\s*'2';").allMatches(rawRules).length,
        1,
      );

      int braceDepth = 0;
      int parenDepth = 0;
      int bracketDepth = 0;
      bool inSingleQuote = false;
      bool escaped = false;
      for (final String line in lines) {
        final String trimmed = line.trimLeft();
        if (trimmed.startsWith('//')) continue;
        for (int i = 0; i < line.length; i++) {
          final String ch = line[i];
          if (inSingleQuote) {
            if (escaped) {
              escaped = false;
            } else if (ch == r'\') {
              escaped = true;
            } else if (ch == "'") {
              inSingleQuote = false;
            }
            continue;
          }
          if (ch == "'") {
            inSingleQuote = true;
            continue;
          }
          if (ch == '/' && i + 1 < line.length && line[i + 1] == '/') {
            break;
          }
          if (ch == '{') braceDepth++;
          if (ch == '}') braceDepth--;
          if (ch == '(') parenDepth++;
          if (ch == ')') parenDepth--;
          if (ch == '[') bracketDepth++;
          if (ch == ']') bracketDepth--;
          expect(braceDepth, greaterThanOrEqualTo(0));
          expect(parenDepth, greaterThanOrEqualTo(0));
          expect(bracketDepth, greaterThanOrEqualTo(0));
        }
      }
      expect(braceDepth, 0);
      expect(parenDepth, 0);
      expect(bracketDepth, 0);
      expect(inSingleQuote, isFalse);
    });

    String stripSingleQuotedStrings(String src) {
      final StringBuffer out = StringBuffer();
      bool inSingleQuote = false;
      bool escaped = false;
      for (int i = 0; i < src.length; i++) {
        final String ch = src[i];
        if (inSingleQuote) {
          if (escaped) {
            escaped = false;
          } else if (ch == r'\') {
            escaped = true;
          } else if (ch == "'") {
            inSingleQuote = false;
          }
          continue;
        }
        if (ch == "'") {
          inSingleQuote = true;
          out.write("''");
          continue;
        }
        out.write(ch);
      }
      return out.toString();
    }

    RegExp compileRe2FromCelLiteral(String celPattern) {
      // Unescape CEL single-quoted string escapes (e.g. \\s -> \s).
      final String re2 = celPattern.replaceAll(r'\\', r'\');
      final bool dotAll = re2.startsWith('(?s)');
      final String withoutFlag = dotAll ? re2.substring(4) : re2;
      // Faithfully model Google RE2 semantics in Dart RegExp:
      // - [:cntrl:] covers ASCII 0x00-0x1F and 0x7F
      // - RE2 \s is strictly ASCII whitespace ([\t\n\f\r ])
      // - RE2 \x{HEX} maps to ECMAScript Unicode escape \u{HEX}
      final String dartPattern = withoutFlag
          .replaceAll('[:cntrl:]', r'\x00-\x1F\x7F')
          .replaceAll(r'\s', r'[\t\n\f\r ]')
          .replaceAllMapped(
            RegExp(r'\\x\{([0-9A-Fa-f]+)\}'),
            (Match m) => '\\u{${m.group(1)}}',
          );
      // Firestore String.matches() performs a full-string RE2 match.
      return RegExp('^(?:$dartPattern)\$', dotAll: dotAll, unicode: true);
    }

    Set<String> extractStringListArg(String body, String methodCall) {
      final RegExp pattern = RegExp(
        '${RegExp.escape(methodCall)}\\(\\[([^\\]]+)\\]\\)',
        dotAll: true,
      );
      final RegExpMatch? match = pattern.firstMatch(body);
      expect(
        match,
        isNotNull,
        reason: 'Missing $methodCall([...]) in function body',
      );
      return RegExp(r"'([^']+)'")
          .allMatches(match!.group(1)!)
          .map((RegExpMatch m) => m.group(1)!)
          .toSet();
    }

    test('covers all 9 explicit match blocks plus catch-all deny and required ACLs', () {
      expect(rawRules, contains('match /users/{userId}'));
      expect(rawRules, contains('match /vehicles/{vehicleId}'));
      expect(rawRules, contains('match /maintenancePlan/{itemId}'));
      expect(rawRules, contains('match /maintenanceRecords/{recordId}'));
      expect(rawRules, contains('match /odometerLogs/{logId}'));
      expect(rawRules, contains('match /fuelLogs/{fuelLogId}'));
      expect(rawRules, contains('match /partCatalog/{partId}'));
      expect(rawRules, contains('match /checkItems/{checkId}'));
      expect(rawRules, contains('match /workshops/{workshopId}'));
      expect(rawRules, contains('allow list: if false;'));
      expect(
        rawRules,
        contains('match /{document=**} {\n      allow read, write: if false;\n    }'),
      );
      // Exactly one {document=**} match (the top-level catch-all deny).
      expect(
        RegExp(r'match\s+/\{document=\*\*\}').allMatches(rawRules).length,
        1,
      );
    });

    test('avoids existsAfter batch-quota traps, prohibited CEL traps, unsafe allows, admin roles, and PII', () {
      final String codeOnly = lines
          .where((String l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      final String codeWithoutStrings = stripSingleQuotedStrings(codeOnly);

      // Zero existsAfter/getAfter/exists/get(/) calls (avoids 20-call batch limit).
      expect(rawRules, isNot(contains('existsAfter')));
      expect(codeOnly, isNot(contains('existsAfter')));
      expect(codeOnly, isNot(contains('getAfter')));
      expect(codeOnly, isNot(contains('exists(')));
      expect(codeOnly, isNot(contains('get(/')));

      // Zero ternary operator (? :) outside regex string literals.
      expect(codeWithoutStrings, isNot(contains('?')));
      expect(codeOnly, isNot(contains('math.abs')));
      expect(codeOnly, isNot(contains('isRecent')));
      expect(codeOnly, isNot(contains('isAdmin')));
      expect(codeOnly, isNot(contains(r'\.')));
      expect(codeOnly, isNot(contains(r'\-')));
      expect(codeOnly, isNot(contains('if true')));
      expect(codeOnly, isNot(contains('timestamp.date(')));
      expect(rawRules.toLowerCase(), isNot(contains('@gmail.com')));
      expect(rawRules.toLowerCase(), isNot(contains('.jks')));
      expect(
        RegExp(r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}')
            .hasMatch(rawRules),
        isFalse,
      );
    });

    String extractFunctionBody(String functionName) {
      final int start = rawRules.indexOf('function $functionName(');
      expect(start, greaterThan(-1), reason: 'Missing function $functionName');
      final int openBrace = rawRules.indexOf('{', start);
      expect(openBrace, greaterThan(start));
      int depth = 0;
      bool inSingleQuote = false;
      bool escaped = false;
      for (int i = openBrace; i < rawRules.length; i++) {
        final String ch = rawRules[i];
        if (inSingleQuote) {
          if (escaped) {
            escaped = false;
          } else if (ch == r'\') {
            escaped = true;
          } else if (ch == "'") {
            inSingleQuote = false;
          }
          continue;
        }
        if (ch == "'") {
          inSingleQuote = true;
          continue;
        }
        if (ch == '{') depth++;
        if (ch == '}') {
          depth--;
          if (depth == 0) {
            return rawRules.substring(openBrace + 1, i);
          }
        }
      }
      fail('Unclosed function body for $functionName');
    }

    test('uses compact keys().size() == N && keys().hasAll([...]) on fixed-key schemas and hasAll+hasOnly on optional-field schemas', () {
      void expectFixedKeySchema({
        required String functionName,
        required String targetVar,
        required Set<String> expectedFields,
      }) {
        final String body = extractFunctionBody(functionName);
        expect(
          body,
          contains('$targetVar.keys().size() == ${expectedFields.length}'),
          reason: '$functionName must assert exact key count ${expectedFields.length}',
        );
        expect(
          body,
          isNot(contains('hasOnly')),
          reason: '$functionName should avoid redundant keys().hasOnly([...])',
        );
        final Set<String> hasAllKeys = extractStringListArg(
          body,
          '$targetVar.keys().hasAll',
        );
        expect(hasAllKeys, expectedFields, reason: '$functionName key set mismatch');
      }

      expectFixedKeySchema(
        functionName: 'isValidUserPreferences',
        targetVar: 'data',
        expectedFields: UserPreferences.firestoreFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidAttachment',
        targetVar: 'att',
        expectedFields: AttachmentRef.wireFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidPart',
        targetVar: 'part',
        expectedFields: MaintenancePart.wireFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidOdometerLog',
        targetVar: 'data',
        expectedFields: OdometerLog.firestoreFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidFuelLog',
        targetVar: 'data',
        expectedFields: FuelLog.firestoreFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidSparePartItem',
        targetVar: 'data',
        expectedFields: SparePartItem.firestoreFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidCheckItem',
        targetVar: 'data',
        expectedFields: CheckItem.firestoreFields,
      );
      expectFixedKeySchema(
        functionName: 'isValidWorkshop',
        targetVar: 'data',
        expectedFields: Workshop.firestoreFields,
      );

      // Vehicle keeps 18 required Phase 1 keys + 11 optional Phase 2 keys.
      final String vehicleBody = extractFunctionBody('isValidVehicle');
      expect(
        extractStringListArg(vehicleBody, 'data.keys().hasAll'),
        Vehicle.requiredFirestoreFields,
      );
      expect(
        extractStringListArg(vehicleBody, 'data.keys().hasOnly'),
        Vehicle.firestoreFields,
      );

      // MaintenancePlanItem has 5 optional/nullable keys so it keeps hasAll + hasOnly.
      final String planBody = extractFunctionBody('isValidMaintenancePlanItem');
      expect(
        extractStringListArg(planBody, 'data.keys().hasOnly'),
        MaintenancePlanItem.firestoreFields,
      );
      expect(
        extractStringListArg(planBody, 'data.keys().hasAll'),
        <String>{
          'name',
          'category',
          'actionType',
          'specNote',
          'criticality',
          'active',
          'sortOrder',
          'createdAt',
          'updatedAt',
        },
      );

      // MaintenanceRecord keeps 14 required Phase 1 keys + optional attachments.
      final String recordBody = extractFunctionBody('isValidMaintenanceRecord');
      expect(
        extractStringListArg(recordBody, 'data.keys().hasAll'),
        MaintenanceRecord.requiredFirestoreFields,
      );
      expect(
        extractStringListArg(recordBody, 'data.keys().hasOnly'),
        MaintenanceRecord.firestoreFields,
      );
    });

    test(
      'hardens maintenanceRecords: O(1) linkedPlanItemIds (all 30 validated), compact parts 0..2 (cap 50, <800 AST nodes), and partsCost consistency',
      () {
        // Wrapper helpers were removed to keep expression count well below 1,000.
        expect(rawRules, isNot(contains('function isValidLinkedIdAt')));
        expect(rawRules, isNot(contains('function isValidPartAt')));

        // 1. linkedPlanItemIds: O(1) join/split/regex validation for all 30 IDs + uniqueness.
        final String linkedIdsBody = extractFunctionBody(
          'isValidLinkedPlanItemIds',
        );
        expect(linkedIdsBody, contains('ids is list'));
        expect(
          linkedIdsBody,
          contains('ids.size() <= ${AppConstants.maxLinkedPlanItemsPerRecord}'),
        );
        expect(linkedIdsBody, contains('ids.toSet().size() == ids.size()'));
        expect(
          linkedIdsBody,
          contains("ids.size() == 0 || isValidNonEmptyDocIdList(ids, ids.join(','))"),
        );

        final String nonEmptyListBody = extractFunctionBody(
          'isValidNonEmptyDocIdList',
        );
        expect(
          nonEmptyListBody,
          contains("joined.split(',') == ids"),
        );
        expect(
          nonEmptyListBody,
          isNot(contains("joined.split(',').size() == ids.size()")),
        );
        final List<RegExpMatch> listRegexMatches =
            RegExp(r"joined\.matches\('([^']+)'\)")
                .allMatches(nonEmptyListBody)
                .toList();
        expect(listRegexMatches.length, 2);

        final RegExp fullListPattern = compileRe2FromCelLiteral(
          listRegexMatches[0].group(1)!,
        );
        final RegExp reservedTokenPattern = compileRe2FromCelLiteral(
          listRegexMatches[1].group(1)!,
        );

        bool celListEquals(List<String> splitParts, List<Object?> rawIds) {
          if (splitParts.length != rawIds.length) return false;
          for (int i = 0; i < splitParts.length; i++) {
            final Object? elem = rawIds[i];
            // Firestore Rules (CEL) list equality is strictly typed:
            // '123' == 123 and 'true' == true both evaluate to false.
            if (elem is! String || splitParts[i] != elem) return false;
          }
          return true;
        }

        bool rulesIsValidLinkedPlanItemIds(List<Object?> ids) {
          if (ids.length > AppConstants.maxLinkedPlanItemsPerRecord) {
            return false;
          }
          if (ids.toSet().length != ids.length) return false;
          if (ids.isEmpty) return true;
          // Firestore Rules List.join(',') coerces string/number/bool primitives
          // to strings and fails (denies) on null, list, or map elements.
          if (ids.any((Object? e) => e is! String && e is! num && e is! bool)) {
            return false;
          }
          final String joined = ids.map((Object? e) => e.toString()).join(',');
          if (!celListEquals(joined.split(','), ids)) return false;
          return fullListPattern.hasMatch(joined) &&
              !reservedTokenPattern.hasMatch(joined);
        }

        bool domainIsValidLinkedPlanItemIds(List<String> ids) =>
            ids.length <= AppConstants.maxLinkedPlanItemsPerRecord &&
            ids.toSet().length == ids.length &&
            ids.every(DomainValidators.isValidDocId);

        final List<String> max30Ids = List<String>.generate(
          AppConstants.maxLinkedPlanItemsPerRecord,
          (int i) => 'plan_item_${i.toString().padLeft(2, '0')}',
        );
        final List<String> max30MaxLenIds = List<String>.generate(
          AppConstants.maxLinkedPlanItemsPerRecord,
          (int i) => 'p${i.toString().padLeft(2, '0')}_${'x' * 60}',
        );
        final List<String> overLimit31Ids = <String>[...max30Ids, 'plan_item_30'];

        final List<(List<String>, bool, String)> linkedCases =
            <(List<String>, bool, String)>[
              (<String>[], true, 'empty list'),
              (<String>['plan_oil_01'], true, 'single valid ID'),
              (<String>['plan_01', 'plan-02', 'Item_03'], true, 'multi valid IDs'),
              (<String>['a_b', '__c', 'd__'], true, 'partial-underscore valid tokens'),
              (<String>['__a', 'b__'], true, 'cross-comma underscore pair must not false-positive'),
              (<String>['_', '__lead_', '_trail__'], true, 'other non-reserved underscores'),
              (max30Ids, true, '30 unique valid IDs'),
              (max30MaxLenIds, true, '30 unique 64-char valid IDs'),
              (overLimit31Ids, false, '31 IDs exceeds cap'),
              (<String>['plan_01', 'plan_01'], false, 'duplicate IDs'),
              (<String>['a,b'], false, 'comma injection single element'),
              (<String>['ok', 'a,b'], false, 'comma injection trailing element'),
              (<String>['a,b', 'ok'], false, 'comma injection leading element'),
              (<String>[','], false, 'lone comma'),
              (<String>['ok', '__'], false, 'reserved __ at end'),
              (<String>['__', 'ok'], false, 'reserved __ at start'),
              (<String>['ok', '___', 'ok2'], false, 'reserved ___ in middle'),
              (<String>['ok', '__x__'], false, 'reserved __x__ at end'),
              (<String>['__x__', 'ok'], false, 'reserved __x__ at start'),
              (<String>['ok1', '__reserved__', 'ok2'], false, 'reserved __reserved__ in middle'),
              (<String>['____'], false, 'reserved ____ alone'),
              (<String>[''], false, 'empty string element'),
              (<String>['ok', ''], false, 'trailing empty string element'),
              (<String>['', 'ok'], false, 'leading empty string element'),
              (<String>['a' * 65], false, 'element exceeds 64 chars'),
              (<String>['ok', 'a' * 65], false, 'second element exceeds 64 chars'),
              (<String>['a/b'], false, 'slash in doc ID'),
              (<String>['a b'], false, 'space in doc ID'),
              (<String>['a\nb'], false, 'newline in doc ID'),
              (<String>['café'], false, 'non-ASCII in doc ID'),
              (<String>['.'], false, 'dot doc ID'),
              (<String>['..'], false, 'double-dot doc ID'),
            ];

        for (final (List<String> ids, bool expected, String label) in linkedCases) {
          expect(
            rulesIsValidLinkedPlanItemIds(ids),
            expected,
            reason: 'Rules linkedPlanItemIds mismatch for "$label": $ids',
          );
          expect(
            rulesIsValidLinkedPlanItemIds(ids),
            domainIsValidLinkedPlanItemIds(ids),
            reason: 'Domain parity mismatch for "$label": $ids',
          );
        }

        // Non-string primitives & mixed-type duplicates: List.join(',') coerces
        // int/bool to strings whose regex and split length would otherwise pass,
        // so typed list equality `joined.split(',') == ids` must reject them.
        final List<(List<Object?>, String)> nonStringCases =
            <(List<Object?>, String)>[
              (<Object?>[123], 'int primitive coerced by join'),
              (<Object?>[true], 'bool primitive coerced by join'),
              (<Object?>[123, '123'], 'mixed int/string duplicate bypassing toSet'),
              (<Object?>[false, 'plan_01'], 'mixed bool/string list'),
              (<Object?>['plan_01', 42], 'trailing int primitive'),
              (<Object?>[null], 'null element rejected'),
            ];

        for (final (List<Object?> ids, String label) in nonStringCases) {
          expect(
            rulesIsValidLinkedPlanItemIds(ids),
            isFalse,
            reason: 'Typed split equality must reject "$label": $ids',
          );
        }
        // Confirm specifically that length-only split + regex would have failed
        // to reject [123], [true], and [123, '123'] without typed equality.
        for (final List<Object?> coerced in <List<Object?>>[
          <Object?>[123],
          <Object?>[true],
          <Object?>[123, '123'],
        ]) {
          final String joined =
              coerced.map((Object? e) => e.toString()).join(',');
          expect(joined.split(',').length, coerced.length);
          expect(fullListPattern.hasMatch(joined), isTrue);
          expect(reservedTokenPattern.hasMatch(joined), isFalse);
          expect(celListEquals(joined.split(','), coerced), isFalse);
        }

        // 2. isValidPart is self-contained (zero nested helper wrapper calls).
        final String partBody = extractFunctionBody('isValidPart');
        expect(partBody, isNot(contains('isNonBlankString(')));
        expect(partBody, isNot(contains('isOptionalString(')));
        expect(partBody, isNot(contains('isNumberInRange(')));
        expect(partBody, isNot(contains('isWithinCent(')));
        expect(partBody, contains('part.subtotal >= part.quantity * part.unitCost - 0.01'));
        expect(partBody, contains('part.subtotal <= part.quantity * part.unitCost + 0.01'));

        // 3. partsCost consistency helper covers 0, 1..3, and >3 lower bound.
        final String partsCostBody = extractFunctionBody(
          'isPartsCostConsistent',
        );
        expect(partsCostBody, contains('parts.size() > 0 || partsCost == 0'));
        for (int k = 1; k <= 3; k++) {
          expect(
            partsCostBody,
            contains('parts.size() != $k || isWithinCent(partsCost,'),
            reason: 'Missing exact partsCost consistency check for size $k',
          );
        }
        expect(
          partsCostBody,
          contains('parts.size() <= 3 || partsCost >='),
        );
        expect(partsCostBody, isNot(contains('parts[3]')));
        expect(partsCostBody, isNot(contains('parts[4]')));

        // 4. isValidMaintenanceRecord wires inlined parts[0..2] (keeping strict CEL AST < 800), partsCost, totalCost, and linkedPlanItemIds in safe order.
        final String recordBody = extractFunctionBody(
          'isValidMaintenanceRecord',
        );
        expect(
          recordBody,
          contains('data.parts.size() <= ${AppConstants.maxPartsPerRecord}'),
        );
        int lastPartPos = -1;
        for (int i = 0; i <= 2; i++) {
          final String check = '(data.parts.size() <= $i || isValidPart(data.parts[$i]))';
          final int pos = recordBody.indexOf(check);
          expect(pos, greaterThan(lastPartPos), reason: 'Missing or out-of-order $check');
          lastPartPos = pos;
        }
        expect(recordBody, isNot(contains('data.parts[3]')));
        expect(recordBody, isNot(contains('data.parts[4]')));
        final int costConsistentPos = recordBody.indexOf(
          'isPartsCostConsistent(data.parts, data.partsCost)',
        );
        expect(
          costConsistentPos,
          greaterThan(lastPartPos),
          reason:
              'isPartsCostConsistent must be evaluated after inlined parts[0..2] checks',
        );
        expect(
          recordBody,
          contains('isWithinCent(data.totalCost, data.laborCost + data.partsCost)'),
        );
        expect(
          recordBody,
          contains('isValidLinkedPlanItemIds(data.linkedPlanItemIds)'),
        );
      },
    );

    test('avoids offline NTP clock-skew hazard and enforces millisecond-precision createdAt immutability across Android & Web', () {
      final String codeOnly = lines
          .where((String l) => !l.trimLeft().startsWith('//'))
          .join('\n');

      expect(codeOnly, isNot(contains('updatedAt >= data.createdAt')));
      expect(rawRules, isNot(contains('updatedAt (timestamp >= createdAt)')));

      // isCreatedAtUnchanged() compares .toMillis() so Android (microsecond)
      // and Flutter Web (millisecond) updates never fail immutability checks.
      final String createdAtBody = extractFunctionBody('isCreatedAtUnchanged');
      expect(
        createdAtBody,
        contains("resource.data.get('createdAt', null) is timestamp"),
      );
      expect(
        createdAtBody,
        contains("request.resource.data.get('createdAt', null) is timestamp"),
      );
      expect(
        createdAtBody,
        contains(
          'request.resource.data.createdAt.toMillis() == resource.data.createdAt.toMillis()',
        ),
      );

      // 'uid' and 'source' use areImmutableFieldsUnchanged; createdAt uses isCreatedAtUnchanged().
      expect(
        RegExp(r"areImmutableFieldsUnchanged\(\['uid'\]\)")
            .allMatches(codeOnly)
            .length,
        1,
      );
      expect(
        RegExp(r"areImmutableFieldsUnchanged\(\['source'\]\)")
            .allMatches(codeOnly)
            .length,
        1,
      );
      expect(
        codeOnly,
        isNot(contains("areImmutableFieldsUnchanged(['uid', 'createdAt'])")),
      );
      expect(
        codeOnly,
        isNot(contains("areImmutableFieldsUnchanged(['createdAt'])")),
      );

      // 9 mutable collections call isCreatedAtUnchanged() (excluding function declaration).
      final int createdAtCalls = RegExp(r'isCreatedAtUnchanged\(\)')
          .allMatches(codeOnly)
          .length;
      expect(createdAtCalls, 10); // 1 definition + 9 allow update rules
    });

    test('validates isValidUid(userId) and isValidDocId(vehicleId) on nested creates and enforces per-match update guards without existsAfter', () {
      String extractDirectRulesBlock(String matchHeader) {
        final int start = rawRules.indexOf(matchHeader);
        expect(start, greaterThan(-1), reason: 'Missing $matchHeader');
        final int openBrace = rawRules.indexOf('{', start + matchHeader.length);
        expect(openBrace, greaterThan(start));
        int depth = 0;
        final StringBuffer direct = StringBuffer();
        for (int i = openBrace; i < rawRules.length; i++) {
          final String ch = rawRules[i];
          if (ch == '{') {
            depth++;
            if (depth == 1) continue;
          } else if (ch == '}') {
            depth--;
            if (depth == 0) break;
          }
          if (depth == 1) {
            direct.write(ch);
          }
        }
        return direct.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      }

      String extractRuleClause(String block, String verb) {
        final RegExpMatch? match = RegExp('allow $verb: if ([^;]+);').firstMatch(
          block,
        );
        expect(
          match,
          isNotNull,
          reason: 'Missing allow $verb clause in "$block"',
        );
        return match!.group(1)!.trim();
      }

      final String usersDirect = extractDirectRulesBlock('match /users/{userId}');
      expect(
        extractRuleClause(usersDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidUserPreferences(request.resource.data, userId)',
      );
      expect(
        extractRuleClause(usersDirect, 'update'),
        "isOwner(userId) && areImmutableFieldsUnchanged(['uid']) && isCreatedAtUnchanged() && isValidUserPreferences(request.resource.data, userId)",
      );

      final String vehiclesDirect = extractDirectRulesBlock(
        'match /vehicles/{vehicleId}',
      );
      expect(
        extractRuleClause(vehiclesDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidVehicle(request.resource.data, userId, vehicleId)',
      );
      expect(
        extractRuleClause(vehiclesDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidVehicle(request.resource.data, userId, vehicleId)',
      );

      final String planDirect = extractDirectRulesBlock(
        'match /maintenancePlan/{itemId}',
      );
      expect(
        extractRuleClause(planDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(itemId) && isValidMaintenancePlanItem(request.resource.data)',
      );
      expect(
        extractRuleClause(planDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidMaintenancePlanItem(request.resource.data)',
      );

      final String recordsDirect = extractDirectRulesBlock(
        'match /maintenanceRecords/{recordId}',
      );
      expect(
        extractRuleClause(recordsDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(recordId) && isValidMaintenanceRecord(request.resource.data, userId, vehicleId)',
      );
      expect(
        extractRuleClause(recordsDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidMaintenanceRecord(request.resource.data, userId, vehicleId)',
      );

      final String odometerDirect = extractDirectRulesBlock(
        'match /odometerLogs/{logId}',
      );
      expect(
        extractRuleClause(odometerDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(logId) && isValidOdometerLog(request.resource.data)',
      );
      expect(
        extractRuleClause(odometerDirect, 'update'),
        "isOwner(userId) && areImmutableFieldsUnchanged(['source']) && isCreatedAtUnchanged() && isValidOdometerLog(request.resource.data)",
      );

      final String fuelDirect = extractDirectRulesBlock(
        'match /fuelLogs/{fuelLogId}',
      );
      expect(
        extractRuleClause(fuelDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(fuelLogId) && isValidFuelLog(request.resource.data)',
      );
      expect(
        extractRuleClause(fuelDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidFuelLog(request.resource.data)',
      );

      final String partsDirect = extractDirectRulesBlock(
        'match /partCatalog/{partId}',
      );
      expect(
        extractRuleClause(partsDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(partId) && isValidSparePartItem(request.resource.data)',
      );
      expect(
        extractRuleClause(partsDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidSparePartItem(request.resource.data)',
      );

      final String checksDirect = extractDirectRulesBlock(
        'match /checkItems/{checkId}',
      );
      expect(
        extractRuleClause(checksDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(checkId) && isValidCheckItem(request.resource.data)',
      );
      expect(
        extractRuleClause(checksDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidCheckItem(request.resource.data)',
      );

      final String workshopsDirect = extractDirectRulesBlock(
        'match /workshops/{workshopId}',
      );
      expect(
        extractRuleClause(workshopsDirect, 'create'),
        'isOwner(userId) && isValidUid(userId) && isValidDocId(vehicleId) && isValidDocId(workshopId) && isValidWorkshop(request.resource.data)',
      );
      expect(
        extractRuleClause(workshopsDirect, 'update'),
        'isOwner(userId) && isCreatedAtUnchanged() && isValidWorkshop(request.resource.data)',
      );

      // Guard against re-introducing read-quota calls anywhere in rules.
      expect(rawRules, isNot(contains('existsAfter')));
    });

    test('isValidDocId regexes match DomainValidators.isValidDocId 1:1', () {
      final String docIdFn = extractFunctionBody('isValidDocId');
      final List<RegExpMatch> matches = RegExp(r"id\.matches\('([^']+)'\)")
          .allMatches(docIdFn)
          .toList();
      expect(matches.length, 2);

      final RegExp allowedPattern = compileRe2FromCelLiteral(
        matches[0].group(1)!,
      );
      final RegExp reservedPattern = compileRe2FromCelLiteral(
        matches[1].group(1)!,
      );

      bool rulesIsValidDocId(String id) =>
          allowedPattern.hasMatch(id) && !reservedPattern.hasMatch(id);

      final List<String> cases = <String>[
        '',
        'a',
        'primary',
        'plan_oil_01',
        'rec-2026-01',
        'a' * 64,
        'a' * 65,
        '_',
        '__',
        '___',
        '____',
        '_____',
        '__reserved__',
        '__a__',
        '__leading',
        'trailing__',
        '__leading_',
        '_trailing__',
        '.',
        '..',
        'a/b',
        'a b',
        'a\nb',
        'café',
      ];
      for (final String candidate in cases) {
        expect(
          rulesIsValidDocId(candidate),
          DomainValidators.isValidDocId(candidate),
          reason: 'Parity mismatch for doc ID "$candidate"',
        );
      }
    });

    test('isValidUid regexes use RE2 dotall & control-char rejection matching DomainValidators.isValidUid 1:1', () {
      final String uidFn = extractFunctionBody('isValidUid');
      expect(uidFn, contains('uid.size() >= ${AppConstants.minIdLength}'));
      expect(uidFn, contains('uid.size() <= ${AppConstants.maxUidLength}'));
      expect(uidFn, contains('uid.trim() == uid'));
      expect(uidFn, contains("uid != '.'"));
      expect(uidFn, contains("uid != '..'"));

      final List<RegExpMatch> matches = RegExp(r"uid\.matches\('([^']+)'\)")
          .allMatches(uidFn)
          .toList();
      expect(matches.length, 2);

      final String forbiddenRaw = matches[0].group(1)!;
      final String reservedRaw = matches[1].group(1)!;
      expect(forbiddenRaw, startsWith('(?s)'));
      expect(forbiddenRaw, contains('[:cntrl:]'));
      expect(forbiddenRaw, contains(r'\\p{Z}'));
      expect(forbiddenRaw, contains(r'\\x{FEFF}'));
      expect(reservedRaw, startsWith('(?s)'));

      final RegExp forbiddenCharsPattern = compileRe2FromCelLiteral(
        forbiddenRaw,
      );
      final RegExp reservedUidPattern = compileRe2FromCelLiteral(reservedRaw);

      // Independently confirm the reserved-UID regex itself catches multi-line __...__.
      expect(reservedUidPattern.hasMatch('__a\nb__'), isTrue);

      bool rulesIsValidUid(String uid) =>
          uid.length >= AppConstants.minIdLength &&
          uid.length <= AppConstants.maxUidLength &&
          uid.trim() == uid &&
          !forbiddenCharsPattern.hasMatch(uid) &&
          uid != '.' &&
          uid != '..' &&
          !reservedUidPattern.hasMatch(uid);

      final List<String> cases = <String>[
        '',
        'a',
        'user_123',
        'firebase-Uid:123.abc+xyz',
        'a' * 128,
        'a' * 129,
        ' abc',
        'abc ',
        '\tabc',
        'abc\n',
        'a b',
        'a\tb',
        'a\rb',
        'a\nb',
        'a\nb\nc',
        'a\r\nb\r\nc',
        '__a\nb__',
        // Non-ASCII Unicode whitespace & BOM parity vectors (RE2 \p{Z} & \x{FEFF}).
        'a\u00a0b',
        'a\u1680b',
        'a\u2000b',
        'a\u2003b',
        'a\u2009b',
        'a\u200ab',
        'a\u2028b',
        'a\u2029b',
        'a\u202fb',
        'a\u205fb',
        'a\u3000b',
        'a\ufeffb',
        '\u00a0abc',
        'abc\u00a0',
        '\u3000',
        '\ufeff',
        '\x00',
        'a\x00b',
        '\x01',
        '\x07',
        '\x08',
        '\x0b',
        '\x0c',
        '\x1b',
        '\x1f',
        'a\x1fb',
        '\x7f',
        'a\x7fb',
        '/',
        'a/b',
        'users/uid',
        '.',
        '..',
        '...',
        'a.b',
        '_',
        '__',
        '___',
        '____',
        '_____',
        '__reserved__',
        '__a__',
        '__leading',
        'trailing__',
        '__leading_',
        '_trailing__',
      ];
      for (final String candidate in cases) {
        expect(
          rulesIsValidUid(candidate),
          DomainValidators.isValidUid(candidate),
          reason: 'Parity mismatch for UID ${jsonEncode(candidate)}',
        );
      }
      // Explicitly verify the RE2 regex itself (independent of trim()) rejects
      // leading/trailing/embedded Unicode separators & BOM.
      for (final String unicodeWs in <String>[
        'a\u00a0b',
        'a\u2003b',
        'a\u2028b',
        'a\u3000b',
        'a\ufeffb',
        '\u00a0abc',
        'abc\u00a0',
        '\u3000',
        '\ufeff',
      ]) {
        expect(
          forbiddenCharsPattern.hasMatch(unicodeWs),
          isTrue,
          reason: 'RE2 pattern must directly reject ${jsonEncode(unicodeWs)}',
        );
      }
    });
  });

  group('storage.rules structural & Zero-PII invariants', () {
    late String rawStorageRules;

    setUpAll(() {
      final File file = File('storage.rules');
      expect(file.existsSync(), isTrue);
      rawStorageRules = file.readAsStringSync();
    });

    test('declares rules_version = 2, service firebase.storage, balanced delimiters, owner-only attachment rules, and deny catch-all', () {
      final List<String> storageLines = rawStorageRules.split('\n');
      expect(storageLines.first.trim(), "rules_version = '2';");
      expect(rawStorageRules, contains('service firebase.storage'));
      expect(
        rawStorageRules,
        contains(
          'match /users/{userId}/vehicles/{vehicleId}/attachments/{attachmentFile}',
        ),
      );
      expect(rawStorageRules, contains('allow create, update: if'));
      expect(rawStorageRules, contains('allow delete: if'));
      expect(rawStorageRules, contains('10 * 1024 * 1024'));
      expect(
        rawStorageRules,
        contains('^(image/(jpeg|png|webp)|application/pdf)\$'),
      );
      expect(
        rawStorageRules,
        contains('match /{allPaths=**} {\n      allow read, write: if false;\n    }'),
      );

      final String codeOnly = storageLines
          .where((String l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(codeOnly, isNot(contains('if true')));
      expect(rawStorageRules.toLowerCase(), isNot(contains('@gmail.com')));
      expect(rawStorageRules.toLowerCase(), isNot(contains('.jks')));
      expect(
        RegExp(r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}')
            .hasMatch(rawStorageRules),
        isFalse,
      );

      int braceDepth = 0;
      int parenDepth = 0;
      for (final String line in storageLines) {
        if (line.trimLeft().startsWith('//')) continue;
        for (int i = 0; i < line.length; i++) {
          final String ch = line[i];
          if (ch == '{') braceDepth++;
          if (ch == '}') braceDepth--;
          if (ch == '(') parenDepth++;
          if (ch == ')') parenDepth--;
          expect(braceDepth, greaterThanOrEqualTo(0));
          expect(parenDepth, greaterThanOrEqualTo(0));
        }
      }
      expect(braceDepth, 0);
      expect(parenDepth, 0);
    });
  });
}
