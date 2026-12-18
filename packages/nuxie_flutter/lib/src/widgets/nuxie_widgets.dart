import 'package:flutter/widgets.dart';
import 'package:nuxie_flutter_platform_interface/nuxie_flutter_platform_interface.dart';

import '../core/nuxie.dart';

/// Provides a [NuxieClient] down the Flutter widget tree to descendants such as
/// [NuxieStatusBuilder] and [NuxieFeatureBuilder].
class NuxieScope extends InheritedWidget {
  const NuxieScope({
    super.key,
    required this.client,
    required super.child,
  });

  final NuxieClient client;

  /// Returns the nearest ancestor [NuxieClient], or `null` if no [NuxieScope]
  /// exists in [context].
  static NuxieClient? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NuxieScope>()?.client;

  /// Returns the nearest ancestor [NuxieClient], throwing a [FlutterError] if
  /// no [NuxieScope] is present in [context].
  static NuxieClient of(BuildContext context) {
    final client = maybeOf(context);
    if (client == null) {
      throw FlutterError(
        'No NuxieScope found in context. Wrap your widget tree in '
        'NuxieScope(client: Nuxie.instance, child: ...) or pass an explicit '
        'client parameter.',
      );
    }
    return client;
  }

  @override
  bool updateShouldNotify(covariant NuxieScope oldWidget) =>
      !identical(oldWidget.client, client);
}

/// Rebuilds whenever [NuxieClient.status] transitions across lifecycle states
/// (`unconfigured`, `configuring`, `configured`, `shuttingDown`, `error`).
class NuxieStatusBuilder extends StatelessWidget {
  const NuxieStatusBuilder({
    super.key,
    this.client,
    required this.builder,
  });

  /// Explicit client override. When omitted, resolves from the nearest
  /// [NuxieScope], falling back to [Nuxie.instance].
  final NuxieClient? client;
  final Widget Function(BuildContext context, NuxieStatus status) builder;

  @override
  Widget build(BuildContext context) {
    final resolved = client ?? NuxieScope.maybeOf(context) ?? Nuxie.instance;
    return ValueListenableBuilder<NuxieStatus>(
      valueListenable: resolved.status,
      builder: (context, status, _) => builder(context, status),
    );
  }
}

/// Selects a globally scoped Feature from the native snapshot without querying.
class NuxieFeatureBuilder extends StatelessWidget {
  const NuxieFeatureBuilder({
    super.key,
    this.client,
    required this.featureId,
    required this.builder,
  });

  /// Explicit client override. When omitted, resolves from the nearest
  /// [NuxieScope], falling back to [Nuxie.instance].
  final NuxieClient? client;
  final String featureId;
  final Widget Function(BuildContext, FeatureAccess?, FeatureState) builder;

  @override
  Widget build(BuildContext context) {
    final resolved = client ?? NuxieScope.maybeOf(context) ?? Nuxie.instance;
    return ValueListenableBuilder<NuxieFeatureSnapshot>(
      valueListenable: resolved.features,
      builder: (context, snapshot, _) =>
          builder(context, snapshot[featureId], snapshot.state),
    );
  }
}
