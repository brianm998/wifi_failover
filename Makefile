.PHONY: build test app sandbox-probe project clean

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

clean:
	swift package clean
