SWIFT_SOURCES := App Packages/VaneCore/Sources Packages/VaneCore/Tests Packages/VaneCore/Package.swift
CORE := Packages/VaneCore
# 用 .noindex 避免 Spotlight 同时列出构建产物和已安装的 Vane。
DERIVED := build/DerivedData.noindex
APP := $(DERIVED)/Build/Products/Debug/Vane.app
RELEASE_APP := $(DERIVED)/Build/Products/Release/Vane.app
DMGBUILD_VERSION := 2.0.0
DMGBUILD_ENV := build/dmgbuild-$(DMGBUILD_VERSION)
DMGBUILD := $(DMGBUILD_ENV)/bin/dmgbuild
HELPER_PLIST := Helper/app.vane.Vane.helper.plist
HELPER_LABEL := $(shell /usr/libexec/PlistBuddy -c 'Print :Label' $(HELPER_PLIST))
HELPER_PROGRAM := $(shell /usr/libexec/PlistBuddy -c 'Print :BundleProgram' $(HELPER_PLIST))
HELPER_NAME := $(notdir $(HELPER_PROGRAM))
APP_ID := $(shell /usr/libexec/PlistBuddy -c 'Print :AssociatedBundleIdentifiers:0' $(HELPER_PLIST))
# 进程退出后要等 LaunchServices 注销旧实例，否则 open 仍会尝试激活它并报 -600。
QUIT_VANE = pkill -x Vane && while pgrep -qx Vane; do sleep 0.2; done; \
	for i in $$(seq 1 50); do [ -z "$$(lsappinfo find bundleid=$(APP_ID))" ] && break; sleep 0.2; done; true
# 分发时 App 和 helper 都要验证对方的 Developer ID 签名。
DISTRIBUTION := $(if $(DEVELOPER_ID),CODE_SIGN_IDENTITY="Developer ID Application" SWIFT_ACTIVE_COMPILATION_CONDITIONS='$$(inherited) DEVELOPER_ID')

.PHONY: help generate build test lint format check run package dmg install probe helper-restart helper-check helper-log clean

help:
	@echo "generate  create Vane.xcodeproj from project.yml"
	@echo "build     build the Debug app"
	@echo "test      run VaneCore unit tests"
	@echo "lint      check formatting and lint rules, fails on any finding"
	@echo "format    rewrite sources in place"
	@echo "check     lint, test, and build before committing"
	@echo "run       build, quit the running app, launch the new one, check the helper"
	@echo "package   build the Release app, pass DEVELOPER_ID=1 for distribution"
	@echo "dmg       put the Release app into build/Vane-<version>.dmg, takes DEVELOPER_ID=1 too"
	@echo "install   replace /Applications/Vane.app with a fresh Release build and launch it"
	@echo "probe     dump this Mac's SMC fan and temperature keys"
	@echo "helper-restart  restart the privileged helper with sudo when the app could not replace it"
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

run: build
	@$(QUIT_VANE)
	open $(APP)
	@$(MAKE) --no-print-directory helper-check

package: generate
	xcodebuild -project Vane.xcodeproj -scheme Vane -configuration Release \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build $(DISTRIBUTION)
	@echo "built $(RELEASE_APP)"

$(DMGBUILD):
	python3 -m venv $(DMGBUILD_ENV)
	$(DMGBUILD_ENV)/bin/pip install --quiet --disable-pip-version-check dmgbuild==$(DMGBUILD_VERSION)

dmg: package $(DMGBUILD)
	@version=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' $(RELEASE_APP)/Contents/Info.plist) && \
	$(DMGBUILD) -s DMG/settings.py -D app=$(RELEASE_APP) Vane build/Vane-$$version.dmg && \
	echo "built build/Vane-$$version.dmg"

install: package
	@$(QUIT_VANE)
	@if [ -e /Applications/Vane.app ]; then trash /Applications/Vane.app; fi
	ditto $(RELEASE_APP) /Applications/Vane.app
	open /Applications/Vane.app
	@$(MAKE) --no-print-directory helper-check

probe:
	swift run --package-path $(CORE) vane-probe

helper-restart:
	sudo launchctl kickstart -k system/$(HELPER_LABEL)
	@$(MAKE) --no-print-directory helper-check

# 启动时 App 可能还在重新注册 helper，等它完成后再判断版本是否匹配。
helper-check:
	@app=$$(ps -o comm= -p "$$(pgrep -x Vane)" 2>/dev/null | sed 's|/Contents/MacOS/Vane$$||'); \
	[ -n "$$app" ] || { echo "Vane is not running"; exit 0; }; \
	built=$$(codesign -dvvv "$$app/$(HELPER_PROGRAM)" 2>&1 | awk -F= '/^CDHash=/ {print $$2}'); \
	for i in $$(seq 1 30); do \
		live=; \
		running=$$(pgrep -x $(HELPER_NAME)) && live=$$(codesign -dvvv $$running 2>&1 | awk -F= '/^CDHash=/ {print $$2}'); \
		[ -n "$$live" ] && [ "$$live" = "$$built" ] && { echo "helper is current ($$app)"; exit 0; }; \
		sleep 0.5; \
	done; \
	[ -n "$$live" ] || { echo "helper not running; allow Vane in Login Items, then pick a fan mode"; exit 0; }; \
	echo "error: the running helper is not the one in $$app, run: make helper-restart"; exit 1

helper-log:
	log show --last 10m --style compact --predicate 'subsystem == "$(HELPER_LABEL)"'

clean:
	trash build Vane.xcodeproj $(CORE)/.build 2>/dev/null || true
