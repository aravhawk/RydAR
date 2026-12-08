#!/usr/bin/env ruby
# Adds the RydARUITests UI test target and its shared scheme to ios/RydAR.xcodeproj. Run once; it does nothing when the
# target already exists, so the committed project and this script stay in step.
#
#   gem install xcodeproj && ruby tools/ci/add_ui_tests.rb
#
# The source folder ios/RydARUITests is a file-system synchronized group like the app and unit test folders, so adding
# a Swift file there needs no project edit. The default RydAR scheme is not touched: UI tests need the host agent
# (tools/ci/sim_host_agent.py) and run through the RydARUITests scheme instead. No signing setting is changed.
require "xcodeproj"

ROOT = File.expand_path("../..", __dir__)
PROJECT = File.join(ROOT, "ios", "RydAR.xcodeproj")
NAME = "RydARUITests"

project = Xcodeproj::Project.open(PROJECT)
if project.targets.any? { |t| t.name == NAME }
  puts "#{NAME} already present"
  exit 0
end

app = project.targets.find { |t| t.name == "RydAR" } or abort "RydAR target not found"
unit = project.targets.find { |t| t.name == "RydARTests" } or abort "RydARTests target not found"

target = project.new_target(:ui_test_bundle, NAME, :ios, "17.0")
target.add_dependency(app)
target.frameworks_build_phase.files.dup.each(&:remove_from_project)
project.frameworks_group.recursive_children.dup.each(&:remove_from_project)
project.frameworks_group.remove_from_project

group = project.new(Xcodeproj::Project::Object::PBXFileSystemSynchronizedRootGroup)
group.path = NAME
group.source_tree = "<group>"
project.main_group.children.insert(project.main_group.children.index { |c| c.display_name == "RydARTests" } + 1, group)
target.file_system_synchronized_groups << group

unit_settings = unit.build_configurations.find { |c| c.name == "Debug" }.build_settings
target.build_configurations.each do |config|
  settings = config.build_settings
  settings["CODE_SIGN_STYLE"] = "Automatic"
  settings["CURRENT_PROJECT_VERSION"] = unit_settings["CURRENT_PROJECT_VERSION"]
  settings["DEVELOPMENT_TEAM"] = unit_settings["DEVELOPMENT_TEAM"]
  settings["GENERATE_INFOPLIST_FILE"] = "YES"
  settings["IPHONEOS_DEPLOYMENT_TARGET"] = "17.0"
  settings["MARKETING_VERSION"] = unit_settings["MARKETING_VERSION"]
  settings["PRODUCT_BUNDLE_IDENTIFIER"] = "org.rydar.app.uitests"
  settings["PRODUCT_NAME"] = "$(TARGET_NAME)"
  settings["SWIFT_VERSION"] = "5.0"
  settings["TARGETED_DEVICE_FAMILY"] = "1"
  settings["TEST_TARGET_NAME"] = "RydAR"
  settings.delete("SDKROOT") if settings["SDKROOT"].nil?
end

attributes = project.root_object.attributes["TargetAttributes"] ||= {}
attributes[target.uuid] = { "CreatedOnToolsVersion" => "27.1", "TestTargetID" => app.uuid }

scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(app)
scheme.add_build_target(target, false)
scheme.add_test_target(target)
scheme.add_test_target(unit)
scheme.set_launch_target(app)
scheme.test_action.build_configuration = "Debug"
scheme.launch_action.build_configuration = "Debug"
scheme.analyze_action.build_configuration = "Debug"
scheme.archive_action.build_configuration = "Release"
scheme.profile_action.build_configuration = "Release"
scheme.save_as(PROJECT, NAME, true)

project.save
puts "added #{NAME} (#{target.uuid}) and scheme #{NAME}"
