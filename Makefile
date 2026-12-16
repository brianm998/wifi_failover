.PHONY: build test app dmg sandbox-probe project icon screenshots clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

dmg:
	version=$$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist) && \
		DRY_RUN=1 VERSION="$$version" BUILD_NUMBER=0 ./scripts/release.sh --dmg

sandbox-probe:
	./scripts/bundle.sh --sandboxed

project:
	xcodegen generate

icon:
	swift scripts/generate_icon.swift Resources/Assets.xcassets/AppIcon.appiconset

screenshots:
	swift run ScreenshotTool

clean:
	swift package clean
