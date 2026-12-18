# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.12.0 | 2 | `d1899937186b4b0d58c6814440e7bcc92d863854` | `7365977f6d060f74150edada867d5fd14ce03025` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.12.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
