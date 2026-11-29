#!/bin/sh
set -e

cd "$CI_PRIMARY_REPOSITORY_PATH"

git clone https://github.com/flutter/flutter.git --depth 1 -b stable $HOME/flutter
export PATH="$PATH:$HOME/flutter/bin"

flutter config --no-enable-swift-package-manager
flutter doctor
flutter pub get
flutter precache --ios

# App Store Connect rejects an upload whose build number was already used
# for this version, so give every Xcode Cloud build a new, higher number:
# pubspec's build number + Xcode Cloud's own run counter ($CI_BUILD_NUMBER).
# The version name (e.g. 1.0.3) still comes from pubspec.yaml.
BUILD_NAME=$(grep '^version:' pubspec.yaml | sed -E 's/version: *([^+]*).*/\1/')
PUBSPEC_BUILD=$(grep '^version:' pubspec.yaml | sed -E 's/.*\+([0-9]+).*/\1/')
BUILD_NUMBER=$((PUBSPEC_BUILD + ${CI_BUILD_NUMBER:-0}))
echo "Building $BUILD_NAME ($BUILD_NUMBER)"
flutter build ios --config-only --release --no-codesign \
  --build-name="$BUILD_NAME" --build-number="$BUILD_NUMBER"

cd ios

gem install xcodeproj --user-install
export GEM_HOME="$(ruby -e 'puts Gem.user_dir')"
export PATH="$GEM_HOME/bin:$PATH"

ruby -e '
require "xcodeproj"

project_path = "Runner.xcodeproj"
project = Xcodeproj::Project.open(project_path)
target = project.targets.find { |t| t.name == "Runner" }
group = project.main_group.find_subpath("Runner", true)

file_name = "SceneDelegate.swift"
existing = target.source_build_phase.files_references.any? { |f| f.path == file_name }

unless existing
  file_ref = group.new_reference(file_name)
  target.add_file_references([file_ref])
  project.save
  puts "Added #{file_name} to Runner target"
else
  puts "#{file_name} already in Runner target"
end
'

pod install