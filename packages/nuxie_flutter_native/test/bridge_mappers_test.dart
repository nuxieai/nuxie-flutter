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

    test('configure request maps webCheckoutRouting', () {
      final request = toConfigureRequest(
        apiKey: 'NX_TEST',
        session: 'test',
        wrapperVersion: '0.11.0',
        usingPurchaseController: false,
        options: const NuxieConfiguration(
          apiKeys: NuxieApiKeys(ios: 'ios', android: 'android'),
          webCheckoutRouting: WebCheckoutRouting.preferWebBreakout,
        ),
      );
      expect(request.webCheckoutRouting, 'prefer_web_breakout');
    });

    test('WebClaimRedemptionResult and WebBreakoutSession mappers round-trip', () {
      final claim = fromWebClaimRedemptionResult(
        PWebClaimRedemptionResult(
          status: 'redeemed',
          outcome: 'merged',
          kind: 'breakout_return',
          personId: 'per_1',
          verifiedEmail: 'a@b.com',
          stripeCustomerId: 'cus_1',
          entitlements: <String?, bool?>{'pro': true},
          features: <String?, PWebClaimFeatureAccess?>{
            'pro': PWebClaimFeatureAccess(
              active: true,
              unlimited: false,
              balance: 5,
              endsAtMs: 1800000000000,
            ),
          },
          webContext: PWebClaimContext(
            experienceId: 'exp_1',
            productId: 'prod_1',
            returnScreen: 'welcome',
            quizAnswers: <String?, Object?>{'goal': 'sleep'},
            attribution: <String?, String?>{'utm_source': 'ig'},
            values: <String?, Object?>{'trial': true},
          ),
          breakoutId: 'brk_1',
        ),
      );

      expect(claim.isBreakoutReturn, isTrue);
      expect(claim.personId, 'per_1');
      expect(claim.verifiedEmail, 'a@b.com');
      expect(claim.stripeCustomerId, 'cus_1');
      expect(claim.entitlements['pro'], isTrue);
      expect(claim.features['pro']?.balance, 5);
      expect(claim.webContext?.quizAnswers['goal'], 'sleep');
      expect(claim.webContext?.attribution['utm_source'], 'ig');
      expect(claim.breakoutId, 'brk_1');

      final event = fromWebClaimRedemptionEvent(
        PWebClaimRedemptionEvent(
          session: 'sess_1',
          identityGeneration: 4,
          result: PWebClaimRedemptionResult(
            status: 'redeemed',
            outcome: 'same_person',
            kind: 'web_claim',
          ),
        ),
      );
      expect(event.session, 'sess_1');
      expect(event.identityGeneration, 4);
      expect(event.value.status, 'redeemed');

      final breakoutReq = toWebBreakoutRequest(
        WebBreakoutRequest(
          experienceId: 'exp_1',
          productId: 'price_1',
          locale: 'en-US',
          screenState: const <String, Object>{'step': 2},
        ),
      );
      expect(breakoutReq.experienceId, 'exp_1');
      expect(breakoutReq.productId, 'price_1');
      expect(breakoutReq.locale, 'en-US');
      expect(breakoutReq.screenState?['step'], 2);

      final session = fromWebBreakoutSession(
        PWebBreakoutSession(
          breakoutId: 'brk_1',
          entryUrl: 'https://calm.nuxie.app/b/entry',
          expiresAtMs: 1800000000000,
        ),
      );
      final encoded = toWebBreakoutSession(session);
      expect(encoded.breakoutId, 'brk_1');
      expect(encoded.entryUrl, 'https://calm.nuxie.app/b/entry');
      expect(encoded.expiresAtMs, 1800000000000);
    });
  });
}
