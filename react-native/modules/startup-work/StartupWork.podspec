require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "StartupWork"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = "https://github.com/maciekstosio/tti-bench/tree/main/react-native"
  s.license      = "MIT"
  s.authors      = "Software Mansion"
  s.platforms    = { :ios => min_ios_version_supported }
  # Never published. CocoaPods wants the field, and for a pod installed from a
  # path it reads nothing from it.
  s.source       = { :git => "https://github.com/maciekstosio/tti-bench.git", :tag => s.version.to_s }
  s.swift_version = "5.0"

  # shared/ holds the call that writes the profile, one file for both
  # platforms. The Android library compiles the same one.
  s.source_files = "ios/**/*.{h,hpp,m,mm,c,cpp,swift}", "shared/**/*.{h,c}"

  # A pod with Swift in it gets an umbrella header, which Swift reads as plain
  # Objective-C. Only the header Swift needs is public. The rest, the C++ one
  # and the module's own among them, stay inside the pod, because they would
  # not compile there.
  s.public_header_files = "ios/generated/Workload.h"

  install_modules_dependencies(s)
end
