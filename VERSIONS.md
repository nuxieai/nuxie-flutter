# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.14.0 | 4 | `12540acde66275422ecb6579f76e158bf3fa1143` | `820f6f6f3c6879dcaff7d1753b6d79324a79ec87` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.14.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
