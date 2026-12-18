import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

Map<String, dynamic> _loadFixtures() {
  final file = File('test/fixtures/nux-bridge-conformance.json');
  if (!file.existsSync()) {
    throw StateError(
      'Canonical conformance fixture must exist at ${file.path}.',
    );
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

NuxTrustPolicy _trustPolicyFromFixture(Map<String, dynamic> wire) {
  final kind = wire['kind'] as String?;
  switch (kind) {
    case 'app_bundle':
      return const NuxTrustPolicy.appBundle();
    case 'development':
      return NuxTrustPolicy.development(
        allowLoopbackHttp: (wire['allowLoopbackHttp'] as bool?) ?? true,
      );
    case 'unsigned_remote_unsafe':
      return const NuxTrustPolicy.unsignedRemoteUnsafe();
    case 'signed':
      final rawKeys = (wire['publicKeys'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>();
      final keys = [
        for (final entry in rawKeys)
          NuxPublicKey(
            id: entry['id'] as String?,
            key: entry['key'] as String? ?? '',
          ),
      ];
      return NuxTrustPolicy.signed(
        publicKeys: keys,
        bundleId: wire['bundleId'] as String? ?? '',
        minimumVersion: (wire['minimumVersion'] as num?)?.toInt(),
        enforceExpiration: (wire['enforceExpiration'] as bool?) ?? true,
        clockSkewTolerance: Duration(
          milliseconds: (wire['clockSkewToleranceMs'] as num?)?.toInt() ?? 300000,
        ),
        enforceMonotonicVersion:
            (wire['enforceMonotonicVersion'] as bool?) ?? false,
        watermarkStoragePath: wire['watermarkStoragePath'] as String?,
        antiRollbackTrustDomain: wire['antiRollbackTrustDomain'] as String?,
      );
    default:
      throw ArgumentError('Unsupported trust policy kind: $kind');
  }
}

NuxCachePolicy _cachePolicyFromWire(String wire) =>
    NuxCachePolicy.values.firstWhere((policy) => policy.wireValue == wire);

NuxSource _sourceFromFixture(Map<String, dynamic> wire) {
  final kind = wire['kind'] as String?;
  switch (kind) {
    case 'app_bundle':
      return NuxSource.appBundle(wire['name'] as String? ?? '');
    case 'archive':
      return NuxSource.archive(
        wire['path'] as String? ?? '',
        trust: _trustPolicyFromFixture(wire['trust'] as Map<String, dynamic>),
      );
    case 'directory':
      return NuxSource.directory(
        wire['path'] as String? ?? '',
        trust: _trustPolicyFromFixture(wire['trust'] as Map<String, dynamic>),
      );
    case 'remote':
      return NuxSource.remote(
        Uri.parse(wire['url'] as String? ?? ''),
        trust: _trustPolicyFromFixture(wire['trust'] as Map<String, dynamic>),
        cachePolicy: _cachePolicyFromWire(
          wire['cachePolicy'] as String? ?? 'cache_first_then_refresh',
        ),
      );
    default:
      throw ArgumentError('Unsupported source kind: $kind');
  }
}

void main() {
  final fixtures = _loadFixtures();

  group('nux-bridge-conformance: schema metadata', () {
    test('matches canonical standalone bridge wire v1 contract', () {
      expect(fixtures['schemaVersion'], 1);
      expect(fixtures['contract'], 'nux-standalone-bridge-wire-v1');
    });
  });

  group('nux-bridge-conformance: nuxSource', () {
    final sourceSection = fixtures['nuxSource'] as Map<String, dynamic>;
    final validVectors =
        (sourceSection['valid'] as List<dynamic>).cast<Map<String, dynamic>>();

    for (final vector in validVectors) {
      test('encodes valid source vector: ${vector['id']}', () {
        final wire = vector['wire'] as Map<String, dynamic>;
        final source = _sourceFromFixture(wire);
        final encoded = source.toWireJson();
        expect(encoded['kind'], vector['expectedKind']);
        if (wire.containsKey('name')) {
          expect(encoded['name'], wire['name']);
        }
        if (wire.containsKey('path')) {
          expect(encoded['path'], wire['path']);
        }
        if (wire.containsKey('url')) {
          expect(encoded['url'], wire['url']);
        }
        if (wire.containsKey('cachePolicy')) {
          expect(encoded['cachePolicy'], wire['cachePolicy']);
        }
        if (wire.containsKey('trust')) {
          final expectedTrust = wire['trust'] as Map<String, dynamic>;
          final encodedTrust = encoded['trust'] as Map<String, Object?>;
          expect(encodedTrust['kind'], expectedTrust['kind']);
          if (expectedTrust['kind'] == 'signed') {
            expect(encodedTrust['bundleId'], expectedTrust['bundleId']);
            expect(encodedTrust['publicKeys'], expectedTrust['publicKeys']);
            if (expectedTrust.containsKey('minimumVersion')) {
              expect(
                encodedTrust['minimumVersion'],
                expectedTrust['minimumVersion'],
              );
            }
            if (expectedTrust.containsKey('antiRollbackTrustDomain')) {
              expect(
                encodedTrust['antiRollbackTrustDomain'],
                expectedTrust['antiRollbackTrustDomain'],
              );
            }
            if (expectedTrust.containsKey('watermarkStoragePath')) {
              expect(
                encodedTrust['watermarkStoragePath'],
                expectedTrust['watermarkStoragePath'],
              );
            }
          }
        }
      });
    }

    test('rejects invalid client-side source invariants', () {
      expect(
        () => const NuxSource.appBundle('').toWireJson(),
        throwsArgumentError,
      );
      expect(
        () => const NuxSource.directory('').toWireJson(),
        throwsArgumentError,
      );
      expect(
        () => NuxSource.remote(
          Uri.parse(''),
          trust: const NuxTrustPolicy.development(),
        ),
        throwsArgumentError,
      );
    });
  });

  group('nux-bridge-conformance: nuxTrustPolicy', () {
    final section = fixtures['nuxTrustPolicy'] as Map<String, dynamic>;
    final validVectors =
        (section['valid'] as List<dynamic>).cast<Map<String, dynamic>>();

    for (final vector in validVectors) {
      test('encodes valid trust policy: ${vector['id']}', () {
        final wire = vector['wire'] as Map<String, dynamic>;
        final policy = _trustPolicyFromFixture(wire);
        final encoded = policy.toWireJson();
        expect(encoded['kind'], vector['expectedKind']);
        if (wire['kind'] == 'development' &&
            wire.containsKey('allowLoopbackHttp')) {
          expect(encoded['allowLoopbackHttp'], wire['allowLoopbackHttp']);
        }
        if (wire['kind'] == 'signed') {
          expect(encoded['bundleId'], wire['bundleId']);
          expect(encoded['publicKeys'], wire['publicKeys']);
          if (wire.containsKey('antiRollbackTrustDomain')) {
            expect(
              encoded['antiRollbackTrustDomain'],
              wire['antiRollbackTrustDomain'],
            );
          }
        }
      });
    }

    test('rejects invalid signed trust policy invariants', () {
      final testKey =
          ((fixtures['testKeys'] as Map<String, dynamic>)['ed25519Rfc8032Vector1']
              as Map<String, dynamic>)['nuxpub'] as String;
      expect(
        () => NuxTrustPolicy.signed(publicKeys: const [], bundleId: 'com.app'),
        throwsArgumentError,
      );
      expect(
        () => NuxTrustPolicy.signed(
          publicKeys: [NuxPublicKey(key: testKey)],
          bundleId: '   ',
        ),
        throwsArgumentError,
      );
      expect(
        () => NuxTrustPolicy.signed(
          publicKeys: [NuxPublicKey(key: testKey)],
          bundleId: 'com.app',
          minimumVersion: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('nux-bridge-conformance: enums', () {
    test('nuxCachePolicy matches all valid wire values and rejects invalid', () {
      final section = fixtures['nuxCachePolicy'] as Map<String, dynamic>;
      final valid = (section['valid'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map((e) => e['wire'] as String)
          .toList();
      final known = NuxCachePolicy.values.map((e) => e.wireValue).toSet();
      expect(known, containsAll(valid));
      for (final invalid in (section['invalid'] as List<dynamic>)
          .cast<Map<String, dynamic>>()) {
        expect(known, isNot(contains(invalid['wire'])));
      }
    });

    test(
      'nuxPresentationMode matches all valid wire values and rejects invalid',
      () {
        final section =
            fixtures['nuxPresentationMode'] as Map<String, dynamic>;
        final valid = (section['valid'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map((e) => e['wire'] as String)
            .toList();
        final known =
            NuxPresentationMode.values.map((e) => e.wireValue).toSet();
        expect(known, containsAll(valid));
        for (final invalid in (section['invalid'] as List<dynamic>)
            .cast<Map<String, dynamic>>()) {
          expect(known, isNot(contains(invalid['wire'])));
        }
      },
    );

    test(
      'nuxColorSchemeMode matches all valid wire values and rejects invalid',
      () {
        final section = fixtures['nuxColorSchemeMode'] as Map<String, dynamic>;
        final valid = (section['valid'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map((e) => e['wire'] as String)
            .toList();
        final known = NuxColorSchemeMode.values.map((e) => e.wireValue).toSet();
        expect(known, containsAll(valid));
        for (final invalid in (section['invalid'] as List<dynamic>)
            .cast<Map<String, dynamic>>()) {
          expect(known, isNot(contains(invalid['wire'])));
        }
      },
    );

    test('nuxStorePurchaseStatus matches canonical tokens and rejects typos', () {
      final section =
          fixtures['nuxStorePurchaseStatus'] as Map<String, dynamic>;
      final valid = (section['valid'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map((e) => e['wire'] as String)
          .toList();
      final known =
          NuxStorePurchaseStatus.values.map((e) => e.wireValue).toSet();
      expect(known, containsAll(valid));
      for (final fallback in (section['fallbackToFailed'] as List<dynamic>)
          .cast<Map<String, dynamic>>()) {
        expect(known, isNot(contains(fallback['wire'])));
      }
    });
  });

  group('nux-bridge-conformance: nuxValue', () {
    final section = fixtures['nuxValue'] as Map<String, dynamic>;
    final validVectors =
        (section['valid'] as List<dynamic>).cast<Map<String, dynamic>>();
    final invalidVectors =
        (section['invalid'] as List<dynamic>).cast<Map<String, dynamic>>();

    for (final vector in validVectors) {
      test('round-trips valid tagged value: ${vector['id']}', () {
        final wire = vector['wire'] as Map<String, dynamic>;
        final decoded = NuxValue.fromTaggedJson(wire);
        final reencoded = decoded.toTaggedJson();
        expect(reencoded, equals(wire));

        final mapJson = encodeNuxValueMap({'value': decoded});
        final roundTrippedMap = decodeNuxValueMap(mapJson);
        expect(roundTrippedMap['value'], equals(decoded));
      });
    }

    for (final vector in invalidVectors) {
      final id = vector['id'] as String;
      final limit = (vector['maxDepthLimit'] as num?)?.toInt();
      if (limit != null && limit < NuxValue.maxNestingDepth) {
        test('accepts depth ${vector['nestingDepth']} under Flutter 64-level limit: $id', () {
          expect(
            () => NuxValue.fromTaggedJson(vector['wire']),
            returnsNormally,
          );
        });
      } else {
        test('rejects invalid tagged value: $id', () {
          expect(
            () => NuxValue.fromTaggedJson(vector['wire']),
            throwsFormatException,
          );
        });
      }
    }
  });

  group('nux-bridge-conformance: extern results, store & event envelopes', () {
    test('all nuxExternResult failure codes exist in NuxFailureCode', () {
      final section = fixtures['nuxExternResult'] as Map<String, dynamic>;
      final failureCodes = NuxFailureCode.values.map((e) => e.wireValue).toSet();
      for (final vector
          in (section['valid'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        final expectedCode = vector['expectedFailureCode'] as String?;
        if (expectedCode != null) {
          expect(failureCodes, contains(expectedCode));
        }
      }
    });

    test('all nuxStoreProduct offer kinds & error codes match Dart enums', () {
      final section = fixtures['nuxStoreProduct'] as Map<String, dynamic>;
      final offerKinds = NuxStoreOfferKind.values.map((e) => e.wireValue).toSet();
      for (final vector
          in (section['valid'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        final product = (vector['wire'] as Map<String, dynamic>)['product']
            as Map<String, dynamic>?;
        final offer = product?['offer'] as Map<String, dynamic>?;
        if (offer != null) {
          expect(offerKinds, contains(offer['kind']));
        }
      }
      final errorCodes = NuxStoreErrorCode.values.map((e) => e.name).toSet();
      for (final vector
          in (section['errors'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        expect(errorCodes, contains(vector['expectedStoreError']));
      }
    });

    test('decodes all eventEnvelopes nuxExternCall arguments cleanly', () {
      final envelopes = fixtures['eventEnvelopes'] as Map<String, dynamic>;
      for (final vector in (envelopes['nuxExternCall'] as List<dynamic>)
          .cast<Map<String, dynamic>>()) {
        final payload = (vector['envelope'] as Map<String, dynamic>)['payload']
            as Map<String, dynamic>;
        final args = decodeNuxValueMap(jsonEncode(payload['arguments']));
        final call = NuxExternCall(
          library: payload['library'] as String?,
          name: payload['name'] as String,
          awaited: payload['awaited'] as bool,
          arguments: args,
        );
        expect(call.name, payload['name']);
        expect(call.library, payload['library']);
        expect(call.awaited, payload['awaited']);
        expect(
          jsonDecode(encodeNuxValueMap(call.arguments)),
          equals(payload['arguments']),
        );
      }
    });

    test('validates eventEnvelopes nuxIntrinsicSize payloads', () {
      final envelopes = fixtures['eventEnvelopes'] as Map<String, dynamic>;
      for (final vector in (envelopes['nuxIntrinsicSize'] as List<dynamic>)
          .cast<Map<String, dynamic>>()) {
        final payload = (vector['envelope'] as Map<String, dynamic>)['payload']
            as Map<String, dynamic>;
        final event = NuxIntrinsicSizeEvent(
          sessionId: payload['sessionId'] as String,
          width: (payload['width'] as num).toDouble(),
          height: (payload['height'] as num).toDouble(),
        );
        expect(event.sessionId, payload['sessionId']);
        expect(event.width, (payload['width'] as num).toDouble());
        expect(event.height, (payload['height'] as num).toDouble());
      }
    });
  });
}
