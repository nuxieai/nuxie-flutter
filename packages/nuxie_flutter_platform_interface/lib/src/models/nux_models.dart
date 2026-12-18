import 'dart:async';
import 'dart:convert';

import 'package:meta/meta.dart';

/// Validated Ed25519 public key pin used to verify detached `signature.json`
/// envelopes (`nux.signature.v1`) on signed standalone Nux bundles.
///
/// [key] accepts `nuxpub1:<base64>`, raw 32-byte standard Base64, 44-byte
/// X.509 SPKI DER Base64, or PEM `BEGIN PUBLIC KEY` text.
@immutable
final class NuxPublicKey {
  const NuxPublicKey({this.id, required this.key});

  final String? id;
  final String key;

  Map<String, Object?> toWireJson() => {
    if (id != null) 'id': id,
    'key': key,
  };

  @override
  bool operator ==(Object other) =>
      other is NuxPublicKey && other.id == id && other.key == key;

  @override
  int get hashCode => Object.hash(id, key);

  @override
  String toString() => 'NuxPublicKey(id: $id)';
}

/// Caching strategy for remote standalone Nux bundle loads.
enum NuxCachePolicy {
  cacheFirstThenRefresh('cache_first_then_refresh'),
  networkFirstWithFallback('network_first_with_fallback'),
  cacheOnly('cache_only');

  const NuxCachePolicy(this.wireValue);
  final String wireValue;
}

/// Cryptographic and provenance trust policy governing a standalone Nux bundle.
@immutable
sealed class NuxTrustPolicy {
  const NuxTrustPolicy();

  /// Tier (b): Immutable bundle shipped inside the host app binary (App Store /
  /// Play Store signature + in-memory SHA-256 verification).
  const factory NuxTrustPolicy.appBundle() = NuxAppBundleTrustPolicy;

  /// Tier (c): Developer self-hosted or locally signed bundle verified via
  /// `1..16` pinned Ed25519 public keys before parsing `manifest.json`.
  factory NuxTrustPolicy.signed({
    required List<NuxPublicKey> publicKeys,
    required String bundleId,
    int? minimumVersion,
    bool enforceExpiration,
    Duration clockSkewTolerance,
    bool enforceMonotonicVersion,
    String? watermarkStoragePath,
    String? antiRollbackTrustDomain,
  }) = NuxSignedTrustPolicy;

  /// Tier (a): Explicit local development / simulator authoring policy.
  /// Rejected automatically in non-debuggable Android release builds.
  const factory NuxTrustPolicy.development({bool allowLoopbackHttp}) =
      NuxDevelopmentTrustPolicy;

  /// Escape hatch for untrusted remote bundles without Ed25519 signatures.
  /// Hard-blocks native shaders, compiled scripts, and host extern calls.
  const factory NuxTrustPolicy.unsignedRemoteUnsafe() =
      NuxUnsignedRemoteUnsafeTrustPolicy;

  Map<String, Object?> toWireJson();
}

final class NuxAppBundleTrustPolicy extends NuxTrustPolicy {
  const NuxAppBundleTrustPolicy();

  @override
  Map<String, Object?> toWireJson() => const {'kind': 'app_bundle'};

  @override
  bool operator ==(Object other) => other is NuxAppBundleTrustPolicy;

  @override
  int get hashCode => (NuxAppBundleTrustPolicy).hashCode;
}

final class NuxSignedTrustPolicy extends NuxTrustPolicy {
  NuxSignedTrustPolicy({
    required List<NuxPublicKey> publicKeys,
    required this.bundleId,
    this.minimumVersion,
    this.enforceExpiration = true,
    this.clockSkewTolerance = const Duration(seconds: 300),
    this.enforceMonotonicVersion = false,
    this.watermarkStoragePath,
    this.antiRollbackTrustDomain,
  }) : publicKeys = List.unmodifiable(publicKeys) {
    if (this.publicKeys.isEmpty || this.publicKeys.length > 16) {
      throw ArgumentError.value(
        publicKeys,
        'publicKeys',
        'Signed trust policy requires between 1 and 16 pinned public keys.',
      );
    }
    for (final key in this.publicKeys) {
      if (key.key.trim().isEmpty) {
        throw ArgumentError.value(
          publicKeys,
          'publicKeys',
          'Pinned public key text must not be empty.',
        );
      }
    }
    if (bundleId.trim().isEmpty) {
      throw ArgumentError.value(
        bundleId,
        'bundleId',
        'Signed trust policy requires a non-empty bundleId.',
      );
    }
    if (minimumVersion != null && minimumVersion! < 1) {
      throw ArgumentError.value(
        minimumVersion,
        'minimumVersion',
        'minimumVersion must be >= 1.',
      );
    }
    if (clockSkewTolerance.isNegative) {
      throw ArgumentError.value(
        clockSkewTolerance,
        'clockSkewTolerance',
        'clockSkewTolerance must not be negative.',
      );
    }
  }

