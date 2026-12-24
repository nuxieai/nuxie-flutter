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
        wrapperVersion: '0.15.0',
        usingPurchaseController: true,
        options: const NuxieConfiguration(
          apiKeys: NuxieApiKeys(ios: 'ios', android: 'android'),
          environment: NuxieEnvironment.development,
          logLevel: NuxieLogLevel.verbose,
          experiencesEnabled: false,
          previewMode: NuxiePreviewMode.enabled,
          previewOverlayEnabled: false,
          previewUrlScheme: 'stillwater',
          billing: NuxieBilling.native(handling: PurchaseHandlingMode.observer),
        ),
      );

      expect(request.apiKey, 'NX_TEST');
      expect(request.wrapperVersion, '0.15.0');
      expect(request.usingPurchaseController, isTrue);
      expect(request.environment, 'development');
      expect(request.logLevel, 'verbose');
      expect(request.experiencesEnabled, isFalse);
      expect(request.previewMode, 'enabled');
      expect(request.previewOverlayEnabled, isFalse);
      expect(request.previewUrlScheme, 'stillwater');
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

    test('WebClaimRedemptionResult, WebSession, and WebSessionStatus mappers round-trip', () {
      final claim = fromWebClaimRedemptionResult(
        PWebClaimRedemptionResult(
          status: 'redeemed',
          outcome: 'merged',
          kind: 'web_session_return',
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
          customerPropertiesJson: '{"plan":"yearly","nested":{"step":3}}',
          webContext: PWebClaimContext(
            experienceId: 'exp_1',
            productId: 'prod_1',
            returnScreen: 'welcome',
            quizAnswers: <String?, Object?>{'goal': 'sleep'},
            attribution: <String?, String?>{'utm_source': 'ig'},
            values: <String?, Object?>{'trial': true},
          ),
          authoredExperienceId: 'auth_exp_1',
          returnRoute: 'post_checkout',
          returnParams: <String?, String?>{'tier': 'pro'},
          returnMode: 'replace',
          persistedStateJson: '{"selected":"annual","count":2}',
          sessionId: 'wss_1',
          cancelled: false,
        ),
      );

      expect(claim.isWebSessionReturn, isTrue);
      expect(claim.personId, 'per_1');
      expect(claim.verifiedEmail, 'a@b.com');
      expect(claim.stripeCustomerId, 'cus_1');
      expect(claim.entitlements['pro'], isTrue);
      expect(claim.features['pro']?.balance, 5);
      expect(claim.customerProperties['plan'], 'yearly');
      expect(
        (claim.customerProperties['nested'] as Map<String, dynamic>)['step'],
        3,
      );
      expect(claim.webContext?.quizAnswers['goal'], 'sleep');
      expect(claim.webContext?.attribution['utm_source'], 'ig');
      expect(claim.authoredExperienceId, 'auth_exp_1');
      expect(claim.returnRoute, 'post_checkout');
      expect(claim.returnParams?['tier'], 'pro');
      expect(claim.returnMode, WebReturnMode.replace);
      expect(claim.persistedState?['selected'], 'annual');
      expect(claim.persistedState?['count'], 2);
      expect(claim.sessionId, 'wss_1');
      expect(claim.cancelled, isFalse);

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
      expect(event.value.isWebSessionReturn, isFalse);

      final sessionReq = toWebSessionRequest(
        WebSessionRequest(
          authoredExperienceId: 'auth_exp_1',
          experienceId: 'exp_1',
          experienceVersionId: 'ver_1',
          targetRoute: 'checkout',
          targetParams: const {'plan': 'yearly'},
          targetQuery: 'coupon=SAVE20',
          persistedState: const {'step': 2, 'tags': ['a', 'b']},
          productId: 'price_1',
          locale: 'en-US',
          customerEmail: 'a@b.com',
        ),
      );
      expect(sessionReq.authoredExperienceId, 'auth_exp_1');
      expect(sessionReq.experienceId, 'exp_1');
      expect(sessionReq.experienceVersionId, 'ver_1');
      expect(sessionReq.targetRoute, 'checkout');
      expect(sessionReq.targetParams?['plan'], 'yearly');
      expect(sessionReq.targetQuery, 'coupon=SAVE20');
      expect(sessionReq.persistedStateJson, '{"step":2,"tags":["a","b"]}');
      expect(sessionReq.productId, 'price_1');
      expect(sessionReq.locale, 'en-US');
      expect(sessionReq.customerEmail, 'a@b.com');

      final session = fromWebSession(
        PWebSession(
          sessionId: 'wss_1',
          sessionUrl: 'https://calm.nuxie.app/s/tok_1',
          expiresAtMs: 1800000000000,
          precreatedStripeSessionId: 'cs_test_1',
        ),
      );
      final encoded = toWebSession(session);
      expect(encoded.sessionId, 'wss_1');
      expect(encoded.sessionUrl, 'https://calm.nuxie.app/s/tok_1');
      expect(encoded.expiresAtMs, 1800000000000);
      expect(encoded.precreatedStripeSessionId, 'cs_test_1');

      final status = fromWebSessionStatus(
        PWebSessionStatus(
          sessionId: 'wss_1',
          status: 'completed',
          authoredExperienceId: 'auth_exp_1',
          targetRoute: 'checkout',
          returnRoute: 'welcome',
          returnParams: <String?, String?>{'from': 'web'},
          returnMode: 'go',
          persistedStateJson: '{"done":true}',
          claimToken: 'clm_123',
          completedAtMs: 1799999990000,
          expiresAtMs: 1800000000000,
        ),
      );
      expect(status.sessionId, 'wss_1');
      expect(status.status, WebSessionLifecycleStatus.completed);
      expect(status.authoredExperienceId, 'auth_exp_1');
      expect(status.targetRoute, 'checkout');
      expect(status.returnRoute, 'welcome');
      expect(status.returnParams?['from'], 'web');
      expect(status.returnMode, WebReturnMode.go);
      expect(status.persistedState?['done'], isTrue);
      expect(status.claimToken, 'clm_123');
      expect(status.completedAtMs, 1799999990000);
      expect(status.expiresAtMs, 1800000000000);

      final failure = fromWebClaimFailureEvent(
        PWebClaimFailureEvent(
          session: 'sess_1',
          identityGeneration: 5,
          code: 'claim_expired',
          message: 'Claim expired',
          statusCode: 410,
          manageUrl: 'https://demo.nuxie.app/manage',
          retryAfterMs: 3000,
          isRetryable: false,
        ),
      );
      expect(failure.session, 'sess_1');
      expect(failure.identityGeneration, 5);
      expect(failure.error.code, 'claim_expired');
      expect(failure.error.statusCode, 410);
      expect(failure.error.manageUrl, 'https://demo.nuxie.app/manage');
      expect(failure.error.retryAfterMs, 3000);
      expect(failure.error.isRetryable, isFalse);
    });

    test('PreviewSession, PreviewSessionState, and DeepLinkResult mappers round-trip', () {
      final rawSession = PPreviewSession(
        sessionId: 'ps_123',
        targetKind: 'draft',
        draftId: 'draft_1',
        draftName: 'Onboarding Refresh',
        draftSlug: 'onboarding-refresh',
        targetReleaseId: null,
        pinMode: 'follow_head',
        buildId: 'build_1',
        stateGeneration: 2,
        clockOffsetSecs: 3600,
        expiresAtMs: 1800003600000,
        initialExperienceId: 'exp_welcome',
        lastPushedExperienceId: 'exp_paywall',
        pushSeq: 3,
        deviceName: 'Pixel 9',
        namespace: 'ps:ps_123_g2',
      );

      final session = fromPreviewSession(rawSession);
      expect(session.sessionId, 'ps_123');
      expect(session.isDraftPreview, isTrue);
      expect(session.isProductionPreview, isFalse);
      expect(session.pinMode, PreviewPinMode.followHead);
      expect(session.stateGeneration, 2);
      expect(session.clockOffsetSecs, 3600);
      expect(session.pushSeq, 3);
      expect(session.namespace, 'ps:ps_123_g2');

      final activeEvent = fromPreviewSessionStateEvent(
        PPreviewSessionStateEvent(
          session: 'sess_1',
          state: PPreviewSessionState(status: 'active', session: rawSession),
        ),
      );
      expect(activeEvent.session, 'sess_1');
      expect(activeEvent.value, isA<PreviewSessionActive>());
      expect(activeEvent.value.session, session);

      final ended = fromPreviewSessionState(
        PPreviewSessionState(
          status: 'ended',
          session: rawSession,
          reason: 'draft_published',
          message: 'The previewed Draft has been published.',
        ),
      );
      expect(ended, isA<PreviewSessionEnded>());
      expect((ended as PreviewSessionEnded).reason, 'draft_published');

      final previewLink = fromDeepLinkResult(
        PDeepLinkResult(kind: 'preview', previewSession: rawSession),
      );
      expect(previewLink, PreviewDeepLinkResult(session));

      final webClaimLink = fromDeepLinkResult(
        PDeepLinkResult(
          kind: 'webClaim',
          webClaim: PWebClaimRedemptionResult(
            status: 'redeemed',
            outcome: 'same_person',
            kind: 'web_claim',
          ),
        ),
      );
      expect(webClaimLink, isA<WebClaimDeepLinkResult>());
      expect((webClaimLink as WebClaimDeepLinkResult).webClaim.status, 'redeemed');
    });
  });
}
