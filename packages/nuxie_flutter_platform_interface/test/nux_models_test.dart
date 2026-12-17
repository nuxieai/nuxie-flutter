import 'dart:convert';

import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';
import 'package:test/test.dart';

void main() {
  group('NuxTrustPolicy', () {
    test('serializes all four trust tiers cleanly', () {
      expect(
        const NuxTrustPolicy.appBundle().toWireJson(),
        {'kind': 'app_bundle'},
      );
      expect(
        const NuxTrustPolicy.development(allowLoopbackHttp: false).toWireJson(),
        {'kind': 'development', 'allowLoopbackHttp': false},
      );
      expect(
        const NuxTrustPolicy.unsignedRemoteUnsafe().toWireJson(),
        {'kind': 'unsigned_remote_unsafe'},
      );
      final signed = NuxTrustPolicy.signed(
        publicKeys: const [NuxPublicKey(id: 'k1', key: 'nuxpub1:AAAA')],
        bundleId: 'com.acme.onboarding',
        minimumVersion: 4,
        enforceExpiration: true,
        clockSkewTolerance: const Duration(seconds: 60),
        enforceMonotonicVersion: true,
        watermarkStoragePath: '/tmp/watermarks.json',
        antiRollbackTrustDomain: 'acme-prod',
      );
      expect(signed.toWireJson(), {
        'kind': 'signed',
        'publicKeys': [
          {'id': 'k1', 'key': 'nuxpub1:AAAA'},
        ],
        'bundleId': 'com.acme.onboarding',
        'minimumVersion': 4,
        'enforceExpiration': true,
        'clockSkewToleranceMs': 60000,
        'enforceMonotonicVersion': true,
        'watermarkStoragePath': '/tmp/watermarks.json',
        'antiRollbackTrustDomain': 'acme-prod',
      });
    });

    test('validates signed trust policy invariants', () {
      expect(
        () => NuxTrustPolicy.signed(publicKeys: const [], bundleId: 'a'),
        throwsArgumentError,
      );
      expect(
        () => NuxTrustPolicy.signed(
          publicKeys: List.generate(
            17,
            (i) => NuxPublicKey(id: 'k$i', key: 'nuxpub1:AAAA'),
          ),
          bundleId: 'a',
        ),
        throwsArgumentError,
      );
      expect(
        () => NuxTrustPolicy.signed(
          publicKeys: const [NuxPublicKey(key: 'nuxpub1:AAAA')],
          bundleId: '   ',
        ),
        throwsArgumentError,
      );
      expect(
        () => NuxTrustPolicy.signed(
          publicKeys: const [NuxPublicKey(key: 'nuxpub1:AAAA')],
          bundleId: 'a',
          minimumVersion: 0,
        ),
        throwsArgumentError,
      );
      expect(
        () => NuxTrustPolicy.signed(
          publicKeys: const [NuxPublicKey(key: 'nuxpub1:AAAA')],
          bundleId: 'a',
          clockSkewTolerance: const Duration(seconds: -1),
        ),
        throwsArgumentError,
      );
    });
  });

  group('NuxSource', () {
    test('serializes appBundle, flutterAsset, directory, archive, and remote', () {
      expect(
        const NuxSource.appBundle('welcome.nux').toWireJson(),
        {
          'kind': 'app_bundle',
          'name': 'welcome.nux',
          'trust': {'kind': 'app_bundle'},
        },
      );
      expect(
        const NuxSource.flutterAsset(
          'assets/paywall.nux',
          package: 'acme_ui',
        ).toWireJson(),
        {
          'kind': 'flutter_asset',
          'assetKey': 'assets/paywall.nux',
          'package': 'acme_ui',
          'trust': {'kind': 'app_bundle'},
        },
      );
      expect(
        const NuxSource.directory('/tmp/bundle').toWireJson(),
        {
          'kind': 'directory',
          'path': '/tmp/bundle',
          'trust': {'kind': 'development', 'allowLoopbackHttp': true},
        },
      );
      expect(
        const NuxSource.archive(
          '/tmp/bundle.nux',
          trust: NuxTrustPolicy.development(),
        ).toWireJson(),
        {
          'kind': 'archive',
          'path': '/tmp/bundle.nux',
          'trust': {'kind': 'development', 'allowLoopbackHttp': true},
        },
      );
      final remote = NuxSource.remote(
        Uri.parse('https://cdn.example.com/welcome.nux'),
        trust: NuxTrustPolicy.signed(
          publicKeys: const [NuxPublicKey(id: 'prod', key: 'nuxpub1:AAAA')],
          bundleId: 'welcome',
        ),
        cachePolicy: NuxCachePolicy.networkFirstWithFallback,
      );
      expect(remote.toWireJson()['kind'], 'remote');
      expect(remote.toWireJson()['url'], 'https://cdn.example.com/welcome.nux');
      expect(remote.toWireJson()['cachePolicy'], 'network_first_with_fallback');
    });

    test('rejects invalid remote URI schemes and blank paths', () {
      expect(
        () => NuxSource.remote(
          Uri.parse('file:///tmp/welcome.nux'),
          trust: const NuxTrustPolicy.development(),
        ),
        throwsArgumentError,
      );
      expect(
        () => const NuxSource.appBundle('  ').toWireJson(),
        throwsArgumentError,
      );
    });
  });

  group('NuxValue', () {
    test('round-trips recursive typed values losslessly through tagged JSON', () {
      final values = <String, NuxValue>{
        'nothing': const NuxValue.nullValue(),
        'flag': const NuxValue.bool(true),
        'count': NuxValue.number(42.5),
        'name': const NuxValue.string('Levi'),
        'delay': NuxValue.duration(const Duration(milliseconds: 1500)),
        'when': const NuxValue.momentMilliseconds(1735689600000),
        'items': NuxValue.list([
          const NuxValue.string('a'),
          NuxValue.record({
            'nested': NuxValue.number(7),
            'dur': const NuxValue.durationMilliseconds(250),
          }),
        ]),
      };

      final encoded = encodeNuxValueMap(values);
      final decoded = decodeNuxValueMap(encoded);
      expect(decoded, values);
      expect(decoded['delay'], isA<NuxDurationValue>());
      expect(decoded['when'], isA<NuxMomentValue>());
    });

    test('fromObject converts standard Dart values and rejects non-finite numbers', () {
      final converted = NuxValue.fromObject({
        'ok': true,
        'num': 3,
        'dur': const Duration(seconds: 2),
        'at': DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
        'list': [null, 'x'],
      });
      expect(
        converted,
        NuxValue.record({
          'ok': const NuxValue.bool(true),
          'num': NuxValue.number(3),
          'dur': const NuxValue.durationMilliseconds(2000),
          'at': const NuxValue.momentMilliseconds(1000),
          'list': NuxValue.list([
            const NuxValue.nullValue(),
            const NuxValue.string('x'),
          ]),
        }),
      );
      expect(() => NuxValue.number(double.nan), throwsArgumentError);
      expect(() => NuxValue.number(double.infinity), throwsArgumentError);
    });

    test('enforces max nesting depth on scalar leaves consistently with decoding', () {
      NuxValue nested = const NuxValue.nullValue();
      for (var i = 0; i < NuxValue.maxNestingDepth + 1; i++) {
        nested = NuxValue.list([nested]);
      }
      expect(() => nested.toTaggedJson(), throwsArgumentError);

      NuxValue atLimit = const NuxValue.nullValue();
      for (var i = 0; i < NuxValue.maxNestingDepth; i++) {
        atLimit = NuxValue.list([atLimit]);
      }
      expect(NuxValue.fromTaggedJson(atLimit.toTaggedJson()), atLimit);
    });

    test('NuxSessionStartPayload encodes all standalone config fields', () {
      final payload = NuxSessionStartPayload(
        sessionId: 'sess-1',
        source: const NuxSource.flutterAsset('assets/intro.nux'),
        configuration: NuxConfiguration(
          resources: {'tier': const NuxValue.string('pro')},
          startEvent: 'intro_opened',
          startArguments: {'step': NuxValue.number(1)},
          presentationMode: NuxPresentationMode.inlineOnly,
          colorScheme: NuxColorSchemeMode.dark,
          persistencePath: '/tmp/intro.ckpt',
          useDefaultAppAdapter: false,
          store: const NuxStoreConfig.disabled(),
          sendHandlers: {
            const NuxExternKey(library: 'acme/analytics', name: 'track'):
                (_) => const NuxCallResult.ok(),
          },
          sourceHandlers: {
            const NuxExternKey(name: 'profile'): (_) =>
                const NuxCallResult.ok(NuxValue.string('ok')),
          },
        ),
      );
      final decoded = jsonDecode(payload.toWireJsonString()) as Map<String, dynamic>;
      expect(decoded['sessionId'], 'sess-1');
      expect(decoded['presentationMode'], 'inline_only');
      expect(decoded['colorScheme'], 'dark');
      expect(decoded['useDefaultAppAdapter'], false);
      expect(decoded['storeMode'], 'disabled');
      expect(decoded['sendKeys'], [
        {'library': 'acme/analytics', 'name': 'track'},
      ]);
      expect(decoded['sourceKeys'], [
        {'name': 'profile'},
      ]);
    });
  });
}
