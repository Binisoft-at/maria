# Maria – developer shortcuts. Requires Xcode 26 + XcodeGen (brew install xcodegen).
PROJECT = Maria.xcodeproj

.PHONY: generate open build-ios build-macos build-watch test-core test clean

generate:
	xcodegen generate

open: generate
	open $(PROJECT)

build-ios: generate
	xcodebuild -project $(PROJECT) -scheme Maria-iOS -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO

build-macos: generate
	xcodebuild -project $(PROJECT) -scheme Maria-macOS -destination 'generic/platform=macOS' build CODE_SIGNING_ALLOWED=NO

build-watch: generate
	xcodebuild -project $(PROJECT) -scheme MariaWatch -destination 'generic/platform=watchOS Simulator' build CODE_SIGNING_ALLOWED=NO

test-core:
	swift test --package-path Packages/MariaCore

test: test-core build-ios build-macos

clean:
	rm -rf build DerivedData $(PROJECT) Packages/MariaCore/.build
