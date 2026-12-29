Pod::Spec.new do |s|
  s.name             = 'desktop_input_sharing'
  s.version          = '0.1.0'
  s.summary          = 'Cross-platform desktop keyboard and mouse sharing plugin.'
  s.description      = 'Captures and injects desktop keyboard/mouse input, syncs clipboard and drag promises, and manages menu-bar keep-alive.'
  s.homepage         = 'https://github.com/hejulian2004/ssh_mobile'
  s.license          = { :file => '../README.md' }
  s.author           = { 'SSH Mobile Contributors' => 'dev@sshmobile.local' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  s.platform         = :osx, '12.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version    = '5.0'
end
