require 'json'
package = JSON.parse(File.read(File.join(__dir__, '..', 'package.json')))

Pod::Spec.new do |s|
  s.name           = 'AVIRAMediaCore'
  s.version        = package['version']
  s.summary        = 'A.V.I.R.A. native media core'
  s.description    = 'Native proxy preparation boundary for the A.V.I.R.A. creative studio.'
  s.authors        = 'VECTRA TECHNOLOGIES'
  s.homepage       = 'https://github.com/alexkaiseroviu-cyber/avira-creative-studio'
  s.license        = { :type => 'MIT' }
  s.source         = { :git => 'https://github.com/alexkaiseroviu-cyber/avira-creative-studio.git', :branch => 'main' }
  s.platforms      = { :ios => '16.4' }
  s.swift_version  = '5.9'
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.frameworks = 'AVFoundation', 'CoreGraphics', 'ImageIO', 'CoreImage', 'CoreVideo', 'UniformTypeIdentifiers'
  s.source_files = '**/*.swift'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'SWIFT_COMPILATION_MODE' => 'wholemodule'
  }
end
