Pod::Spec.new do |s|
  s.name = 'nearby_bluetooth'
  s.version = '0.1.0'
  s.summary = 'Opt-in nearby device discovery'
  s.homepage = 'https://flutter.dev'
  s.license = { :type => 'Proprietary' }
  s.author = 'SSH Mobile'
  s.source = { :path => '.' }
  s.source_files = 'Classes/**/*.swift'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.swift_version = '5.0'
  s.frameworks = 'CoreBluetooth'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
