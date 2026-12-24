# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.15.0 | 5 | `e66aa593a13edb5033c68f7c0112d588ac16ce79` | `e8edf8b787b6bdf921ddc78054feffdd58da9a65` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.15.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