  final List<NuxPublicKey> publicKeys;
  final String bundleId;
  final int? minimumVersion;
  final bool enforceExpiration;
  final Duration clockSkewTolerance;
  final bool enforceMonotonicVersion;
  final String? watermarkStoragePath;
  final String? antiRollbackTrustDomain;

  @override
  Map<String, Object?> toWireJson() => {
    'kind': 'signed',
    'publicKeys': [for (final key in publicKeys) key.toWireJson()],
    'bundleId': bundleId,
    if (minimumVersion != null) 'minimumVersion': minimumVersion,
    'enforceExpiration': enforceExpiration,
    'clockSkewToleranceMs': clockSkewTolerance.inMilliseconds,
    'enforceMonotonicVersion': enforceMonotonicVersion,
    if (watermarkStoragePath != null)
      'watermarkStoragePath': watermarkStoragePath,
    if (antiRollbackTrustDomain != null)
      'antiRollbackTrustDomain': antiRollbackTrustDomain,
  };

  @override
  bool operator ==(Object other) =>
      other is NuxSignedTrustPolicy &&
      _listEquals(other.publicKeys, publicKeys) &&
      other.bundleId == bundleId &&
      other.minimumVersion == minimumVersion &&
      other.enforceExpiration == enforceExpiration &&
      other.clockSkewTolerance == clockSkewTolerance &&
      other.enforceMonotonicVersion == enforceMonotonicVersion &&
      other.watermarkStoragePath == watermarkStoragePath &&
      other.antiRollbackTrustDomain == antiRollbackTrustDomain;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(publicKeys),
    bundleId,
    minimumVersion,
    enforceExpiration,
    clockSkewTolerance,
    enforceMonotonicVersion,
    watermarkStoragePath,
    antiRollbackTrustDomain,
  );
}

final class NuxDevelopmentTrustPolicy extends NuxTrustPolicy {
  const NuxDevelopmentTrustPolicy({this.allowLoopbackHttp = true});

  final bool allowLoopbackHttp;

  @override
  Map<String, Object?> toWireJson() => {
    'kind': 'development',
    'allowLoopbackHttp': allowLoopbackHttp,
  };

  @override
  bool operator ==(Object other) =>
      other is NuxDevelopmentTrustPolicy &&
      other.allowLoopbackHttp == allowLoopbackHttp;

  @override
  int get hashCode => Object.hash(NuxDevelopmentTrustPolicy, allowLoopbackHttp);
}

final class NuxUnsignedRemoteUnsafeTrustPolicy extends NuxTrustPolicy {
  const NuxUnsignedRemoteUnsafeTrustPolicy();

  @override
  Map<String, Object?> toWireJson() => const {'kind': 'unsigned_remote_unsafe'};

  @override
  bool operator ==(Object other) => other is NuxUnsignedRemoteUnsafeTrustPolicy;

  @override
  int get hashCode => (NuxUnsignedRemoteUnsafeTrustPolicy).hashCode;
}

/// Location and trust policy for loading a standalone Nux Experience bundle.
@immutable
sealed class NuxSource {
  const NuxSource();

  /// Native app bundle entry (`Bundle.main` on iOS, `assets/<name>` on Android)
  /// verified under Tier (b) [NuxTrustPolicy.appBundle].
  const factory NuxSource.appBundle(String name) = NuxAppBundleSource;

  /// Flutter `pubspec.yaml` asset key resolved inside the immutable app bundle
  /// and verified under Tier (b) [NuxTrustPolicy.appBundle].
  const factory NuxSource.flutterAsset(String assetKey, {String? package}) =
      NuxFlutterAssetSource;

  /// Local filesystem directory containing `manifest.json` and `plan.bin`.
  const factory NuxSource.directory(String path, {NuxTrustPolicy trust}) =
      NuxDirectorySource;

  /// Local `.nux` / `.nuxbundle` ZIP archive file.
  const factory NuxSource.archive(String path, {required NuxTrustPolicy trust}) =
      NuxArchiveSource;

