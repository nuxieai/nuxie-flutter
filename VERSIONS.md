# Native version map

The authoritative source pins are in [NATIVE-PINS.json](NATIVE-PINS.json).

| Wrapper | Contract | iOS source | Android source |
| --- | --- | --- | --- |
| 0.18.0 | 5 | `793ca4daec7762de51340d12e3a9f39d74137728` | `b754d0be31d749d138027f51931a482930e5432e` |

The iOS Swift package uses the immutable revision directly. Bazel and readiness checks prepare verified native products via `python3 scripts/prepare-native.py` from the exact pinned iOS and Android revisions. Published Flutter consumers declare `ai.nuxie:nuxie-android:0.18.0` on Android. Local environment overrides are for native development and must be recorded when reporting test evidence.
