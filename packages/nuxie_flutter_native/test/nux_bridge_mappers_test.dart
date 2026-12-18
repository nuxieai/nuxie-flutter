import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter_native/src/bridge_mappers.dart';
import 'package:nuxie_flutter_native/src/generated/nuxie_bridge.g.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

void main() {
  group('standalone Nux bridge mappers', () {
    test('maps outcomes for exited, dismissed, and failed', () {
      final exited = fromNuxOutcomeEvent(
        PNuxOutcomeEvent(sessionId: 's1', kind: 'exited'),
      );
      expect(exited.sessionId, 's1');
      expect(exited.outcome, const NuxOutcome.exited());

      final dismissed = fromNuxOutcomeEvent(
        PNuxOutcomeEvent(sessionId: 's2', kind: 'dismissed', reason: 'close'),
      );
      expect(dismissed.outcome, const NuxOutcome.dismissed(reason: 'close'));

      final failed = fromNuxOutcomeEvent(
        PNuxOutcomeEvent(
          sessionId: 's3',
          kind: 'failed',
          errorCode: 'invalidSignature',
          errorMessage: 'bad sig',
        ),
      );
      expect(
        failed.outcome,
        const NuxOutcome.failed(code: 'invalidSignature', message: 'bad sig'),
      );
    });

    test('decodes library-qualified extern call requests with tagged arguments', () {
      final event = fromNuxExternCallRequest(
        PNuxExternCallRequest(
          requestId: 'req-1',
          sessionId: 'sess-1',
          kind: 'source',
          library: 'acme/account',
          name: 'profile',
          awaited: true,
          argumentsJson: encodeNuxValueMap({
            'id': const NuxValue.string('u_1'),
            'ttl': const NuxValue.durationMilliseconds(5000),
          }),
        ),
      );
      expect(event.requestId, 'req-1');
      expect(event.sessionId, 'sess-1');
      expect(event.kind, 'source');
      expect(
        event.call.key,
        const NuxExternKey(library: 'acme/account', name: 'profile'),
      );
      expect(event.call.awaited, isTrue);
      expect(event.call.arguments['id'], const NuxValue.string('u_1'));
      expect(event.call.arguments['ttl'], const NuxValue.durationMilliseconds(5000));
    });

    test('encodes ok, fields, and failure extern results', () {
      final ok = toPigeonExternResult(
        const NuxCallResult.ok(NuxValue.string('ready')),
      );
      expect(ok.kind, 'ok');
      expect(jsonDecode(ok.valueJson!), {'t': 'string', 'v': 'ready'});

      final fields = toPigeonExternResult(
        NuxCallResult.fields([
          const NuxValue.string('alice'),
          NuxValue.number(3),
        ]),
      );
      expect(fields.kind, 'fields');
      expect(jsonDecode(fields.fieldsJson!), [
        {'t': 'string', 'v': 'alice'},
        {'t': 'number', 'v': 3.0},
      ]);

      final failure = toPigeonExternResult(
        const NuxCallResult.failure(
          code: NuxFailureCode.offline,
          reason: 'no_network',
          message: 'Offline',
        ),
      );
      expect(failure.kind, 'failure');
      expect(failure.failureCode, 'offline');
      expect(failure.reason, 'no_network');
      expect(failure.message, 'Offline');
    });

    test('encodes custom store product and entitlement responses', () {
      final found = toPigeonStoreProductResponse(
        const NuxStoreProductResult.ok(
          NuxStoreProduct(
            id: 'pro_annual',
            title: 'Pro Annual',
            price: r'$49.99',
            period: 'year',
            perMonth: r'$4.16',
            owned: true,
            offer: NuxStoreOffer(
              kind: NuxStoreOfferKind.freeTrial,
              period: 'day',
              units: 7,
              periods: 1,
              eligible: true,
            ),
          ),
        ),
      );
      expect(found.found, isTrue);
      expect(found.product?.id, 'pro_annual');
      expect(found.product?.offer?.kind, 'free_trial');

      final missing = toPigeonStoreProductResponse(
        const NuxStoreProductResult.ok(null),
      );
      expect(missing.found, isFalse);
      expect(missing.product, isNull);

      final err = toPigeonStoreProductResponse(
        const NuxStoreProductResult.error(NuxStoreErrorCode.offline, 'Offline'),
      );
      expect(err.found, isFalse);
      expect(err.errorCode, 'offline');

      final hasOk = toPigeonStoreHasResponse(const NuxStoreHasResult.ok(true));
      expect(hasOk.owned, isTrue);
      expect(hasOk.errorCode, isNull);
    });

    test('maps standalone intrinsic size events', () {
      final event = fromNuxIntrinsicSizeEvent(
        PNuxIntrinsicSizeEvent(sessionId: 'sess-inline-1', width: 390, height: 420),
      );
      expect(event.sessionId, 'sess-inline-1');
      expect(event.width, 390.0);
      expect(event.height, 420.0);
    });
  });
}
