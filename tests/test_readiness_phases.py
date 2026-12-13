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

    def test_pool_cli_resolves_external_flutter_sdk_under_output_base_without_execroot_external(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)/'snapshot';root.mkdir()
            output_base=Path(directory)/'output_base'
            flutter_bin=output_base/'external/+_repo_rules+flutter_sdk/bin/flutter'
            flutter_bin.parent.mkdir(parents=True)
            flutter_bin.write_text('#!/bin/sh\n')
            flutter_bin.chmod(0o555)
            # Intentionally omit output_base/execroot/_main/external to mirror a fresh snapshot
            # before any bazel build materializes the execroot external symlink.
            seen=[]
            def fake_check_output(args,cwd=None,text=None):
                seen.append(args[1:])
                if args[1:3]==['cquery','@flutter_sdk//:flutter']:
                    return '\n  external/+_repo_rules+flutter_sdk/bin/flutter  \n\n'
                if args[1:3]==['info','output_base']:
                    return str(output_base)+'\n'
                raise AssertionError(f'Unexpected bazel call: {args}')
            with patch.object(check,'ROOT',root),patch.dict(os.environ,{'_NUXIE_SDK_SNAPSHOT':'1','PATH':'/usr/bin','XDG_CONFIG_HOME':'/readonly/.config'},clear=True),patch.object(check.subprocess,'check_output',side_effect=fake_check_output):
                check.pool_cli()
                copied=root/'.nuxie/flutter-cli/bin/flutter'
                self.assertTrue(copied.is_file())
                self.assertEqual(os.environ['XDG_CONFIG_HOME'],str(root/'.nuxie/config'))
                self.assertTrue((root/'.nuxie/config').is_dir())
                self.assertTrue(os.environ['PATH'].startswith(str(copied.parent)+os.pathsep))
                self.assertEqual(os.environ['CI'],'true')
                self.assertEqual(os.environ['FLUTTER_SUPPRESS_ANALYTICS'],'true')
                # Calling pool_cli again on a reused directory replaces the previous copy cleanly.
                stale=root/'.nuxie/flutter-cli/stale-marker'
                stale.write_text('stale')
                check.pool_cli()
                self.assertFalse(stale.exists())
                self.assertTrue(copied.is_file())
            self.assertEqual(seen,[
                ['cquery','@flutter_sdk//:flutter','--output=files'],
                ['info','output_base'],
                ['cquery','@flutter_sdk//:flutter','--output=files'],
                ['info','output_base'],
            ])

    def test_pool_cli_falls_back_to_execution_root_for_non_external_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)/'snapshot';root.mkdir()
            exec_root=Path(directory)/'execroot/_main'
            flutter_bin=exec_root/'bazel-out/darwin_arm64-fastbuild/bin/flutter_sdk/bin/flutter'
            flutter_bin.parent.mkdir(parents=True)
            flutter_bin.write_text('#!/bin/sh\n')
            flutter_bin.chmod(0o555)
            seen=[]
            def fake_check_output(args,cwd=None,text=None):
                seen.append(args[1:])
                if args[1:3]==['cquery','@flutter_sdk//:flutter']:
                    return 'bazel-out/darwin_arm64-fastbuild/bin/flutter_sdk/bin/flutter\n'
                if args[1:3]==['info','execution_root']:
                    return str(exec_root)+'\n'
                raise AssertionError(f'Unexpected bazel call: {args}')
            with patch.object(check,'ROOT',root),patch.dict(os.environ,{'_NUXIE_SDK_SNAPSHOT':'1','PATH':'/usr/bin'},clear=True),patch.object(check.subprocess,'check_output',side_effect=fake_check_output):
                check.pool_cli()
                self.assertTrue((root/'.nuxie/flutter-cli/bin/flutter').is_file())
            self.assertEqual(seen,[['cquery','@flutter_sdk//:flutter','--output=files'],['info','execution_root']])

    def test_pool_cli_uses_absolute_launcher_without_bazel_info(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)/'snapshot';root.mkdir()
            flutter_bin=Path(directory)/'host_sdk/bin/flutter'
            flutter_bin.parent.mkdir(parents=True)
            flutter_bin.write_text('#!/bin/sh\n')
            flutter_bin.chmod(0o555)
            seen=[]
            def fake_check_output(args,cwd=None,text=None):
                seen.append(args[1:])
                if args[1:3]==['cquery','@flutter_sdk//:flutter']:
                    return str(flutter_bin)+'\n'
                raise AssertionError(f'Unexpected bazel call: {args}')
            with patch.object(check,'ROOT',root),patch.dict(os.environ,{'_NUXIE_SDK_SNAPSHOT':'1','PATH':'/usr/bin'},clear=True),patch.object(check.subprocess,'check_output',side_effect=fake_check_output):
                check.pool_cli()
                self.assertTrue((root/'.nuxie/flutter-cli/bin/flutter').is_file())
            self.assertEqual(seen,[['cquery','@flutter_sdk//:flutter','--output=files']])

    def test_pool_cli_rejects_blank_or_multi_line_cquery_output(self):
        for payload in ('', '   \n\n', 'external/a/bin/flutter\nexternal/b/bin/flutter\n'):
            with tempfile.TemporaryDirectory() as directory:
                root=Path(directory)/'snapshot';root.mkdir()
                with patch.object(check,'ROOT',root),patch.dict(os.environ,{'_NUXIE_SDK_SNAPSHOT':'1','PATH':'/usr/bin'},clear=True),patch.object(check.subprocess,'check_output',return_value=payload):
                    with self.assertRaises(ValueError):
                        check.pool_cli()

    def test_pool_cli_rejects_non_executable_launcher(self):
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory)/'snapshot';root.mkdir()
            flutter_bin=Path(directory)/'host_sdk/bin/flutter'
            flutter_bin.parent.mkdir(parents=True)
            flutter_bin.write_text('#!/bin/sh\n')
            flutter_bin.chmod(0o444)
            with patch.object(check,'ROOT',root),patch.dict(os.environ,{'_NUXIE_SDK_SNAPSHOT':'1','PATH':'/usr/bin'},clear=True),patch.object(check.subprocess,'check_output',return_value=str(flutter_bin)+'\n'):
                with self.assertRaises(ValueError):
                    check.pool_cli()
