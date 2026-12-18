import 'dart:async';
import 'package:nuxie_flutter/nuxie_flutter.dart';

/// Runs against the real native SDK and the app/environment configured by the Lab.
/// Use a disposable development customer: this changes identity and spends usage.
Future<void> validateSdk(
  NuxieClient client,
  NuxieConfiguration configuration,
  void Function(String) report, {
  required String event,
  required String featureId,
  String? customerId,
  String? expectedAppAction,
}) async {
  void check(bool condition, String message) {
    if (!condition) throw StateError(message);
    report('PASS: $message');
  }

  await client.configure(configuration);
  check(
    client.isConfigured && client.versions.contract == 4,
    'Native setup negotiated bridge version 4',
  );
  check(client.versions.native?.isNotEmpty == true, 'Native version available');
  final anonymous = await client.getAnonymousId();
  check(anonymous.isNotEmpty, 'Anonymous identity available');
  Future<void> waitForReady() async {
    final ready = Completer<void>();
    void changed() {
      if (client.features.value.state == FeatureState.ready &&
          !ready.isCompleted) {
        ready.complete();
      }
    }

    client.features.addListener(changed);
    try {
      changed();
      await ready.future.timeout(const Duration(seconds: 60));
    } finally {
      client.features.removeListener(changed);
    }
  }

  await waitForReady();
  report('PASS: Native Sync facts admitted');
  final customer =
      customerId ?? 'flutter-lab-${DateTime.now().microsecondsSinceEpoch}';
  await client.identify(customer, userProperties: {'validation': true});
  check(
    await client.getDistinctId() == customer && await client.getIsIdentified(),
    'Identify updates native customer',
  );
  await waitForReady();
  report('PASS: Identified customer facts are ready');

  final access = await client.hasFeature(
    featureId,
    requiredBalance: 1,
    refresh: true,
  );
  report(
    'PASS: Fresh Feature query returned allowed=${access.allowed}, balance=${access.balance}',
  );
  final operationId = 'flutter-spend-${DateTime.now().microsecondsSinceEpoch}';
  final spend = await client.spendFeature(
    featureId,
    amount: 1,
    operation: operationId,
  );
  check(
    spend.featureId == featureId && spend.operation == operationId,
    'Spend receipt preserves Feature and operation identity',
  );
  report('Spend spent=${spend.spent}, balance=${spend.balance}');
  final refreshed = await client.refreshFeatures();
  report('PASS: Refreshed ${refreshed.length} features');

  final appAction = expectedAppAction == null
      ? null
      : client.appActions
            .firstWhere((action) => action.name == expectedAppAction)
            .timeout(const Duration(minutes: 2));
  await client.trigger(event, properties: {'source': 'sdk_lab_validation'});
  report('PASS: Authored event invoked');
  if (appAction != null) {
    await appAction;
    report('PASS: Authored App Action delivered: $expectedAppAction');
  } else {
    await Future<void>.delayed(const Duration(seconds: 3));
  }
  await client.dismiss();
  await client.reset();
  check(!await client.getIsIdentified(), 'Reset clears identified state');
  check(
    await client.getAnonymousId() != anonymous,
    'Reset mints a fresh anonymous identity',
  );
  await waitForReady();
  await client.identify(customer);
  await waitForReady();
  report('PASS: Reset and reidentify restore Sync readiness');
  await client.shutdown();
  check(
    !client.isConfigured && client.features.value.state == FeatureState.unknown,
    'Shutdown clears connection and Feature state',
  );
  await client.configure(configuration);
  check(client.isConfigured, 'Reconfiguration after shutdown succeeds');
  report('VALIDATION COMPLETE');
}
