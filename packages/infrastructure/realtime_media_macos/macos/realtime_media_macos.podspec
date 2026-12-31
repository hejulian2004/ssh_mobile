# CocoaPods specification for the macOS single-window realtime media plugin.
Pod::Spec.new do |s|
  s.name             = 'realtime_media_macos'
  s.version          = '0.1.0'
  s.summary          = 'macOS ScreenCaptureKit and VideoToolbox sender for realtime screen sharing.'
  s.description      = 'Captures one explicitly selected macOS application window with ScreenCaptureKit, encodes H.264 Annex-B via VideoToolbox, and pushes directly into the loaded Rust network_ffi realtime media owner.'
  s.homepage         = 'https://github.com/hejulian2004/ssh_mobile'
  s.license          = { :file => '../README.md' }
  s.author           = { 'SSH Mobile Contributors' => 'dev@sshmobile.local' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  s.platform         = :osx, '12.0'
  s.frameworks       = 'VideoToolbox', 'CoreMedia', 'CoreVideo', 'CoreGraphics', 'AppKit'
  s.weak_frameworks  = 'ScreenCaptureKit'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version    = '5.0'
end
