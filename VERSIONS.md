# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.12.0 | 4 | `4adcc386c5a196fae295fd581c73575d35ff1e80` | `b3530c1e4c24e8512185f63f3922b218e6dc6d16` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.12.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
