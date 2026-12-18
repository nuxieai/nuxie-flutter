"""Execute the real Flutter readiness CLI against private command recorders."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class ReadinessTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        (self.root / 'scripts/bazel').mkdir(parents=True)
        shutil.copy2(ROOT / 'scripts/check.py', self.root / 'scripts/check.py')
        shutil.copy2(ROOT / 'scripts/pool.py', self.root / 'scripts/pool.py')
        fixtures = self.root / 'packages/nuxie_flutter_native/test/fixtures'
        fixtures.mkdir(parents=True)
        data = b'original cross-SDK contract fixture'
        (fixtures / 'fixture.json').write_bytes(data)
        (fixtures / 'PROVENANCE.json').write_text(json.dumps({'files': [{'file': 'fixture.json', 'sha256': hashlib.sha256(data).hexdigest()}]}))
        example = self.root / 'packages/nuxie_flutter/example'
        (example / 'ios').mkdir(parents=True)
        (example / 'android').mkdir()
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.log = self.root / 'commands.jsonl'
        script = '#!' + sys.executable + '\n' + '''import json, os, sys
from pathlib import Path
name = Path(sys.argv[0]).name
with open(os.environ['COMMAND_LOG'], 'a') as output:
    output.write(json.dumps({'command': name, 'args': sys.argv[1:], 'cwd': os.getcwd()}) + '\\n')
if name == 'flutter' and sys.argv[1:] == ['--version', '--machine']:
    print(json.dumps({'frameworkVersion': '3.41.4', 'flutterRoot': os.environ['FAKE_FLUTTER_ROOT']}))
'''
        for name in ['flutter', 'dart', 'git', 'xcodebuild']:
            path = self.bin / name
            path.write_text(script)
            path.chmod(0o755)
        (self.root / 'scripts/bazel/sdk.py').write_text(script)
        wrapper = self.root / 'flutter/bin/cache/artifacts/gradle_wrapper'
        (wrapper / 'gradle/wrapper').mkdir(parents=True)
        for name in ['gradlew', 'gradlew.bat', 'gradle/wrapper/gradle-wrapper.jar']:
            (wrapper / name).write_text(script)
        self.environment = dict(os.environ, _NUXIE_POOL_NESTED='1', _NUXIE_SDK_SNAPSHOT='0', NUXIE_CI_RUNNER_POLICY_VERSION='1', NUXIE_USE_BAZEL_FLUTTER='0', PATH=str(self.bin) + os.pathsep + os.environ['PATH'], COMMAND_LOG=str(self.log), FAKE_FLUTTER_ROOT=str(self.root / 'flutter'))

    def check(self, selected=None):
        argv = [sys.executable, '-B', str(self.root / 'scripts/check.py')]
        if selected is not None:
            argv += ['--platform', selected]
        result = subprocess.run(argv, cwd=self.root, env=self.environment, text=True, capture_output=True, timeout=30)
        commands = [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []
        return result, commands

    def test_portable_runs_provenance_dart_and_pigeon_without_native_preparation(self):
        result, commands = self.check('portable')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([item['args'] for item in commands if item['command'] == 'sdk.py'], [['check']])
        self.assertTrue(any(item['args'] == ['run', 'pigeon', '--input', 'pigeons/nuxie_bridge.dart'] for item in commands))
        self.assertTrue(any(item['command'] == 'git' and len(item['args'][3:]) == 3 for item in commands))
        self.assertFalse(any(item['command'] in ['gradlew', 'xcodebuild'] or item['args'][:2] == ['build', 'ios'] for item in commands))

    def test_android_selects_one_native_producer_and_actual_example_without_apple(self):
        result, commands = self.check('android')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([item['args'] for item in commands if item['command'] == 'sdk.py'], [['check'], ['build-native', '--platform', 'android']])
        self.assertEqual([item['args'] for item in commands if item['command'] == 'gradlew'],
                         [['--no-daemon', '--max-workers=2',
                           '--init-script', str(self.root / 'scripts/gradle/prepared-native-sdk.init.gradle'),
                           '-DnuxieFlutterRepoRoot=' + str(self.root), ':app:assembleDebug']])
        self.assertFalse(any(item['command'] == 'xcodebuild' or item['args'][:2] == ['build', 'ios'] for item in commands))

    def test_v2_android_honors_installed_single_gradle_worker(self):
        self.environment['NUXIE_CI_RUNNER_POLICY_VERSION'] = '2'
        result, commands = self.check('android')
        self.assertEqual(result.returncode, 0, result.stderr)
        gradle = [item for item in commands if item['command'] == 'gradlew']
        self.assertTrue(gradle)
        self.assertTrue(all('--max-workers=1' in item['args'] for item in gradle))

    @unittest.skipUnless(sys.platform == 'darwin', 'iOS consumer fixture requires macOS')
    def test_ios_selects_one_native_producer_and_example_without_android(self):
        result, commands = self.check('ios')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([item['args'] for item in commands if item['command'] == 'sdk.py'], [['check'], ['build-native', '--platform', 'ios']])
        self.assertEqual([item['command'] for item in commands].count('xcodebuild'), 1)
        self.assertFalse(any(item['command'] == 'gradlew' for item in commands))
        self.assertEqual([item['args'] for item in commands if item['args'] == ['--version', '--machine']], [['--version', '--machine']])

    @unittest.skipUnless(sys.platform == 'darwin', 'full readiness requires macOS')
    def test_default_full_readiness_preserves_both_native_consumers(self):
        result, commands = self.check()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([item['args'] for item in commands if item['command'] == 'sdk.py'], [['check'], ['build-native', '--platform', 'all']])
        self.assertEqual([item['command'] for item in commands].count('xcodebuild'), 1)
        self.assertEqual([item['command'] for item in commands].count('gradlew'), 1)

    def test_changed_provenance_and_invalid_selector_fail_before_commands(self):
        (self.root / 'packages/nuxie_flutter_native/test/fixtures/fixture.json').write_text('changed fixture')
        result, commands = self.check('portable')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(commands, [])
        result, commands = self.check('unknown')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(commands, [])

    def test_missing_or_wrong_host_flutter_resolves_bazel_flutter_and_reuses_it(self):
        output_base = self.root / 'bazel_output_base'
        sdk_bin = output_base / 'external/+_repo_rules+flutter_sdk/bin'
        sdk_bin.mkdir(parents=True)
        for name in ('flutter', 'dart'):
            tool = sdk_bin / name
            tool.write_text('#!' + sys.executable + '''\nimport json, os, sys
from pathlib import Path
with open(os.environ['COMMAND_LOG'], 'a') as output:
    output.write(json.dumps({'command': 'bazel-' + Path(sys.argv[0]).name, 'args': sys.argv[1:], 'cwd': os.getcwd()}) + '\\n')
''')
            tool.chmod(0o755)
        bazel_log = self.root / 'bazel.log'
        bazel_sh = self.root / 'scripts/bazel/bazel.sh'
        bazel_sh.write_text('#!' + sys.executable + '''\nimport os, sys
with open(os.environ['BAZEL_LOG'], 'a') as stream:
    stream.write(' '.join(sys.argv[1:]) + '\\n')
if sys.argv[1:3] == ['cquery', '@flutter_sdk//:flutter']:
    print('external/+_repo_rules+flutter_sdk/bin/flutter')
elif sys.argv[1:3] == ['info', 'output_base']:
    print(os.environ['BAZEL_OUTPUT_BASE'])
else:
    raise SystemExit(2)
''')
        bazel_sh.chmod(0o755)
        self.environment.update(BAZEL_LOG=str(bazel_log), BAZEL_OUTPUT_BASE=str(output_base))
        (self.bin / 'flutter').write_text('#!' + sys.executable + '\nimport json\nprint(json.dumps({"frameworkVersion": "3.38.0"}))\n')
        result, commands = self.check('portable')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('bazel-flutter', [item['command'] for item in commands])
        self.assertIn('bazel-dart', [item['command'] for item in commands])
        self.assertEqual(len(bazel_log.read_text().splitlines()), 2)
        self.log.unlink()
        self.environment['NUXIE_USE_BAZEL_FLUTTER'] = '1'
        result, commands = self.check('portable')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(bazel_log.read_text().splitlines()), 2)
        self.assertIn('bazel-flutter', [item['command'] for item in commands])

    @unittest.skipUnless(sys.platform == 'darwin', 'iOS consumer fixture requires macOS')
    def test_v2_ios_isolates_xcode_derived_data(self):
        self.environment['NUXIE_CI_RUNNER_POLICY_VERSION'] = '2'
        result, commands = self.check('ios')
        self.assertEqual(result.returncode, 0, result.stderr)
        xcode = [item['args'] for item in commands if item['command'] == 'xcodebuild']
        self.assertEqual(len(xcode), 1)
        index = xcode[0].index('-derivedDataPath')
        self.assertEqual(xcode[0][index + 1], str(self.root / '.nuxie/ios-derived-data'))


if __name__ == '__main__':
    unittest.main()
