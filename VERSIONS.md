# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.11.0 | 2 | `c35f97a3cfa8e75c9f750a6e751955239fd7b8fc` | `10d198912f72cf01c8247c870ef18740498c120b` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.11.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
