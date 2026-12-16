import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter_native/src/bridge_mappers.dart';
import 'package:nuxie_flutter_native/src/generated/nuxie_bridge.g.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

void main() {
  group('bridge mappers', () {
    test('configure request contains only customer-owned options', () {
      final request = toConfigureRequest(
        apiKey: 'NX_TEST',
        session: 'test',
        wrapperVersion: '0.11.0',
        usingPurchaseController: true,
        options: const NuxieConfiguration(
          apiKeys: NuxieApiKeys(ios: 'ios', android: 'android'),
          environment: NuxieEnvironment.development,
          logLevel: NuxieLogLevel.verbose,
          experiencesEnabled: false,
          billing: NuxieBilling.native(handling: PurchaseHandlingMode.observer),
        ),
      );

      expect(request.apiKey, 'NX_TEST');
      expect(request.wrapperVersion, '0.11.0');
      expect(request.usingPurchaseController, isTrue);
      expect(request.environment, 'development');
      expect(request.logLevel, 'verbose');
      expect(request.experiencesEnabled, isFalse);
      expect(request.purchaseHandlingMode, 'observer');
    });

    test('FeatureAccess mapping preserves metered balance and timestamps', () {
      final access = fromFeatureAccess(
        PFeatureAccess(
          featureId: 'credits',
          allowed: true,
          isMetered: true,
          unlimited: false,
          balance: 8,
          endsAtMs: 1700000000000,
          staleAtMs: 1700000060000,
        ),
      );

      expect(access.featureId, 'credits');
      expect(access.allowed, isTrue);
      expect(access.isMetered, isTrue);
      expect(access.unlimited, isFalse);
      expect(access.balance, 8);
      expect(access.endsAtMs, 1700000000000);
      expect(access.staleAtMs, 1700000060000);
    });

    test('SpendResult mapping preserves authoritative outcome', () {
      final result = fromSpendResult(
        PSpendResult(
          featureId: 'credits',
          operation: 'op-1',
          amount: 2,
          spent: true,
          reason: null,
          balance: 6,
          unlimited: false,
        ),
      );

      expect(result.featureId, 'credits');
      expect(result.operation, 'op-1');
      expect(result.amount, 2);
      expect(result.spent, isTrue);
      expect(result.reason, isNull);
      expect(result.balance, 6);
      expect(result.unlimited, isFalse);
    });

    test('App Action mapping is lossless', () {
      final action = fromAppAction(
        PAppAction(
          name: 'open_settings',
          payload: <String?, Object?>{'tab': 'billing'},
          experience: PExperienceRef(
            experienceId: 'experience-1',
            experienceVersion: 'version-1',
          ),
        ),
      );

      expect(action.name, 'open_settings');
      expect(action.payload?['tab'], 'billing');
      expect(action.experience.experienceId, 'experience-1');
      expect(action.experience.experienceVersion, 'version-1');
    });

    test('commerce results use canonical variants', () {
      expect(toPurchaseResult(const PurchaseResult.pending()).type, 'pending');
      expect(
        toRestoreResult(const RestoreResult.noPurchases()).type,
        'no_purchases',
      );
    });
  });
}
