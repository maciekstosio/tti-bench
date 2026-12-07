require_relative '../../../shared/ios/xcodeproj'

ROOT = File.expand_path(File.join(File.dirname(__FILE__), '..'))

# Configurations: plain Release, instrumented, and optimised with the profile.
project, target = ExampleProject.create(
  root: ROOT,
  name: 'PgoIOS',
  configurations: %w[ReleaseGenerate ReleaseOptimize],
  sources: %w[main.m AppDelegate.m ProfileDump.m Workload.c SwiftWorkload.swift],
  headers: %w[AppDelegate.h ProfileDump.h Workload.h PgoIOS-Bridging-Header.h],
)

target.build_configurations.each do |c|
  c.build_settings['SWIFT_OBJC_BRIDGING_HEADER'] = 'Sources/PgoIOS-Bridging-Header.h'

  next if c.name == 'Release'

  # One setting picks the family for the whole app. Swift and Clang code write
  # their counters into the same profile, whose header names a single family,
  # so the two compilers must never be instrumented differently. Deriving both
  # sets of flags from PGO_FAMILY makes that impossible to get wrong.
  #
  #   xcodebuild ... PGO_FAMILY=ir   (default)
  #   xcodebuild ... PGO_FAMILY=frontend
  c.build_settings['PGO_FAMILY'] = 'ir'

  case c.name
  when 'ReleaseGenerate'
    c.build_settings.merge!(
      'PGO_CFLAGS_ir' => '-fprofile-generate -mllvm -static-func-full-module-prefix=false',
      'PGO_CFLAGS_frontend' => '-fprofile-instr-generate',
      # The IR family is a frontend option in Swift. Passed to swiftc without
      # -Xfrontend, -ir-profile-generate is accepted and instruments nothing.
      'PGO_SWIFT_FLAGS_ir' => '-Xfrontend -ir-profile-generate -Xllvm -static-func-full-module-prefix=false',
      'PGO_SWIFT_FLAGS_frontend' => '-profile-generate',
      'OTHER_CFLAGS' => '$(inherited) $(PGO_CFLAGS_$(PGO_FAMILY))',
      'OTHER_SWIFT_FLAGS' => '$(inherited) $(PGO_SWIFT_FLAGS_$(PGO_FAMILY))',
      # Linking through clang with the generate flag pulls in the profile
      # runtime.
      'OTHER_LDFLAGS' => '$(inherited) $(PGO_CFLAGS_$(PGO_FAMILY))',
      'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) PGO_GENERATE=1',
    )
  when 'ReleaseOptimize'
    c.build_settings.merge!(
      'PGO_PROFILE' => '$(SRCROOT)/config/merged-$(PGO_FAMILY).profdata',
      'PGO_CFLAGS_ir' => '-fprofile-use=$(PGO_PROFILE) -mllvm -static-func-full-module-prefix=false',
      'PGO_CFLAGS_frontend' => '-fprofile-instr-use=$(PGO_PROFILE)',
      'PGO_SWIFT_FLAGS_ir' => '-Xfrontend -ir-profile-use=$(PGO_PROFILE) -Xllvm -static-func-full-module-prefix=false',
      'PGO_SWIFT_FLAGS_frontend' => '-profile-use=$(PGO_PROFILE)',
      'OTHER_CFLAGS' => '$(inherited) $(PGO_CFLAGS_$(PGO_FAMILY))',
      'OTHER_SWIFT_FLAGS' => '$(inherited) $(PGO_SWIFT_FLAGS_$(PGO_FAMILY))',
    )
  end
end

project.save
puts "wrote #{project.path}"
