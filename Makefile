SWIFT_SOURCES := App Packages/VaneCore/Sources Packages/VaneCore/Tests Packages/VaneCore/Package.swift
CORE := Packages/VaneCore
DERIVED := build/DerivedData
APP := $(DERIVED)/Build/Products/Debug/Vane.app

.PHONY: help generate build test lint format check run probe helper-restart helper-check helper-log clean

help:
	@echo "generate  create Vane.xcodeproj from project.yml"
	@echo "build     build the app (Debug)"
	@echo "test      run VaneCore unit tests"
	@echo "lint      check formatting and lint rules, fails on any finding"
	@echo "format    rewrite sources in place"
	@echo "check     lint + test + build, the gate before committing"
	@echo "run       build, quit the running app, launch the new one, check the helper"
	@echo "probe     dump this Mac's SMC fan and temperature keys"
	@echo "helper-restart  restart the privileged helper after rebuilding it (sudo)"
	@echo "helper-check    fail if the running helper is older than the built app"
	@echo "helper-log      show the helper's log from the last 10 minutes"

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

# A running Vane keeps its old code after a rebuild, and `open` only brings it forward, so quit it first.
run: build
	@pkill -x Vane && while pgrep -qx Vane; do sleep 0.2; done; true
	open $(APP)
	@$(MAKE) --no-print-directory helper-check

probe:
	swift run --package-path $(CORE) vane-probe

# launchd keeps the running helper binary until it is restarted.
helper-restart:
	sudo launchctl kickstart -k system/app.vane.Vane.helper
	@$(MAKE) --no-print-directory helper-check

# Fails when the running helper's code differs from the one in the built app: the helper is still the old build.
# The code directory hash identifies the code; the binary's modification time changes on every build.
helper-check:
	@running=$$(pgrep -x VaneHelper) || { echo "helper not running (allow Vane in Login Items, then pick a fan mode)"; exit 0; }; \
	live=$$(codesign -dvvv $$running 2>&1 | awk -F= '/^CDHash=/ {print $$2}'); \
	built=$$(codesign -dvvv $(APP)/Contents/MacOS/VaneHelper 2>&1 | awk -F= '/^CDHash=/ {print $$2}'); \
	if [ -z "$$live" ] || [ "$$live" != "$$built" ]; then \
		echo "error: the running helper is an old build, run: make helper-restart"; exit 1; \
	fi; \
	echo "helper is current"

helper-log:
	log show --last 10m --style compact --predicate 'subsystem == "app.vane.Vane.helper"'

clean:
	trash build Vane.xcodeproj $(CORE)/.build 2>/dev/null || true
