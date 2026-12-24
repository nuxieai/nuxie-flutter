import 'package:flutter_test/flutter_test.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

void main() {
  test(
    'Feature snapshots are immutable and preserve readiness with no features',
    () {
      final values = <String, FeatureAccess>{};
      final snapshot = NuxieFeatureSnapshot(
        state: FeatureState.ready,
        all: values,
      );
      values['later'] = const FeatureAccess(
        featureId: 'later',
        allowed: true,
        unlimited: true,
      );
      expect(snapshot.all, isEmpty);
      expect(snapshot.state, FeatureState.ready);
      expect(() => snapshot.all.clear(), throwsUnsupportedError);
    },
  );
  test('FeatureAccess affordability and balance helpers reflect Sync semantics', () {
    const metered = FeatureAccess(
      featureId: 'credits',
      allowed: true,
      isMetered: true,
      unlimited: false,
      balance: 3,
    );
    expect(metered.hasAccess, isTrue);
    expect(metered.hasBalance, isTrue);
    expect(metered.canAfford(3), isTrue);
    expect(metered.canAfford(4), isFalse);

    const boolean = FeatureAccess(featureId: 'pro', allowed: true);
    expect(boolean.hasAccess, isTrue);
    expect(boolean.canAfford(10), isTrue);
  });
  test('configuration compares native ownership and controller identity', () {
    const keys = NuxieApiKeys(ios: 'ios', android: 'android');
    const native = NuxieConfiguration(apiKeys: keys);
    const observer = NuxieConfiguration(
      apiKeys: keys,
      billing: NuxieBilling.native(handling: PurchaseHandlingMode.observer),
    );
    const noExperiences = NuxieConfiguration(
      apiKeys: keys,
      experiencesEnabled: false,
    );
    const previewDisabled = NuxieConfiguration(
      apiKeys: keys,
      previewMode: NuxiePreviewMode.disabled,
      previewOverlayEnabled: false,
      previewUrlScheme: 'stillwater',
    );
    expect(native.equivalentTo(const NuxieConfiguration(apiKeys: keys)), true);
    expect(native.equivalentTo(observer), false);
    expect(native.equivalentTo(noExperiences), false);
    expect(native.equivalentTo(previewDisabled), false);
    expect(
      previewDisabled.equivalentTo(
        const NuxieConfiguration(
          apiKeys: keys,
          previewMode: NuxiePreviewMode.disabled,
          previewOverlayEnabled: false,
          previewUrlScheme: 'stillwater',
        ),
      ),
      true,
    );
  });
  test('Web Surface Session models deep-freeze state and bound nesting depth', () {
    final nested = <String, Object?>{'step': 2, 'tags': ['a']};
    final request = WebSessionRequest(
      authoredExperienceId: 'exp_onboarding',
      targetRoute: 'checkout',
      targetParams: {'plan': 'yearly'},
      persistedState: {'draft': nested},
    );
    nested['step'] = 99;
    expect((request.persistedState?['draft'] as Map)['step'], 2);
    expect(
      () => (request.persistedState?['draft'] as Map)['step'] = 3,
      throwsUnsupportedError,
    );

    Object deep = 'leaf';
    for (var i = 0; i < 80; i++) {
      deep = <Object?>[deep];
    }
    expect(
      () => WebSessionRequest(
        authoredExperienceId: 'exp_onboarding',
        targetRoute: 'checkout',
        persistedState: {'deep': deep},
      ),
      throwsArgumentError,
    );
  });
}
