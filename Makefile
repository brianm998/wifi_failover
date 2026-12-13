.PHONY: build test app sandbox-probe clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

sandbox-probe:
	./scripts/bundle.sh --sandboxed

clean:
	swift package clean
