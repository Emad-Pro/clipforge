Pod::Spec.new do |s|
  s.name             = 'clipforge'
  s.version          = '0.1.0'
  s.summary          = 'Render Flutter widgets into MP4 videos.'
  s.description      = <<-DESC
Encodes H.264/AAC MP4 files with AVAssetWriter for the clipforge Flutter package.
Downloaded by pub (not CocoaPods).
                       DESC
  s.homepage         = 'https://github.com/Emad-Pro/clipforge'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'clipforge authors' => 'https://github.com/Emad-Pro/clipforge' }
  s.source           = { :http => 'https://github.com/Emad-Pro/clipforge' }
  s.source_files     = 'clipforge/Sources/clipforge/**/*.swift'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '13.0'
  s.osx.deployment_target = '10.15'
  s.frameworks       = 'AVFoundation', 'CoreMedia', 'CoreVideo', 'Accelerate'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version    = '5.0'
  s.resource_bundles = { 'clipforge_privacy' => ['clipforge/Sources/clipforge/Resources/PrivacyInfo.xcprivacy'] }
end
