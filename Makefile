SWIFT_SOURCES := App Packages/VaneCore/Sources Packages/VaneCore/Tests Packages/VaneCore/Package.swift
CORE := Packages/VaneCore
# Spotlight 会跳过 *.noindex 目录，避免构建产物与已安装版本同时出现在搜索结果中。
DERIVED := build/DerivedData.noindex
APP := $(DERIVED)/Build/Products/Debug/Vane.app
RELEASE_APP := $(DERIVED)/Build/Products/Release/Vane.app
# helper 的 launchd label 和可执行文件名以 plist 为唯一来源。
HELPER_PLIST := Helper/app.vane.Vane.helper.plist
HELPER_LABEL := $(shell /usr/libexec/PlistBuddy -c 'Print :Label' $(HELPER_PLIST))
HELPER_PROGRAM := $(shell /usr/libexec/PlistBuddy -c 'Print :BundleProgram' $(HELPER_PLIST))
HELPER_NAME := $(notdir $(HELPER_PROGRAM))
APP_ID := $(shell /usr/libexec/PlistBuddy -c 'Print :AssociatedBundleIdentifiers:0' $(HELPER_PLIST))
# 退出正在运行的 Vane。进程退出后，LaunchServices 还要片刻才会注销旧实例；
# 这期间 open 会去激活已死的实例，报 -600，新进程随后一直「已不能再打开」。所以再等它注销，最多 10 秒。
QUIT_VANE = pkill -x Vane && while pgrep -qx Vane; do sleep 0.2; done; \
	for i in $$(seq 1 50); do [ -z "$$(lsappinfo find bundleid=$(APP_ID))" ] && break; sleep 0.2; done; true
# DEVELOPER_ID=1 用于分发构建，使用 Developer ID 签名，并要求应用与辅助进程间校验 Developer ID。
DISTRIBUTION := $(if $(DEVELOPER_ID),CODE_SIGN_IDENTITY="Developer ID Application" SWIFT_ACTIVE_COMPILATION_CONDITIONS='$$(inherited) DEVELOPER_ID')

.PHONY: help generate build test lint format check run package install probe helper-restart helper-check helper-log clean

help:
	@echo "generate  create Vane.xcodeproj from project.yml"
	@echo "build     build the Debug app"
	@echo "test      run VaneCore unit tests"
	@echo "lint      check formatting and lint rules, fails on any finding"
	@echo "format    rewrite sources in place"
	@echo "check     lint, test, and build before committing"
	@echo "run       build, quit the running app, launch the new one, check the helper"
	@echo "package   build the Release app, pass DEVELOPER_ID=1 for distribution"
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

# 重新构建后正在运行的 Vane 仍加载旧代码，且 `open` 只会将其置前，因此需先退出。
run: build
	@$(QUIT_VANE)
	open $(APP)
	@$(MAKE) --no-print-directory helper-check

package: generate
	xcodebuild -project Vane.xcodeproj -scheme Vane -configuration Release \
		-destination 'platform=macOS,arch=arm64' -derivedDataPath $(DERIVED) -quiet build $(DISTRIBUTION)
	@echo "built $(RELEASE_APP)"

# 用新构建的 Release 版本替换 /Applications/Vane.app 并启动。
install: package
	@$(QUIT_VANE)
	@if [ -e /Applications/Vane.app ]; then trash /Applications/Vane.app; fi
	ditto $(RELEASE_APP) /Applications/Vane.app
	open /Applications/Vane.app
	@$(MAKE) --no-print-directory helper-check

probe:
	swift run --package-path $(CORE) vane-probe

# launchd 在显式重启前会保留旧的辅助进程二进制。
helper-restart:
	sudo launchctl kickstart -k system/$(HELPER_LABEL)
	@$(MAKE) --no-print-directory helper-check

# 无论应用位于何处，都对比运行中的辅助进程与当前运行应用内嵌的版本，不一致时失败退出。
# CDHash 标识代码目录内容，二进制修改时间则每次构建都会变化。
# 应用启动时若发现版本不一致会重新注册自身辅助进程，此处最多等待 15 秒。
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
