# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.17.0 | 5 | `a1f1b651e87fc5359ae095d2613b06e14ead2bc4` | `691dc594c63e2cdbc14d55647574a49a57aea374` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.17.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
