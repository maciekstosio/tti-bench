require_relative '../../../shared/ios/xcodeproj'

ROOT = File.expand_path(File.join(File.dirname(__FILE__), '..'))

# Configurations: plain Release, instrumented, and order-file-consuming.
project, target = ExampleProject.create(
  root: ROOT,
  name: 'OrderFilesIOS',
  configurations: %w[ReleaseGenerateOrderFile ReleaseConsumeOrderFile],
  sources: %w[main.m AppDelegate.m ObjcWorker.m ProfileDump.m CModule.c Startup.mm
              CppModule.cpp SwiftWork.swift],
  headers: %w[AppDelegate.h ObjcWorker.h ProfileDump.h CModule.h Startup.h CppModule.hpp],
)

target.build_configurations.each do |c|
  c.build_settings['DEAD_CODE_STRIPPING'] = 'YES'

  case c.name
  when 'ReleaseGenerateOrderFile'
    c.build_settings['OTHER_CFLAGS']  = '$(inherited) -fprofile-generate -ftemporal-profile'
    # Swift has no -ftemporal-profile of its own. -Xfrontend carries
    # -ir-profile-generate past swift-driver, which drops it otherwise, and
    # -Xllvm switches on the timestamps inside the pass that flag makes run.
    c.build_settings['OTHER_SWIFT_FLAGS'] =
      '$(inherited) -Xfrontend -ir-profile-generate -Xllvm -pgo-temporal-instrumentation'
    c.build_settings['OTHER_LDFLAGS'] = '$(inherited) -fprofile-generate'
    c.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] = '$(inherited) ORDER_FILE=1'
    c.build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = '$(inherited) ORDER_FILE'
  when 'ReleaseConsumeOrderFile'
    c.build_settings['OTHER_LDFLAGS'] =
      '$(inherited) -Wl,-order_file,$(SRCROOT)/config/order.txt ' \
      '-Wl,-order_file_statistics'
  end
end

project.save
puts "wrote #{project.path}"
