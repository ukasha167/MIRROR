.POSIX:
.PHONY: all check test test-macos vendor-status dev-status dev-status-json clean help scrcpy-server helper phone-check companion

SHELL := /bin/bash

all: check

check:
	@./scripts/check.sh all

test:
	@./scripts/check.sh test

test-macos:
	@./scripts/check.sh test-macos

vendor-status:
	@./scripts/check.sh vendor

dev-status:
	@./scripts/dev-status.sh

dev-status-json:
	@./scripts/dev-status.sh --json

scrcpy-server:
	@./scripts/build-scrcpy-server.sh

helper:
	@./scripts/build-helper.sh

# Needs a phone on USB or saved Wi-Fi. Touches the phone clipboard, not the Mac pasteboard. The app
# check comes first: it refuses while Calculator is open, before anything on the phone has changed.
phone-check: scrcpy-server
	@cd macos && swift build --product mirror-desk >/dev/null && .build/debug/mirror-desk locate && .build/debug/mirror-desk stream-check desk com.google.android.calculator && .build/debug/mirror-desk clipboard-roundtrip && .build/debug/mirror-desk session-check

# The phone app that turns Wireless debugging on after a reboot, with Mirror Home. Needs the phone on USB.
# The release build: Android runs a debug build uncompiled, and Mirror Home then stutters.
companion:
	@cd android && ./gradlew -q :companion:assembleRelease
	@cd macos && swift run -q mirror-desk companion ../android/companion/build/outputs/apk/release/companion-release.apk

clean:
	@echo "Cleaning build artifacts..."
	@if [ -d macos/.build ]; then rm -rf macos/.build; fi

help:
	@echo "Mirror Monorepo Build and Verification Entrypoints"
	@echo ""
	@echo "Targets:"
	@echo "  make check           Run full repo checks (shell syntax, macos, vendor)"
	@echo "  make test            Run all automated test suites across components"
	@echo "  make scrcpy-server   Build the phone server from our scrcpy fork into build/"
	@echo "  make helper          Build the helper for the phone into build/"
	@echo "  make companion       Build, install and set up the phone app (USB)"
	@echo "  make phone-check     Scripted checks against a connected phone"
	@echo "  make test-macos      Run swift test inside macos/"
	@echo "  make vendor-status   Report shallow clone status of third_party repositories"
	@echo "  make dev-status      Display high-level status of monorepo subprojects"
	@echo "  make dev-status-json Output dev status in JSON for automated tooling"
	@echo "  make clean           Delete the Swift build folder"
	@echo "  make help            Display this help message"
