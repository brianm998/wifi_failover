.PHONY: build test app screenshots clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

screenshots:
	swift run ScreenshotTool

clean:
	swift package clean
