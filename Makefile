SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help check test build universal release run

help:
	@printf '%s\n' 'make check      Compile the native app' 'make test       Run Swift tests' 'make build      Package a release app for this Mac' 'make universal  Package Apple Silicon + Intel' 'make release    Package universal DMG + portable ZIP with checksums' 'make run        Package and open a debug app'

check:
	swift build

test:
	swift test --disable-xctest --enable-swift-testing

build:
	./scripts/package-app.sh

universal:
	./scripts/package-app.sh --universal

release:
	./scripts/package-release.sh

run:
	./scripts/package-app.sh --debug
	open build/ElegantClipbar.app
