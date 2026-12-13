.PHONY: build test app sandbox-probe project icon screenshots clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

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
