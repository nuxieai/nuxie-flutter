# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.11.0 | 2 | `d96f30fd99a4f7512f063178c4409b0a93663450` | `bed137477d51d8c3229b89db08fe6ccef01e5a68` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.11.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
