.PHONY: build test app clean

build:
	swift build

test:
	swift test

app:
	./scripts/bundle.sh

clean:
	swift package clean
