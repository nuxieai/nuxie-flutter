import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter_native/src/bridge_mappers.dart';
import 'package:nuxie_flutter_native/src/generated/nuxie_bridge.g.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

void main() {
  final actions =
      jsonDecode(File('test/fixtures/app-action.json').readAsStringSync())
          as Map;
  for (final vector in actions['vectors'] as List) {
    test('native App Action fixture: ${vector['name']}', () {
      final expected = vector['expect'] as Map;
      final experience = expected['experience'] as Map;
      final result = fromAppAction(
        PAppAction(
          name: expected['name'] as String,
          payload: (expected['payload'] as Map?)?.cast<String?, Object?>(),
          experience: PExperienceRef(
            experienceId: experience['experienceId'] as String,
            experienceVersion: experience['experienceVersion'] as String?,
          ),
        ),
      );
      expect(result.name, expected['name']);
      expect(result.payload, expected['payload']);
      expect(result.experience.experienceId, experience['experienceId']);
      expect(
        result.experience.experienceVersion,
        experience['experienceVersion'],
      );
    });
  }
  test('spend receipt requires feature, operation, and outcome fields', () {
    for (final missingFeature in [true, false]) {
      expect(
        () => fromSpendResult(
          PSpendResult(
            featureId: missingFeature ? null : 'credits',
            operation: missingFeature ? 'op-1' : null,
            amount: 1,
            spent: true,
            balance: 0,
            unlimited: false,
          ),
        ),
        throwsA(isA<NuxieException>()),
      );
    }
  });
  test('spend receipt preserves refusal reason on unsuccessful spend', () {
    final result = fromSpendResult(
      PSpendResult(
        featureId: 'credits',
        operation: 'op-2',
        amount: 5,
        spent: false,
        reason: 'not_enough',
        balance: 2,
        unlimited: false,
      ),
    );
    expect(result.spent, isFalse);
    expect(result.reason, 'not_enough');
    expect(result.balance, 2);
  });
  test('malformed snapshot cannot masquerade as denied ready state', () {
    expect(
      () => fromFeatureSnapshot(
        PFeatureSnapshot(
          session: 's',
          revision: 1,
          identityGeneration: 0,
          state: 'ready',
          all: {'credits': PFeatureAccess(featureId: 'credits')},
        ),
      ),
      throwsA(isA<NuxieException>()),
    );
  });
  test('checkout context retains exact plan and eligibility token', () {
    final product = fromPurchaseRequest(
      PPurchaseRequest(
        requestId: 'internal',
        platform: 'ios',
        productId: 'nuxie-product',
        storeProductId: 'store-product',
        timestampMs: 1,
        billingPlan: 'upFront',
        eligibilityJws: 'opaque-test-token',
        placementId: 'placement',
        introductoryTerms: PIntroductoryTerms(
          price: 'Free',
          period: 'week',
          periodCount: 1,
          cycles: 2,
          paymentMode: 'freeTrial',
          displayDuration: '2 weeks',
        ),
      ),
    ).product;
    expect(product.eligibilityJws, 'opaque-test-token');
    expect(product.billingPlan, 'upFront');
    expect(product.introductoryTerms?.cycles, 2);
    expect(product.placementId, 'placement');
  });
}
