#
# CocoaPods specification for nuxie_flutter_native alongside SwiftPM support.
#
# When Flutter Swift Package Manager is enabled (`enable-swift-package-manager: true`),
# Flutter resolves `ios/nuxie_flutter_native/Package.swift` and pulls `nuxie-ios`
# automatically. For CocoaPods-based host apps, this podspec compiles the Flutter
# plugin sources; add the `nuxie-ios` Swift package
# (`https://github.com/nuxieai/nuxie-ios.git`, version `0.12.0` /
# revision `b6e532c41977edf1a4d42c00f0e7a7d45cd3331a`) to the host Runner target
# so the `Nux` and `Nuxie` modules are linked.
#
Pod::Spec.new do |s|
  s.name             = 'nuxie_flutter_native'
  s.version          = '0.12.0'
  s.summary          = 'Native iOS/Android implementation for nuxie_flutter.'
  s.description      = <<-DESC
Native iOS bridge for the Nuxie Flutter SDK supporting SwiftPM and CocoaPods host integration.
                       DESC
  s.homepage         = 'https://nuxie.io'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Nuxie' => 'support@nuxie.io' }
  s.source           = { :path => '.' }
  s.source_files     = 'nuxie_flutter_native/Sources/nuxie_flutter_native/**/*.swift'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.9'

  # Flutter.framework does not contain a i386 slice.
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }
end
