# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.11.0 | 2 | `7366c7cac09ba0b0cade666b357fb02a5bb356c0` | `bc7cadb0c93dc22c326ee4acdaa864326af1ca95` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.11.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
