# The part of an Xcode project the iOS examples have in common. Each example's
# scripts/gen_project.rb calls ExampleProject.create and then adds the build
# settings that belong to its own technique.
#
# Needs the xcodeproj gem.

require 'xcodeproj'
require 'fileutils'

module ExampleProject
  # Writes <root>/<name>.xcodeproj from scratch, with a Release configuration
  # plus the ones named in configurations, and returns the project and its
  # single app target. Files in sources are compiled, files in headers are only
  # listed, and both are looked up in <root>/Sources.
  def self.create(root:, name:, configurations:, sources:, headers:)
    path = File.join(root, "#{name}.xcodeproj")
    FileUtils.rm_rf(path)
    project = Xcodeproj::Project.new(path)

    configurations.each { |c| project.add_build_configuration(c, :release) }
    project.build_configurations.each do |c|
      c.build_settings.merge!(
        'SDKROOT' => 'iphoneos',
        'IPHONEOS_DEPLOYMENT_TARGET' => '17.0',
        'ONLY_ACTIVE_ARCH' => 'NO',
        'CLANG_ENABLE_OBJC_ARC' => 'YES',
        'GCC_C_LANGUAGE_STANDARD' => 'gnu17',
        'CLANG_CXX_LANGUAGE_STANDARD' => 'gnu++20',
        'SWIFT_VERSION' => '5.0',
        'CODE_SIGNING_ALLOWED' => 'NO',
        'CODE_SIGN_IDENTITY' => '',
      )
    end

    target = project.new_target(:application, name, :ios, '17.0')

    # new_target adds a reference to Foundation.framework inside the SDK that
    # happens to be installed, which pins an SDK version into the project file
    # and breaks on a machine with a different Xcode. Clang autolinks
    # Foundation and UIKit from the module imports anyway, so drop the
    # reference and the phase.
    target.frameworks_build_phase.clear
    project.frameworks_group.clear

    group = project.new_group('Sources', 'Sources')
    sources.each { |f| target.add_file_references([group.new_reference(f)]) }
    (headers + ['Info.plist']).each { |f| group.new_reference(f) }

    target.build_configurations.each do |c|
      c.build_settings.merge!(
        'PRODUCT_NAME' => name,
        'PRODUCT_BUNDLE_IDENTIFIER' => "com.swmansion.#{name}",
        'INFOPLIST_FILE' => 'Sources/Info.plist',
        'GENERATE_INFOPLIST_FILE' => 'NO',
        'TARGETED_DEVICE_FAMILY' => '1',
        'GCC_OPTIMIZATION_LEVEL' => 's',
        'SWIFT_OPTIMIZATION_LEVEL' => '-O',
        # Swift mangles the module name into every symbol, so it has to match
        # between the build that records a profile and the one that uses it.
        'PRODUCT_MODULE_NAME' => name,
        'SWIFT_OBJC_INTERFACE_HEADER_NAME' => "#{name}-Swift.h",
        # Keep the demo functions visible even though nothing external calls
        # them.
        'GCC_SYMBOLS_PRIVATE_EXTERN' => 'NO',
      )
    end

    [project, target]
  end
end
