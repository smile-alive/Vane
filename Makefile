SWIFT_SOURCES := App Packages/VaneCore/Sources Packages/VaneCore/Tests Packages/VaneCore/Package.swift
CORE := Packages/VaneCore
DERIVED := build/DerivedData
APP := $(DERIVED)/Build/Products/Debug/Vane.app

.PHONY: help generate build test lint format check run probe clean

help:
	@echo "generate  create Vane.xcodeproj from project.yml"
	@echo "build     build the app (Debug)"
	@echo "test      run VaneCore unit tests"
	@echo "lint      check formatting and lint rules, fails on any finding"
	@echo "format    rewrite sources in place"
	@echo "check     lint + test + build, the gate before committing"
	@echo "run       build and launch the menu bar app"
	@echo "probe     dump this Mac's SMC fan and temperature keys"

generate:
	xcodegen generate --quiet

build: generate
	xcodebuild -project Vane.xcodeproj -scheme Vane -configuration Debug \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build

test:
	swift test --package-path $(CORE)

lint:
	swift format lint --strict --recursive --parallel $(SWIFT_SOURCES)

format:
	swift format format --in-place --recursive --parallel $(SWIFT_SOURCES)

check: lint test build

run: build
	open $(APP)

probe:
	swift run --package-path $(CORE) vane-probe

clean:
	trash build Vane.xcodeproj $(CORE)/.build 2>/dev/null || true
