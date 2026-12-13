.PHONY: build test app project clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

project:
	xcodegen generate

clean:
	swift package clean
