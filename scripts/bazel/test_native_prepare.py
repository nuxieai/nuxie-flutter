"""The preparation boundary preserves source edits and source-addressed products."""
import json
import hashlib
import os
import platform
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from native_prepare import checkout, prepare


class NativePreparationTests(unittest.TestCase):
    def setUp(self):
        environment = patch.dict(os.environ, {'NUXIE_CI_RUNNER_POLICY_VERSION': '1', 'NUXIE_NATIVE_PREPARED_ONLY': '0', 'NUXIE_ANDROID_ARTIFACTS': '', 'NUXIE_IOS_ARTIFACTS': '',
                                              'NUXIE_IOS_DEBUG_ARTIFACTS': '', 'NUXIE_IOS_RELEASE_ARTIFACTS': '',
                                              '_NUXIE_POOL_NESTED': '', 'NUXIE_HOMELAB': '', 'NUXIE_EXECUTION': ''})
        environment.start()
        self.addCleanup(environment.stop)
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name).resolve() / 'downstream'
        self.root.mkdir()
        self.upstream = Path(self.temporary.name) / 'upstream'
        self.upstream.mkdir()
        self.git('init', '-q', cwd=self.upstream)
        producer = self.upstream / 'scripts/bazel/sdk.py'
        producer.parent.mkdir(parents=True)
        producer.write_text('''import json
import hashlib
import os
import platform
from pathlib import Path
import sys
args = sys.argv[1:]
out = Path(args[args.index('--output') + 1])
out.mkdir(parents=True, exist_ok=True)
(out / 'invocation.json').write_text(json.dumps(args))
(out / 'env.json').write_text(json.dumps({
    'NUX_RUNTIME_USE_LOCAL': os.environ.get('NUX_RUNTIME_USE_LOCAL'),
    'NUX_MACHINE_USE_LOCAL': os.environ.get('NUX_MACHINE_USE_LOCAL'),
    '_NUXIE_POOL_NESTED': os.environ.get('_NUXIE_POOL_NESTED'),
    'PYTHONDONTWRITEBYTECODE': os.environ.get('PYTHONDONTWRITEBYTECODE'),
}))
import subprocess
revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
sdk = 'ios' if '--configuration' in args else 'android'
artifact = out / 'product.a'
artifact.write_bytes(b'synthetic prepared product')
receipt = {'schemaVersion': 1, 'sdk': sdk, 'sourceRevision': revision, 'sourceDirty': False,
           'artifacts': [{'path': artifact.name, 'size': artifact.stat().st_size,
                          'sha256': hashlib.sha256(artifact.read_bytes()).hexdigest()}]}
if sdk == 'ios':
    receipt['products'] = [{'platform': 'ios-simulator', 'configuration': args[args.index('--configuration') + 1],
                            'architectures': [args[args.index('--architecture') + 1]]}]
(out / 'sdk-artifacts.json').write_text(json.dumps(receipt))
''')
        (self.upstream / 'SDK.txt').write_text('original SDK source\n')
        self.git('add', '.', cwd=self.upstream)
        self.git('-c', 'user.name=Native test', '-c', 'user.email=test@nuxie.test', 'commit', '-qm', 'fixture', cwd=self.upstream)
        self.revision = self.git('rev-parse', 'HEAD', cwd=self.upstream).strip()
        self.pin = {'repository': str(self.upstream), 'revision': self.revision}
        (self.root / 'NATIVE-PINS.json').write_text(json.dumps({'android': self.pin}))

    def git(self, *arguments, cwd):
        return subprocess.check_output(['git', *arguments], cwd=cwd, text=True, stderr=subprocess.DEVNULL)

    def test_clean_source_and_maven_products_belong_to_downstream(self):
        for policy_version in ('1', '2'):
            with self.subTest(policy_version=policy_version), patch.dict(os.environ, {'NUXIE_CI_RUNNER_POLICY_VERSION': policy_version}):
                prepare(self.root, ['android'])
                source = self.root / '.native/android'
                self.assertEqual(self.git('rev-parse', 'HEAD', cwd=source).strip(), self.revision)
                output = self.root / '.native/artifacts/android'
                args = json.loads((output / 'invocation.json').read_text())
                self.assertIn('0.2.0-' + self.revision, args)
                self.assertIn(str(output), args)
                expected_env = {
                    'NUX_RUNTIME_USE_LOCAL': '0',
                    'NUX_MACHINE_USE_LOCAL': '0',
                    '_NUXIE_POOL_NESTED': '1' if policy_version == '2' else '',
                    'PYTHONDONTWRITEBYTECODE': '1' if policy_version == '2' else None,
                }
                self.assertEqual(json.loads((output / 'env.json').read_text()), expected_env)
                self.assertFalse((self.upstream / '.native').exists())

    def test_local_execution_prevents_nested_pool_redispatch_in_pinned_producer(self):
        output = self.root / '.native/artifacts/android/env.json'
        for variable, value in (('NUXIE_EXECUTION', 'local'), ('NUXIE_HOMELAB', '0')):
            with self.subTest(variable=variable):
                output.unlink(missing_ok=True)
                with patch.dict(os.environ, {variable: value}):
                    prepare(self.root, ['android'])
                env = json.loads(output.read_text())
                self.assertEqual(env['_NUXIE_POOL_NESTED'], '1')

    def test_modified_native_source_is_preserved(self):
        (self.root / '.native').mkdir()
        source, _ = checkout(self.root, 'android', self.pin)
        owned = source / 'SDK.txt'
        owned.write_text('user edit\n')
        with self.assertRaisesRegex(ValueError, 'Preserving modified'):
            checkout(self.root, 'android', self.pin)
        self.assertEqual(owned.read_text(), 'user edit\n')
        self.assertEqual(self.git('rev-parse', 'HEAD', cwd=source).strip(), self.revision)

    def test_maven_publication_override_is_checkout_specific(self):
        output = self.root / 'android/maven'
        prepare(self.root, ['android'], android_output=output)
        self.assertTrue((output / 'invocation.json').is_file())
        self.assertFalse((self.root / '.native/artifacts/android').exists())

    def test_supplied_products_are_verified_without_cloning(self):
        product = Path(self.temporary.name) / 'prepared'
        product.mkdir()
        artifact = product / 'sdk.aar'
        artifact.write_bytes(b'prepared SDK')
        receipt = product / 'sdk-artifacts.json'
        receipt.write_text(json.dumps({'schemaVersion': 1, 'sdk': 'android',
            'sourceRevision': self.revision, 'sourceDirty': False,
            'artifacts': [{'path': 'sdk.aar', 'size': artifact.stat().st_size,
                           'sha256': hashlib.sha256(artifact.read_bytes()).hexdigest()}]}))
        with patch.dict(os.environ, {'NUXIE_ANDROID_ARTIFACTS': str(product)}):
            result = prepare(self.root, ['android'])
            self.assertEqual(result['android'], receipt)
            self.assertFalse((self.root / '.native/android').exists())
            artifact.write_bytes(b'altered SDK')
            with self.assertRaisesRegex(ValueError, 'changed'):
                prepare(self.root, ['android'])

    def test_relative_product_override_is_rejected(self):
        with patch.dict(os.environ, {'NUXIE_ANDROID_ARTIFACTS': 'relative/products'}):
            with self.assertRaisesRegex(ValueError, 'absolute'):
                prepare(self.root, ['android'])

    def ios_fixture(self, name, configuration, revision=None):
        products = self.root / name
        products.mkdir()
        manifest = products / 'sdk-artifacts.json'
        artifact = b'independent native fixture'
        (products / 'product.a').write_bytes(artifact)
        manifest.write_text(json.dumps({
            'schemaVersion': 1, 'sdk': 'ios', 'sourceRevision': revision or self.revision, 'sourceDirty': False,
            'products': [{'platform': 'ios-simulator', 'configuration': configuration, 'architectures': [platform.machine()]}],
            'artifacts': [{'path': 'product.a', 'size': len(artifact), 'sha256': hashlib.sha256(artifact).hexdigest()}],
        }))
        (self.root / 'NATIVE-PINS.json').write_text(json.dumps({'ios': self.pin}))
        return manifest

    def test_each_ios_configuration_selects_its_original_producer_receipt(self):
        debug = self.ios_fixture('debug', 'Debug')
        release = self.ios_fixture('release', 'Release')
        with patch.dict(os.environ, {'NUXIE_IOS_DEBUG_ARTIFACTS': str(debug.parent),
                                    'NUXIE_IOS_RELEASE_ARTIFACTS': str(release),
                                    'NUXIE_IOS_ARTIFACTS': str(self.root / 'unused-legacy-manifest')}):
            self.assertEqual(prepare(self.root, ['ios'], configuration='Debug'), {'ios': debug})
            self.assertEqual(prepare(self.root, ['ios'], configuration='Release'), {'ios': release})
        self.assertFalse((self.root / '.native/ios').exists())
        self.assertEqual(json.loads(debug.read_text())['products'][0]['configuration'], 'Debug')
        self.assertEqual(json.loads(release.read_text())['products'][0]['configuration'], 'Release')

    def test_legacy_ios_override_remains_the_fallback(self):
        for configuration in ('Debug', 'Release'):
            with self.subTest(configuration=configuration):
                manifest = self.ios_fixture('legacy-' + configuration, configuration)
                with patch.dict(os.environ, {'NUXIE_IOS_ARTIFACTS': str(manifest)}):
                    self.assertEqual(prepare(self.root, ['ios'], configuration=configuration), {'ios': manifest})
        self.assertFalse((self.root / '.native/ios').exists())

    def test_wrong_ios_configuration_does_not_fall_back(self):
        wrong = self.ios_fixture('wrong-configuration', 'Release')
        fallback = self.ios_fixture('fallback', 'Debug')
        with patch.dict(os.environ, {'NUXIE_IOS_DEBUG_ARTIFACTS': str(wrong), 'NUXIE_IOS_ARTIFACTS': str(fallback)}):
            with self.assertRaisesRegex(ValueError, 'requested Debug configuration'):
                prepare(self.root, ['ios'], configuration='Debug')
        self.assertFalse((self.root / '.native/ios').exists())

    def test_wrong_ios_platform_or_architecture_cannot_select_another_preparation(self):
        selected = self.ios_fixture('selected-slice', 'Debug')
        original = json.loads(selected.read_text())
        for change in [{'platform': 'ios-device'}, {'architectures': ['wrong-host']}]:
            value = dict(original, products=[dict(original['products'][0], **change)])
            selected.write_text(json.dumps(value))
            with self.subTest(change=change), patch.dict(os.environ, {'NUXIE_IOS_DEBUG_ARTIFACTS': str(selected)}):
                with self.assertRaisesRegex(ValueError, 'simulator platform and host architecture'):
                    prepare(self.root, ['ios'])
        self.assertFalse((self.root / '.native/ios').exists())

    def test_wrong_ios_revision_does_not_fall_back(self):
        wrong = self.ios_fixture('wrong-revision', 'Debug', '0' * 40)
        fallback = self.ios_fixture('fallback', 'Debug')
        with patch.dict(os.environ, {'NUXIE_IOS_DEBUG_ARTIFACTS': str(wrong), 'NUXIE_IOS_ARTIFACTS': str(fallback)}):
            with self.assertRaisesRegex(ValueError, 'NATIVE-PINS'):
                prepare(self.root, ['ios'], configuration='Debug')
        self.assertFalse((self.root / '.native/ios').exists())

    def test_symlinked_native_parent_or_lock_is_rejected(self):
        outside = Path(self.temporary.name) / 'outside'
        outside.mkdir()
        native = self.root / '.native'
        native.symlink_to(outside, target_is_directory=True)
        with self.assertRaisesRegex(ValueError, 'symlinked native'):
            prepare(self.root, ['android'])
        self.assertEqual(list(outside.iterdir()), [])
        native.unlink()
        native.mkdir()
        (native / '.prepare.lock').symlink_to(outside / 'lock')
        with self.assertRaisesRegex(ValueError, 'symlinked native'):
            prepare(self.root, ['android'])
        self.assertFalse((outside / 'lock').exists())


if __name__ == '__main__':
    unittest.main()
