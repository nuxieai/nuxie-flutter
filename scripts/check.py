#!/usr/bin/env python3
"""Readiness checks, with explicit portable, Android and iOS execution seams."""
import argparse
import hashlib
import json
import os
import platform
import re
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parent.parent
PINNED_FLUTTER_VERSION = '3.41.4'


def run(args, cwd=ROOT, env=None):
    print('+ ' + ' '.join(args), flush=True)
    subprocess.run(args, cwd=cwd, env=env, check=True)


def flutter_machine_version(executable='flutter'):
    try:
        raw = subprocess.check_output([str(executable), '--version', '--machine'], text=True, timeout=120)
    except (FileNotFoundError, subprocess.CalledProcessError, subprocess.TimeoutExpired, OSError):
        return None
    try:
        parsed = json.loads(raw)
    except json.JSONDecodeError:
        return None
    return parsed if isinstance(parsed, dict) else None


def _configure_flutter_env(bin_dir, snapshot=False, root=None):
    base_root = ROOT if root is None else Path(root)
    config_home = base_root / '.nuxie/config'
    config_home.mkdir(parents=True, exist_ok=True)
    os.environ['XDG_CONFIG_HOME'] = str(config_home)
    entries = [entry for entry in os.environ.get('PATH', '').split(os.pathsep) if entry]
    target = str(bin_dir)
    os.environ['PATH'] = os.pathsep.join([target, *(entry for entry in entries if entry != target)])
    if snapshot:
        os.environ['CI'] = 'true'
    os.environ['FLUTTER_SUPPRESS_ANALYTICS'] = 'true'


def bazel_flutter_cli(replace=False, root=None):
    """Materialize the declared Bazel @flutter_sdk into a writable checkout copy."""
    base_root = ROOT if root is None else Path(root)
    snapshot = os.environ.get('_NUXIE_SDK_SNAPSHOT') == '1'
    destination = base_root / '.nuxie/flutter-cli'
    stamp = destination / '.nuxie-flutter-version'
    flutter_bin = destination / 'bin/flutter'
    if (not replace and flutter_bin.is_file() and os.access(flutter_bin, os.X_OK)
            and stamp.is_file() and stamp.read_text().strip() == PINNED_FLUTTER_VERSION):
        _configure_flutter_env(destination / 'bin', snapshot=snapshot, root=base_root)
        return destination
    config_home = base_root / '.nuxie/config'
    config_home.mkdir(parents=True, exist_ok=True)
    os.environ['XDG_CONFIG_HOME'] = str(config_home)
    launcher = str(base_root / 'scripts/bazel/bazel.sh')
    files = [
        line.strip()
        for line in subprocess.check_output([launcher, 'cquery', '@flutter_sdk//:flutter', '--output=files'], cwd=base_root, text=True).splitlines()
        if line.strip()
    ]
    if len(files) != 1: raise ValueError('Expected the declared host Flutter launcher')
    binary = Path(files[0])
    if not binary.is_absolute():
        root_key = 'output_base' if binary.parts[:1] == ('external',) else 'execution_root'
        base = Path(subprocess.check_output([launcher, 'info', root_key], cwd=base_root, text=True).strip())
        binary = base / binary
    resolved = binary.resolve(strict=True)
    if not (resolved.is_file() and os.access(resolved, os.X_OK) and len(resolved.parents) >= 2):
        raise ValueError(f'Expected an executable host Flutter launcher under an SDK root: {resolved}')
    sdk = resolved.parents[1]
    if destination.is_symlink() or destination.is_file():
        destination.unlink()
    elif destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(sdk, destination, symlinks=True)
    for path in [destination, *destination.rglob('*')]:
        if not path.is_symlink(): path.chmod(path.stat().st_mode | 0o200)
    stamp.write_text(PINNED_FLUTTER_VERSION + '\n')
    _configure_flutter_env(destination / 'bin', snapshot=snapshot, root=base_root)
    return destination


def ensure_flutter_cli(require_dart=True, environment=None, root=None):
    """Ensure the pinned Flutter CLI is on PATH, using Bazel @flutter_sdk when needed."""
    base_root = ROOT if root is None else Path(root)
    env = os.environ if environment is None else environment
    if env.get('_NUXIE_SDK_SNAPSHOT') == '1':
        return bazel_flutter_cli(replace=True, root=base_root)
    if env.get('NUXIE_USE_BAZEL_FLUTTER') == '1':
        return bazel_flutter_cli(replace=False, root=base_root)
    info = flutter_machine_version('flutter')
    if info and info.get('frameworkVersion') == PINNED_FLUTTER_VERSION and (not require_dart or shutil.which('dart')):
        return None
    return bazel_flutter_cli(replace=False, root=base_root)


def pool_cli():
    """Use the declared Flutter version in a writable, request-owned SDK copy."""
    return ensure_flutter_cli()