  /// Self-hosted remote HTTPS (or loopback HTTP in development) bundle URL.
  factory NuxSource.remote(
    Uri url, {
    required NuxTrustPolicy trust,
    NuxCachePolicy cachePolicy,
  }) = NuxRemoteSource;

  NuxTrustPolicy get trust;

  Map<String, Object?> toWireJson();
}

final class NuxAppBundleSource extends NuxSource {
  const NuxAppBundleSource(this.name);

  final String name;

  @override
  NuxTrustPolicy get trust => const NuxTrustPolicy.appBundle();

  @override
  Map<String, Object?> toWireJson() {
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Bundle name must not be empty.');
    }
    return {
      'kind': 'app_bundle',
      'name': name,
      'trust': trust.toWireJson(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NuxAppBundleSource && other.name == name;

  @override
  int get hashCode => Object.hash(NuxAppBundleSource, name);
}

final class NuxFlutterAssetSource extends NuxSource {
  const NuxFlutterAssetSource(this.assetKey, {this.package});

  final String assetKey;
  final String? package;

  @override
  NuxTrustPolicy get trust => const NuxTrustPolicy.appBundle();

  @override
  Map<String, Object?> toWireJson() {
    if (assetKey.trim().isEmpty) {
      throw ArgumentError.value(
        assetKey,
        'assetKey',
        'Flutter asset key must not be empty.',
      );
    }
    return {
      'kind': 'flutter_asset',
      'assetKey': assetKey,
      if (package != null) 'package': package,
      'trust': trust.toWireJson(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NuxFlutterAssetSource &&
      other.assetKey == assetKey &&
      other.package == package;

  @override
  int get hashCode => Object.hash(NuxFlutterAssetSource, assetKey, package);
}

final class NuxDirectorySource extends NuxSource {
  const NuxDirectorySource(
    this.path, {
    this.trust = const NuxTrustPolicy.development(),
  });

  final String path;
  @override
  final NuxTrustPolicy trust;

  @override
  Map<String, Object?> toWireJson() {
    if (path.trim().isEmpty) {
      throw ArgumentError.value(path, 'path', 'Directory path must not be empty.');
    }
    return {
      'kind': 'directory',
      'path': path,
      'trust': trust.toWireJson(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NuxDirectorySource && other.path == path && other.trust == trust;

  @override
  int get hashCode => Object.hash(NuxDirectorySource, path, trust);
}

final class NuxArchiveSource extends NuxSource {
  const NuxArchiveSource(this.path, {required this.trust});

  final String path;
  @override
  final NuxTrustPolicy trust;

  @override
  Map<String, Object?> toWireJson() {
    if (path.trim().isEmpty) {
      throw ArgumentError.value(path, 'path', 'Archive path must not be empty.');
    }
    return {
      'kind': 'archive',
      'path': path,
      'trust': trust.toWireJson(),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NuxArchiveSource && other.path == path && other.trust == trust;

  @override
  int get hashCode => Object.hash(NuxArchiveSource, path, trust);
}

final class NuxRemoteSource extends NuxSource {
  NuxRemoteSource(
    this.url, {
    required this.trust,
    this.cachePolicy = NuxCachePolicy.cacheFirstThenRefresh,
  }) {
    if (!url.hasScheme || (url.scheme != 'https' && url.scheme != 'http')) {
      throw ArgumentError.value(
        url,
        'url',
        'Remote NuxSource URL must use http or https.',
      );
    }
  }

  final Uri url;
  @override
  final NuxTrustPolicy trust;
  final NuxCachePolicy cachePolicy;

  @override
  Map<String, Object?> toWireJson() => {
    'kind': 'remote',
    'url': url.toString(),
    'trust': trust.toWireJson(),
    'cachePolicy': cachePolicy.wireValue,
  };

  @override
  bool operator ==(Object other) =>
      other is NuxRemoteSource &&
      other.url == url &&
      other.trust == trust &&
      other.cachePolicy == cachePolicy;

  @override
  int get hashCode => Object.hash(NuxRemoteSource, url, trust, cachePolicy);
}

/// Typed value exchanged between Dart host code and a standalone Primer
/// program via `resources`, `startArguments`, and client extern calls/replies.
@immutable
sealed class NuxValue {
  const NuxValue();

  static const int maxNestingDepth = 64;

  const factory NuxValue.nullValue() = NuxNullValue;
  const factory NuxValue.bool(bool value) = NuxBoolValue;
  factory NuxValue.number(num value) = NuxNumberValue;
  const factory NuxValue.string(String value) = NuxStringValue;
  const factory NuxValue.durationMilliseconds(int milliseconds) =
      NuxDurationValue;
  factory NuxValue.duration(Duration value) =>
      NuxDurationValue(value.inMilliseconds);
  const factory NuxValue.momentMilliseconds(int milliseconds) = NuxMomentValue;
  factory NuxValue.moment(DateTime value) =>
      NuxMomentValue(value.millisecondsSinceEpoch);
  factory NuxValue.list(List<NuxValue> items) = NuxListValue;
  factory NuxValue.record(Map<String, NuxValue> fields) = NuxRecordValue;

  /// Converts standard Dart primitives, `Duration`, `DateTime`, `List`, and
  /// `Map<String, Object?>` into a [NuxValue].
  static NuxValue fromObject(Object? raw) => _fromObject(raw, 0);

  static NuxValue _fromObject(Object? raw, int depth) {
    if (depth > maxNestingDepth) {
      throw ArgumentError('NuxValue nesting depth exceeds $maxNestingDepth.');
    }
    if (raw == null) return const NuxValue.nullValue();
    if (raw is NuxValue) return raw;
    if (raw is bool) return NuxValue.bool(raw);
    if (raw is num) return NuxValue.number(raw);
    if (raw is String) return NuxValue.string(raw);
    if (raw is Duration) return NuxValue.duration(raw);
    if (raw is DateTime) return NuxValue.moment(raw);
    if (raw is List) {
      return NuxValue.list([
        for (final item in raw) _fromObject(item, depth + 1),
      ]);
    }
    if (raw is Map) {
      final fields = <String, NuxValue>{};
      for (final entry in raw.entries) {
        if (entry.key is! String) {
          throw ArgumentError('NuxValue record keys must be strings.');
        }
        fields[entry.key as String] = _fromObject(entry.value, depth + 1);
      }
      return NuxValue.record(fields);
    }
    throw ArgumentError('Unsupported NuxValue type: ${raw.runtimeType}.');
  }

  /// Lossless tagged JSON representation preserving duration/moment kinds
  /// across the Pigeon bridge.
  Map<String, Object?> toTaggedJson([int depth = 0]);

  static NuxValue fromTaggedJson(Object? raw, [int depth = 0]) {
    if (depth > maxNestingDepth) {
      throw FormatException('NuxValue nesting depth exceeds $maxNestingDepth.');
    }
    if (raw is! Map) {
      throw FormatException('Expected tagged NuxValue object, got $raw.');
    }
    final tag = raw['t'];
    final value = raw['v'];
    switch (tag) {
      case 'null':
        return const NuxValue.nullValue();
      case 'bool':
        if (value is! bool) {
          throw const FormatException('Expected bool for NuxValue.bool.');
        }
        return NuxValue.bool(value);
      case 'number':
        if (value is! num || !value.isFinite) {
          throw const FormatException('Expected finite number for NuxValue.number.');
        }
        return NuxValue.number(value);
      case 'string':
        if (value is! String) {
          throw const FormatException('Expected string for NuxValue.string.');
        }
        return NuxValue.string(value);
      case 'duration_ms':
        if (value is! int) {
          throw const FormatException('Expected int for NuxValue.duration_ms.');
        }
        return NuxValue.durationMilliseconds(value);
      case 'moment_ms':
        if (value is! int) {
          throw const FormatException('Expected int for NuxValue.moment_ms.');
        }
        return NuxValue.momentMilliseconds(value);
      case 'list':
        if (value is! List) {
          throw const FormatException('Expected list for NuxValue.list.');
        }
        return NuxValue.list([
          for (final item in value) fromTaggedJson(item, depth + 1),
        ]);
      case 'record':
        if (value is! Map) {
          throw const FormatException('Expected map for NuxValue.record.');
        }
        final fields = <String, NuxValue>{};
        for (final entry in value.entries) {
          if (entry.key is! String) {
            throw const FormatException('Expected string key in NuxValue.record.');
          }
          fields[entry.key as String] = fromTaggedJson(entry.value, depth + 1);
        }
        return NuxValue.record(fields);
      default:
        throw FormatException('Unknown NuxValue tag: $tag.');
    }
  }
}

final class NuxNullValue extends NuxValue {
  const NuxNullValue();

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return const {'t': 'null'};
  }

  @override
  bool operator ==(Object other) => other is NuxNullValue;

  @override
  int get hashCode => (NuxNullValue).hashCode;
}

final class NuxBoolValue extends NuxValue {
  const NuxBoolValue(this.value);
  final bool value;

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {'t': 'bool', 'v': value};
  }

  @override
  bool operator ==(Object other) => other is NuxBoolValue && other.value == value;

  @override
  int get hashCode => Object.hash(NuxBoolValue, value);
}

final class NuxNumberValue extends NuxValue {
  NuxNumberValue(num value) : value = value.toDouble() {
    if (!this.value.isFinite) {
      throw ArgumentError.value(value, 'value', 'NuxValue.number must be finite.');
    }
  }

  final double value;

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {'t': 'number', 'v': value};
  }

  @override
  bool operator ==(Object other) =>
      other is NuxNumberValue && other.value == value;

  @override
  int get hashCode => Object.hash(NuxNumberValue, value);
}

final class NuxStringValue extends NuxValue {
  const NuxStringValue(this.value);
  final String value;

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {'t': 'string', 'v': value};
  }

  @override
  bool operator ==(Object other) =>
      other is NuxStringValue && other.value == value;

  @override
  int get hashCode => Object.hash(NuxStringValue, value);
}

final class NuxDurationValue extends NuxValue {
  const NuxDurationValue(this.milliseconds);
  final int milliseconds;

  Duration get duration => Duration(milliseconds: milliseconds);

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {'t': 'duration_ms', 'v': milliseconds};
  }

  @override
  bool operator ==(Object other) =>
      other is NuxDurationValue && other.milliseconds == milliseconds;

  @override
  int get hashCode => Object.hash(NuxDurationValue, milliseconds);
}

final class NuxMomentValue extends NuxValue {
  const NuxMomentValue(this.milliseconds);
  final int milliseconds;

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {'t': 'moment_ms', 'v': milliseconds};
  }

  @override
  bool operator ==(Object other) =>
      other is NuxMomentValue && other.milliseconds == milliseconds;

  @override
  int get hashCode => Object.hash(NuxMomentValue, milliseconds);
}

final class NuxListValue extends NuxValue {
  NuxListValue(List<NuxValue> items) : items = List.unmodifiable(items);
  final List<NuxValue> items;

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {
      't': 'list',
      'v': [for (final item in items) item.toTaggedJson(depth + 1)],
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NuxListValue && _listEquals(other.items, items);

  @override
  int get hashCode => Object.hash(NuxListValue, Object.hashAll(items));
}

final class NuxRecordValue extends NuxValue {
  NuxRecordValue(Map<String, NuxValue> fields)
    : fields = Map.unmodifiable(fields);
  final Map<String, NuxValue> fields;

  @override
  Map<String, Object?> toTaggedJson([int depth = 0]) {
    _assertMaxDepth(depth);
    return {
      't': 'record',
      'v': {
        for (final entry in fields.entries)
          entry.key: entry.value.toTaggedJson(depth + 1),
      },
    };
  }

  @override
  bool operator ==(Object other) =>
      other is NuxRecordValue && _mapEquals(other.fields, fields);

  @override
  int get hashCode => Object.hash(
    NuxRecordValue,
    Object.hashAllUnordered(
      fields.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

void _assertMaxDepth(int depth) {
  if (depth > NuxValue.maxNestingDepth) {
    throw ArgumentError(
      'NuxValue nesting depth exceeds ${NuxValue.maxNestingDepth}.',
    );
  }
}

/// Encodes a map of [NuxValue] entries as a canonical tagged JSON string.
String encodeNuxValueMap(Map<String, NuxValue> values) => jsonEncode({
  for (final entry in values.entries) entry.key: entry.value.toTaggedJson(),
});

/// Decodes a canonical tagged JSON object string into a [NuxValue] map.
Map<String, NuxValue> decodeNuxValueMap(String encoded) {
  final decoded = jsonDecode(encoded);
  if (decoded is! Map) {
    throw const FormatException('Expected JSON object for NuxValue map.');
  }
  return Map.unmodifiable({
    for (final entry in decoded.entries)
      entry.key as String: NuxValue.fromTaggedJson(entry.value),
  });
}

/// Structured failure code returned to a Primer program when a host extern fails.
enum NuxFailureCode {
  offline('offline'),
  timeout('timeout'),
  refused('refused'),
  shape('shape'),
  error('error');

  const NuxFailureCode(this.wireValue);
  final String wireValue;
}

/// Library-qualified key identifying a Primer client `send` or `source` extern.
@immutable
final class NuxExternKey {
  const NuxExternKey({this.library, required this.name});

  final String? library;
  final String name;

  String get displayName =>
      (library != null && library!.isNotEmpty) ? '$library::$name' : name;

  Map<String, Object?> toWireJson() => {
    if (library != null) 'library': library,
    'name': name,
  };

  @override
  bool operator ==(Object other) =>
      other is NuxExternKey && other.library == library && other.name == name;

  @override
  int get hashCode => Object.hash(library, name);

  @override
  String toString() => 'NuxExternKey($displayName)';
}

/// Incoming client extern call routed from a running standalone Primer program.
@immutable
final class NuxExternCall {
  NuxExternCall({
    this.library,
    required this.name,
    required this.awaited,
    Map<String, NuxValue> arguments = const {},
  }) : arguments = Map.unmodifiable(arguments);

  final String? library;
  final String name;
  final bool awaited;
  final Map<String, NuxValue> arguments;

  NuxExternKey get key => NuxExternKey(library: library, name: name);
}

/// Reply returned by a Dart host extern handler to a Primer program.
@immutable
sealed class NuxCallResult {
  const NuxCallResult();

  const factory NuxCallResult.ok([NuxValue? value]) = NuxCallOk;
  factory NuxCallResult.fields(List<NuxValue> values) = NuxCallFields;
  const factory NuxCallResult.failure({
    NuxFailureCode code,
    required String reason,
    required String message,
  }) = NuxCallFailure;
}

final class NuxCallOk extends NuxCallResult {
  const NuxCallOk([this.value]);
  final NuxValue? value;
}

final class NuxCallFields extends NuxCallResult {
  NuxCallFields(List<NuxValue> values) : values = List.unmodifiable(values);
  final List<NuxValue> values;
}

final class NuxCallFailure extends NuxCallResult {
  const NuxCallFailure({
    this.code = NuxFailureCode.error,
    required this.reason,
    required this.message,
  });

  final NuxFailureCode code;
  final String reason;
  final String message;
}

/// Async handler answering a standalone client `send` or `source` extern call.
typedef NuxExternHandler = FutureOr<NuxCallResult> Function(NuxExternCall call);

/// Controls how child `sheet`/`cover` routes present from an inline [NuxView].
enum NuxPresentationMode {
  automatic('automatic'),
  inlineOnly('inline_only'),
  nativeModals('native_modals');

  const NuxPresentationMode(this.wireValue);
  final String wireValue;
}

/// Color scheme override applied to a standalone Nux Experience surface.
enum NuxColorSchemeMode {
  system('system'),
  light('light'),
  dark('dark');

  const NuxColorSchemeMode(this.wireValue);
  final String wireValue;
}

/// Introductory offer kind matching `nux/store`'s `Product.offer` enum.
enum NuxStoreOfferKind {
  freeTrial('free_trial'),
  payAsYouGo('pay_as_you_go'),
  payUpFront('pay_up_front');

  const NuxStoreOfferKind(this.wireValue);
  final String wireValue;
}

/// Introductory offer metadata for a standalone [NuxStoreProduct].
@immutable
final class NuxStoreOffer {
  const NuxStoreOffer({
    required this.kind,
    this.price,
    this.period,
    this.units,
    this.periods,
    this.eligible = true,
  });

  final NuxStoreOfferKind kind;
  final String? price;
  final String? period;
  final double? units;
  final double? periods;
  final bool eligible;
}

/// Standalone store product model matching `nux/store`'s `Product` shape.
@immutable
final class NuxStoreProduct {
  const NuxStoreProduct({
    required this.id,
    required this.title,
    required this.price,
    this.period = '',
    this.perMonth,
    this.owned = false,
    this.offer,
  });

  final String id;
  final String title;
  final String price;
  final String period;
  final String? perMonth;
  final bool owned;
  final NuxStoreOffer? offer;
}

/// Outcome of a standalone `nux/store` `purchase` or `restore` call.
enum NuxStorePurchaseStatus {
  completed('completed'),
  canceled('canceled'),
  failed('failed'),
  pending('pending');

  const NuxStorePurchaseStatus(this.wireValue);
  final String wireValue;
}

enum NuxStoreErrorCode { offline, timeout, other }

/// Error thrown from a custom [NuxStoreDelegate] to classify store failures.
final class NuxStoreError implements Exception {
  const NuxStoreError(this.code, this.message);

  const NuxStoreError.offline([this.message = "You're offline."])
    : code = NuxStoreErrorCode.offline;
  const NuxStoreError.timeout([
    this.message = 'The store did not answer in time.',
  ]) : code = NuxStoreErrorCode.timeout;
  const NuxStoreError.other(this.message) : code = NuxStoreErrorCode.other;

  final NuxStoreErrorCode code;
  final String message;

  @override
  String toString() => 'NuxStoreError($code: $message)';
}

/// Minimal delegate answering standalone `nux/store` calls (`product`, `has`,
/// `purchase`, `restore`) with zero Nuxie Cloud dependency.
abstract class NuxStoreDelegate {
  FutureOr<NuxStoreProduct?> product(String id);
  FutureOr<NuxStorePurchaseStatus> purchase(String productId);
  FutureOr<NuxStorePurchaseStatus> restore();

  FutureOr<bool> has(String id) async => (await product(id))?.owned ?? false;
}

/// Store adapter selection for standalone `nux/store` externs.
@immutable
sealed class NuxStoreConfig {
  const NuxStoreConfig();

  /// Use native StoreKit 2 (iOS) or Play Billing (Android) with zero Nuxie Cloud.
  const factory NuxStoreConfig.nativeDefault() = NuxNativeDefaultStore;

  /// Disable built-in `nux/store` handling.
  const factory NuxStoreConfig.disabled() = NuxDisabledStore;

  /// Answer `nux/store` calls via a custom Dart [NuxStoreDelegate].
  const factory NuxStoreConfig.custom(NuxStoreDelegate delegate) =
      NuxCustomStore;

  String get wireMode;
}

final class NuxNativeDefaultStore extends NuxStoreConfig {
  const NuxNativeDefaultStore();

  @override
  String get wireMode => 'default';
}

final class NuxDisabledStore extends NuxStoreConfig {
  const NuxDisabledStore();

  @override
  String get wireMode => 'disabled';
}

final class NuxCustomStore extends NuxStoreConfig {
  const NuxCustomStore(this.delegate);

  final NuxStoreDelegate delegate;

  @override
  String get wireMode => 'custom';
}

/// Terminal outcome emitted when a standalone Nux Experience finishes.
@immutable
sealed class NuxOutcome {
  const NuxOutcome();

  const factory NuxOutcome.exited() = NuxOutcomeExited;
  const factory NuxOutcome.dismissed({String? reason}) = NuxOutcomeDismissed;
  const factory NuxOutcome.failed({
    required String code,
    required String message,
  }) = NuxOutcomeFailed;
}

final class NuxOutcomeExited extends NuxOutcome {
  const NuxOutcomeExited();

  @override
  bool operator ==(Object other) => other is NuxOutcomeExited;

  @override
  int get hashCode => (NuxOutcomeExited).hashCode;
}

final class NuxOutcomeDismissed extends NuxOutcome {
  const NuxOutcomeDismissed({this.reason});
  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is NuxOutcomeDismissed && other.reason == reason;

  @override
  int get hashCode => Object.hash(NuxOutcomeDismissed, reason);
}

final class NuxOutcomeFailed extends NuxOutcome {
  const NuxOutcomeFailed({required this.code, required this.message});
  final String code;
  final String message;

  @override
  bool operator ==(Object other) =>
      other is NuxOutcomeFailed &&
      other.code == code &&
      other.message == message;

  @override
  int get hashCode => Object.hash(NuxOutcomeFailed, code, message);
}

/// Configuration for presenting or embedding a standalone Nux Experience with
/// zero Nuxie Cloud dependency.
@immutable
final class NuxConfiguration {
  NuxConfiguration({
    Map<String, NuxValue> resources = const {},
    this.startEvent,
    Map<String, NuxValue> startArguments = const {},
    this.presentationMode = NuxPresentationMode.automatic,
    this.colorScheme = NuxColorSchemeMode.system,
    this.persistencePath,
    this.useDefaultAppAdapter = true,
    this.store = const NuxStoreConfig.nativeDefault(),
    Map<NuxExternKey, NuxExternHandler> sendHandlers = const {},
    Map<NuxExternKey, NuxExternHandler> sourceHandlers = const {},
    this.onOutcome,
  }) : resources = Map.unmodifiable(resources),
       startArguments = Map.unmodifiable(startArguments),
       sendHandlers = Map.unmodifiable(sendHandlers),
       sourceHandlers = Map.unmodifiable(sourceHandlers);

  final Map<String, NuxValue> resources;
  final String? startEvent;
  final Map<String, NuxValue> startArguments;
  final NuxPresentationMode presentationMode;
  final NuxColorSchemeMode colorScheme;
  final String? persistencePath;
  final bool useDefaultAppAdapter;
  final NuxStoreConfig store;
  final Map<NuxExternKey, NuxExternHandler> sendHandlers;
  final Map<NuxExternKey, NuxExternHandler> sourceHandlers;
  final void Function(NuxOutcome outcome)? onOutcome;
}

/// Encoded standalone session descriptor passed across the native bridge for
/// both modal presentations and inline `NuxView` platform views.
@immutable
final class NuxSessionStartPayload {
  NuxSessionStartPayload({
    required this.sessionId,
    required this.source,
    required this.configuration,
  });

  final String sessionId;
  final NuxSource source;
  final NuxConfiguration configuration;

  Map<String, Object?> toWireJson() => {
    'sessionId': sessionId,
    'source': source.toWireJson(),
    'resources': {
      for (final entry in configuration.resources.entries)
        entry.key: entry.value.toTaggedJson(),
    },
    if (configuration.startEvent != null)
      'startEvent': configuration.startEvent,
    'startArguments': {
      for (final entry in configuration.startArguments.entries)
        entry.key: entry.value.toTaggedJson(),
    },
    'presentationMode': configuration.presentationMode.wireValue,
    'colorScheme': configuration.colorScheme.wireValue,
    if (configuration.persistencePath != null)
      'persistencePath': configuration.persistencePath,
    'useDefaultAppAdapter': configuration.useDefaultAppAdapter,
    'storeMode': configuration.store.wireMode,
    'sendKeys': [
      for (final key in configuration.sendHandlers.keys) key.toWireJson(),
    ],
    'sourceKeys': [
      for (final key in configuration.sourceHandlers.keys) key.toWireJson(),
    ],
  };

  String toWireJsonString() => jsonEncode(toWireJson());
}

/// Platform-interface event emitted when a standalone session terminates.
@immutable
final class NuxOutcomeEvent {
  const NuxOutcomeEvent({required this.sessionId, required this.outcome});

  final String sessionId;
  final NuxOutcome outcome;
}

/// Platform-interface event emitted when an inline standalone view reports an
/// updated intrinsic size (logical points / density-independent pixels).
@immutable
final class NuxIntrinsicSizeEvent {
  const NuxIntrinsicSizeEvent({
    required this.sessionId,
    required this.width,
    required this.height,
  });

  final String sessionId;
  final double width;
  final double height;

  @override
  bool operator ==(Object other) =>
      other is NuxIntrinsicSizeEvent &&
      other.sessionId == sessionId &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(sessionId, width, height);
}

/// Platform-interface request emitted when a standalone Experience invokes a
/// registered Dart `send` or `source` extern handler.
@immutable
final class NuxExternCallEvent {
  const NuxExternCallEvent({
    required this.requestId,
    required this.sessionId,
    required this.kind,
    required this.call,
  });

  final String requestId;
  final String sessionId;
  /// `'send'` or `'source'`.
  final String kind;
  final NuxExternCall call;
}

/// Platform-interface request emitted when a standalone Experience invokes a
/// custom Dart [NuxStoreDelegate].
@immutable
final class NuxStoreRequestEvent {
  const NuxStoreRequestEvent({
    required this.requestId,
    required this.sessionId,
    required this.operation,
    this.productId,
  });

  final String requestId;
  final String sessionId;
  /// `'product'`, `'has'`, `'purchase'`, or `'restore'`.
  final String operation;
  final String? productId;
}

@immutable
final class NuxStoreProductResult {
  const NuxStoreProductResult.ok(this.product)
    : errorCode = null,
      errorMessage = null;
  const NuxStoreProductResult.error(this.errorCode, this.errorMessage)
    : product = null;

  final NuxStoreProduct? product;
  final NuxStoreErrorCode? errorCode;
  final String? errorMessage;
}

@immutable
final class NuxStoreHasResult {
  const NuxStoreHasResult.ok(this.owned)
    : errorCode = null,
      errorMessage = null;
  const NuxStoreHasResult.error(this.errorCode, this.errorMessage)
    : owned = false;

  final bool owned;
  final NuxStoreErrorCode? errorCode;
  final String? errorMessage;
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}
