# 让 Spotlight 跳过构建目录，避免搜到两份同名的 app。
DERIVED := build/DerivedData.noindex
CORE := Packages/VaneCore
# 本机的签名信息只从环境变量读，不写进仓库。由 shell 展开，make 打印命令时不会带出 Team ID。
XCODEBUILD := xcodebuild -project Vane.xcodeproj -derivedDataPath $(DERIVED) -quiet APP_TEAM_ID="$$APP_TEAM_ID"
# 没有 Team ID 时用临时签名，只用来确认能编译。
XCODEBUILD_MAC := $(XCODEBUILD) -scheme Vane -destination 'platform=macOS,arch=arm64' \
	$(if $(APP_TEAM_ID),,CODE_SIGN_IDENTITY=-)
APP := $(DERIVED)/Build/Products/Debug/Vane.app
RELEASE_APP := $(DERIVED)/Build/Products/Release/Vane.app
DMGBUILD_VERSION := 2.0.0
DMGBUILD_ENV := build/dmgbuild-$(DMGBUILD_VERSION)
DMGBUILD := $(DMGBUILD_ENV)/bin/dmgbuild
HELPER_PLIST := Helper/app.vane.Vane.helper.plist
HELPER_LABEL := $(shell /usr/libexec/PlistBuddy -c 'Print :Label' $(HELPER_PLIST))
HELPER_PROGRAM := $(shell /usr/libexec/PlistBuddy -c 'Print :BundleProgram' $(HELPER_PLIST))
HELPER_NAME := $(notdir $(HELPER_PROGRAM))
BUNDLE_ID := $(shell /usr/libexec/PlistBuddy -c 'Print :AssociatedBundleIdentifiers:0' $(HELPER_PLIST))
# 请 app 自己退出，让它先交还风扇。15 秒内没退出就停下，不强杀。helper 卡死时 app 约 1 分钟后才退出，到时再运行一次。
# 用 lsappinfo 判断是否退出，因为要等 LaunchServices 注销旧实例，否则 open 仍会尝试激活它并报 -600。
QUIT = osascript -l JavaScript -e 'ObjC.import("AppKit"); var apps = $$.NSRunningApplication.runningApplicationsWithBundleIdentifier("$(BUNDLE_ID)"); for (var i = 0; i < apps.count; i++) apps.objectAtIndex(i).terminate' >/dev/null; \
	for i in $$(seq 1 75); do [ -z "$$(lsappinfo find bundleid=$(BUNDLE_ID))" ] && break; sleep 0.2; done; \
	if [ -n "$$(lsappinfo find bundleid=$(BUNDLE_ID))" ]; then echo "error: Vane is still running, quit it and run again"; exit 1; fi
# 分发时 App 和 helper 都要验证对方的 Developer ID 签名。
DISTRIBUTION := $(if $(DEVELOPER_ID),CODE_SIGN_IDENTITY="Developer ID Application" SWIFT_ACTIVE_COMPILATION_CONDITIONS='$$(inherited) DEVELOPER_ID')

.PHONY: help generate test lint format check hooks clean

help:
	@awk -F ':.*## ' '/^[a-z-]+:.*## / { printf "%-15s %s\n", $$1, $$2 }' Makefile

need-%:
	@test -n "$${$*}" || { echo "error: $* is not set, see Install in README.md"; exit 1; }

generate: ## create Vane.xcodeproj from project.yml
	xcodegen generate --quiet

test: ## run the VaneCore unit tests
	swift test --package-path $(CORE)

# 单独检查 git ls-files 的退出状态，避免获取文件列表失败时 lint 误报通过。
SWIFT_FILES = git ls-files -z -co --exclude-standard '*.swift' > build/swift-files || exit 1

lint: ## check formatting and lint rules, fails on any finding
	@mkdir -p build && $(SWIFT_FILES) && xargs -0 swift format lint --strict --parallel < build/swift-files

format: ## rewrite sources in place
	@mkdir -p build && $(SWIFT_FILES) && xargs -0 swift format format --in-place --parallel < build/swift-files

check: lint test build ## lint, test and build, the gate before committing

hooks: ## run make lint before every git commit
	git config core.hooksPath .githooks

clean: ## move build outputs and the generated project to the Trash
	trash build Vane.xcodeproj $(CORE)/.build 2>/dev/null || true

.PHONY: build run release install dmg

build: generate ## build the app (Debug)
	$(XCODEBUILD_MAC) -configuration Debug build

run: need-APP_TEAM_ID build ## build, quit the running app, launch the new one, check the helper
	@$(QUIT)
	open $(APP)
	@$(MAKE) --no-print-directory helper-check

release: need-APP_TEAM_ID generate ## build the Release app, pass DEVELOPER_ID=1 for distribution
	$(XCODEBUILD_MAC) -configuration Release build $(DISTRIBUTION)

install: release ## replace /Applications/Vane.app with a fresh Release build and launch it
	@$(QUIT)
	@if [ -e /Applications/Vane.app ]; then trash /Applications/Vane.app; fi
	ditto $(RELEASE_APP) /Applications/Vane.app
	open /Applications/Vane.app
	@$(MAKE) --no-print-directory helper-check

# 用 dmgbuild，因为它直接写 .DS_Store，不像 create-dmg 那样要打开 Finder 窗口。
$(DMGBUILD):
	python3 -m venv $(DMGBUILD_ENV)
	$(DMGBUILD_ENV)/bin/pip install --quiet --disable-pip-version-check dmgbuild==$(DMGBUILD_VERSION)

dmg: release $(DMGBUILD) ## pack the Release app into build/Vane-<version>.dmg, takes DEVELOPER_ID=1 too
	@version=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' $(RELEASE_APP)/Contents/Info.plist) && \
		$(DMGBUILD) -s DMG/settings.py -D app=$(RELEASE_APP) Vane build/Vane-$$version.dmg && \
		echo "built build/Vane-$$version.dmg"

.PHONY: probe helper-restart helper-check helper-log

probe: ## print this Mac's SMC fan and temperature keys and the panel values
	swift run --package-path $(CORE) vane-probe

helper-restart: ## restart the helper with sudo when the app could not replace it
	sudo launchctl kickstart -k system/$(HELPER_LABEL)
	@$(MAKE) --no-print-directory helper-check

# 启动时 App 可能还在重新注册 helper，等它完成后再判断版本是否匹配。
helper-check: ## fail if the running helper is not the one inside the running app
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

helper-log: ## show the helper's log from the last 10 minutes
	/usr/bin/log show --last 10m --style compact --predicate 'subsystem == "$(HELPER_LABEL)"'
