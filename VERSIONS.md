# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.13.0 | 4 | `0617d83b8e8e8c7eac2095e1a2da0c2b13d4db2a` | `da04c2d15ba0881372da40c0200cc5176ecd219a` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.13.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
