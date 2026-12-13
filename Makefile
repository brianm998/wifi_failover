.PHONY: build test app project screenshots clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

project:
	xcodegen generate

screenshots:
	swift run ScreenshotTool

clean:
	swift package clean