def check(selected='all', phase=False):
    if selected not in ('portable', 'android', 'ios', 'all'):
        raise ValueError('Select portable, android, ios or all')
    ios = selected in ('ios', 'all')
    android = selected in ('android', 'all')
    if ios and sys.platform != 'darwin':
        raise ValueError('iOS Flutter readiness requires macOS for the simulator build')
    if not phase or selected == 'portable':
        # Public platform checks include the portable contracts. Full pool
        # readiness schedules these contracts once in its portable phase.
        fixtures = ROOT / 'packages/nuxie_flutter_native/test/fixtures'
        for entry in json.loads((fixtures / 'PROVENANCE.json').read_text())['files']:
            if hashlib.sha256((fixtures / entry['file']).read_bytes()).hexdigest() != entry['sha256']:
                raise ValueError('Fixture hash mismatch: ' + entry['file'])
    pool_cli()
    if not phase or selected == 'portable':
        run([sys.executable, 'scripts/bazel/sdk.py', 'check'])
    native = ROOT / 'packages/nuxie_flutter_native'
    run(['flutter', 'pub', 'get'], native)
    if not phase or selected == 'portable':
        run(['dart', 'run', 'pigeon', '--input', 'pigeons/nuxie_bridge.dart'], native)
        run(['git', 'diff', '--exit-code', '--',
             'packages/nuxie_flutter_native/lib/src/generated',
             'packages/nuxie_flutter_native/android/src/main/kotlin/io/nuxie/flutter/nativeplugin/NuxieBridge.g.kt',
             'packages/nuxie_flutter_native/ios/nuxie_flutter_native/Sources/nuxie_flutter_native/NuxieBridge.g.swift'])
    if selected == 'portable':
        return
    # build-native owns one preparation of exactly the selected platforms.
    run([sys.executable, 'scripts/bazel/sdk.py', 'build-native', '--platform', selected])
    example = ROOT / 'packages/nuxie_flutter/example'
    env = dict(os.environ)
    for key in ('NUXIE_IOS_SDK_PATH', 'NUX_RUNTIME_USE_LOCAL', 'NUX_MACHINE_USE_LOCAL', 'NUXIE_ANDROID_SDK_PATH'):
        env.pop(key, None)
    run(['flutter', 'pub', 'get'], example, env)
    if ios:
        run(['flutter', 'build', 'ios', '--simulator', '--debug', '--config-only'], example, env)
        simulator_arch = platform.machine()
        if simulator_arch not in ('arm64', 'x86_64'):
            raise ValueError('Unsupported simulator host architecture: ' + simulator_arch)
        workers = env.get('NUXIE_BAZEL_CPU', '2')
        if not re.fullmatch(r'[1-9][0-9]*', workers):
            raise ValueError('iOS workers must be a positive integer')
        isolated = (
            ['-derivedDataPath', str(ROOT / '.nuxie/ios-derived-data')]
            if (
                os.environ.get('_NUXIE_SDK_SNAPSHOT') == '1'
                or os.environ.get('NUXIE_CI_RUNNER_POLICY_VERSION') == '2'
                or os.environ.get('CI') in ('1', 'true')
            )
            else []
        )
        run(['xcodebuild', *isolated, '-jobs', workers, '-workspace', 'Runner.xcworkspace', '-scheme', 'Runner',
             '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-destination', 'generic/platform=iOS Simulator',
             'ARCHS=' + simulator_arch, 'CODE_SIGNING_ALLOWED=NO', 'build'], example / 'ios', env)
    if android:
        # Direct Gradle compiles the real Dart/plugin consumer using JAVA_HOME.
        flutter = json.loads(subprocess.check_output(['flutter', '--version', '--machine'], text=True))
        wrapper = Path(flutter['flutterRoot']) / 'bin/cache/artifacts/gradle_wrapper'
        for relative in ('gradlew', 'gradlew.bat', 'gradle/wrapper/gradle-wrapper.jar'):
            target = example / 'android' / relative
            if not target.exists():
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(wrapper / relative, target)
        (example / 'android/gradlew').chmod(0o755)
        run(['./gradlew', '--no-daemon', '--max-workers=' + ('1' if os.environ.get('NUXIE_CI_RUNNER_POLICY_VERSION') == '2' else '2'),
             '--init-script', str(ROOT / 'scripts/gradle/prepared-native-sdk.init.gradle'),
             '-DnuxieFlutterRepoRoot=' + str(ROOT), ':app:assembleDebug'], example / 'android', env)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--phase', choices=['portable', 'android', 'ios'])
    parser.add_argument('--platform', choices=['portable', 'android', 'ios', 'all'], default='all')
    args = parser.parse_args()
    selected = args.phase or args.platform
    from pool import dispatch
    status = dispatch('check', ['--phase' if args.phase else '--platform', selected])
    if status is not None: raise SystemExit(status)
    check(selected, phase=args.phase is not None)


if __name__ == '__main__':
    main()
