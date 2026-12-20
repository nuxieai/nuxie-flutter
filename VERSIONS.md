# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.12.0 | 4 | `b6e532c41977edf1a4d42c00f0e7a7d45cd3331a` | `de6bff17afc952dca9931b2647a0657aa87f5807` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.12.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
