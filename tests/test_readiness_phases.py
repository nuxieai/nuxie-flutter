import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('flutter_readiness',ROOT/'scripts/check.py')
check=importlib.util.module_from_spec(spec);spec.loader.exec_module(check)

class ReadinessPhaseTests(unittest.TestCase):
    def execute(self,selected,phase=True):
        calls=[]
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)
            fixtures=root/'packages/nuxie_flutter_native/test/fixtures';fixtures.mkdir(parents=True)
            (fixtures/'PROVENANCE.json').write_text('{"files":[]}')
            android=root/'packages/nuxie_flutter/example/android';(android/'gradle/wrapper').mkdir(parents=True)
            for name in ('gradlew','gradlew.bat','gradle/wrapper/gradle-wrapper.jar'):(android/name).touch()
            with patch.object(check,'ROOT',root),patch.object(check,'pool_cli'),patch.object(check,'run',side_effect=lambda args,*a,**k:calls.append(args)),patch.object(check.sys,'platform','darwin'),patch.object(check.platform,'machine',return_value='arm64'),patch.object(check.subprocess,'check_output',return_value=json.dumps({'flutterRoot':str(root)})):
                check.check(selected,phase=phase)
        return calls

    def test_android_phase_runs_only_native_consumer_work(self):
        calls=self.execute('android')
        self.assertTrue(any('build-native' in c and 'android' in c for c in calls))
        self.assertTrue(any(c[0]=='./gradlew' for c in calls))
        self.assertFalse(any('check' in c or 'pigeon' in c or c[0]=='xcodebuild' for c in calls))

    def test_ios_phase_keeps_the_simulator_consumer_without_portable_reruns(self):
        calls=self.execute('ios')
        self.assertTrue(any(c[0]=='xcodebuild' for c in calls))
        self.assertFalse(any('check' in c or 'pigeon' in c or c[0]=='./gradlew' for c in calls))

    def test_portable_oracles_remain_in_public_platform_checks(self):
        calls=self.execute('android',phase=False)
        self.assertTrue(any('check' in c for c in calls))
        self.assertTrue(any('pigeon' in c for c in calls))

    def test_pool_cli_resolves_external_flutter_without_execroot_external(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            root = base / 'source'
            root.mkdir()
            output_base = base / 'bazel'
            exec_root = output_base / 'execroot/_main'
            exec_root.mkdir(parents=True)
            # Simulate a fresh snapshot: external repos exist in output_base/external,
            # while execroot/_main/external has not been materialized by any Bazel build.
            host_sdk = output_base / 'external/rules_flutter++flutter+flutter_sdk_host'
            (host_sdk / 'bin').mkdir(parents=True)
            host_flutter = host_sdk / 'bin/flutter'
            host_flutter.write_text('#!/bin/sh\necho flutter\n')
            host_flutter.chmod(0o555)
            alias_dir = output_base / 'external/rules_flutter++flutter+flutter_sdk/bin'
            alias_dir.mkdir(parents=True)
            (alias_dir / 'flutter').symlink_to(host_flutter)
            self.assertFalse((exec_root / 'external').exists())

            def fake_check_output(args, **kwargs):
                self.assertEqual(os.environ['XDG_CONFIG_HOME'], str(root / '.nuxie/config'))
                self.assertTrue((root / '.nuxie/config').is_dir())
                self.assertEqual(os.environ['CI'], 'true')
                self.assertEqual(os.environ['FLUTTER_SUPPRESS_ANALYTICS'], 'true')
                if args[1:] == ['cquery', '@flutter_sdk//:flutter', '--output=files']:
                    return 'external/rules_flutter++flutter+flutter_sdk/bin/flutter\n'
                if args[1:] == ['info', 'output_base']:
                    return str(output_base) + '\n'
                if args[1:] == ['info', 'execution_root']:
                    return str(exec_root) + '\n'
                raise AssertionError(f'Unexpected command: {args}')

            with patch.object(check, 'ROOT', root), \
                 patch.object(check.subprocess, 'check_output', side_effect=fake_check_output), \
                 patch.dict(os.environ, {'_NUXIE_SDK_SNAPSHOT': '1', 'PATH': '/usr/bin'}, clear=True):
                check.pool_cli()
                copied = root / '.nuxie/flutter-cli/bin/flutter'
                self.assertTrue(copied.is_file())
                self.assertTrue(copied.stat().st_mode & 0o200)
                self.assertEqual(os.environ['PATH'], f'{copied.parent}{os.pathsep}/usr/bin')
                self.assertEqual(os.environ['CI'], 'true')
                self.assertEqual(os.environ['FLUTTER_SUPPRESS_ANALYTICS'], 'true')

    def test_pool_cli_materializes_non_external_relative_output_when_missing(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            root = base / 'source'
            root.mkdir()
            exec_root = base / 'bazel/execroot/_main'
            exec_root.mkdir(parents=True)
            rel_binary = Path('bazel-out/k8-fastbuild/bin/flutter_sdk/bin/flutter')
            built = []

            def fake_check_output(args, **kwargs):
                if args[1:] == ['cquery', '@flutter_sdk//:flutter', '--output=files']:
                    return str(rel_binary) + '\n'
                if args[1:] == ['info', 'execution_root']:
                    return str(exec_root) + '\n'
                raise AssertionError(f'Unexpected command: {args}')

            def fake_run(args, *a, **k):
                built.append(args)
                target = exec_root / rel_binary
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text('#!/bin/sh\necho flutter\n')
                target.chmod(0o555)

            with patch.object(check, 'ROOT', root), \
                 patch.object(check.subprocess, 'check_output', side_effect=fake_check_output), \
                 patch.object(check, 'run', side_effect=fake_run), \
                 patch.dict(os.environ, {'_NUXIE_SDK_SNAPSHOT': '1', 'PATH': '/usr/bin'}, clear=True):
                check.pool_cli()
                self.assertEqual(len(built), 1)
                self.assertEqual(built[0][1:], ['build', '@flutter_sdk//:flutter'])
                self.assertTrue((root / '.nuxie/flutter-cli/bin/flutter').is_file())

    def test_pool_cli_skips_outside_snapshot(self):
        with patch.object(check.subprocess, 'check_output', side_effect=AssertionError('should not invoke bazel')), \
             patch.dict(os.environ, {'PATH': '/usr/bin'}, clear=True):
            check.pool_cli()
