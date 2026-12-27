# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.16.0 | 5 | `2f59535ac2a631735a2bf490333f3da97afb5c7b` | `69c6ac7827a9de7d72d0bd338c002b9dc53fd981` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.16.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
