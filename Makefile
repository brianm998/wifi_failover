.PHONY: build test app sandbox-probe project screenshots clean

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

screenshots:
	swift run ScreenshotTool

clean:
	swift package clean
