SWIFT_SOURCES := App Packages/VaneCore/Sources Packages/VaneCore/Tests Packages/VaneCore/Package.swift
CORE := Packages/VaneCore
# Spotlight skips folders named *.noindex, so the built apps don't show up next to the installed one.
DERIVED := build/DerivedData.noindex
APP := $(DERIVED)/Build/Products/Debug/Vane.app
RELEASE_APP := $(DERIVED)/Build/Products/Release/Vane.app
# DEVELOPER_ID=1 builds for distribution: Developer ID signing, and the helper and app require it of each other.
DISTRIBUTION := $(if $(DEVELOPER_ID),CODE_SIGN_IDENTITY="Developer ID Application" SWIFT_ACTIVE_COMPILATION_CONDITIONS='$$(inherited) DEVELOPER_ID')

.PHONY: help generate build test lint format check run package install probe helper-restart helper-check helper-log clean

help:
	@echo "generate  create Vane.xcodeproj from project.yml"
	@echo "build     build the app (Debug)"
	@echo "test      run VaneCore unit tests"
	@echo "lint      check formatting and lint rules, fails on any finding"
	@echo "format    rewrite sources in place"
	@echo "check     lint + test + build, the gate before committing"
	@echo "run       build, quit the running app, launch the new one, check the helper"
	@echo "package   build the Release app (DEVELOPER_ID=1 for distribution)"
	@echo "install   replace /Applications/Vane.app with a fresh Release build and launch it"
	@echo "probe     dump this Mac's SMC fan and temperature keys"
	@echo "helper-restart  restart the privileged helper when the app could not replace it (sudo)"
	@echo "helper-check    fail if the running helper is not the one inside the running app"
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

package: generate
	xcodebuild -project Vane.xcodeproj -scheme Vane -configuration Release \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build $(DISTRIBUTION)
	@echo "built $(RELEASE_APP)"

# Replaces /Applications/Vane.app with a fresh Release build and launches it.
install: package
	@pkill -x Vane && while pgrep -qx Vane; do sleep 0.2; done; true
	@if [ -e /Applications/Vane.app ]; then trash /Applications/Vane.app; fi
	ditto $(RELEASE_APP) /Applications/Vane.app
	open /Applications/Vane.app
	@$(MAKE) --no-print-directory helper-check

probe:
	swift run --package-path $(CORE) vane-probe

# launchd keeps the running helper binary until it is restarted.
helper-restart:
	sudo launchctl kickstart -k system/app.vane.Vane.helper
	@$(MAKE) --no-print-directory helper-check

# Fails when the running helper's code differs from the one in the built app: the helper is still the old build.
# The code directory hash identifies the code; the binary's modification time changes on every build.
# Compares the running helper with the one inside the running app, wherever that app is. At launch the app
# registers its own helper again when they differ, so the check waits up to 15 s for that.
helper-check:
	@app=$$(ps -o comm= -p "$$(pgrep -x Vane)" 2>/dev/null | sed 's|/Contents/MacOS/Vane$$||'); \
	[ -n "$$app" ] || { echo "Vane is not running"; exit 0; }; \
	built=$$(codesign -dvvv "$$app/Contents/MacOS/VaneHelper" 2>&1 | awk -F= '/^CDHash=/ {print $$2}'); \
	live=; \
	for i in $$(seq 1 30); do \
		running=$$(pgrep -x VaneHelper) && live=$$(codesign -dvvv $$running 2>&1 | awk -F= '/^CDHash=/ {print $$2}'); \
		[ -n "$$live" ] && [ "$$live" = "$$built" ] && { echo "helper is current ($$app)"; exit 0; }; \
		sleep 0.5; \
	done; \
	[ -n "$$live" ] || { echo "helper not running (allow Vane in Login Items, then pick a fan mode)"; exit 0; }; \
	echo "error: the running helper is not the one in $$app, run: make helper-restart"; exit 1

helper-log:
	log show --last 10m --style compact --predicate 'subsystem == "app.vane.Vane.helper"'

clean:
	trash build Vane.xcodeproj $(CORE)/.build 2>/dev/null || true
