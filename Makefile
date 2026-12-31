SHELL := /bin/bash
SIGN_MODE ?= developer-id
ARCHS ?= arm64 x86_64

.PHONY: help sync webext project test app dmg pkg dist appstore upload-appstore notarize verify clean

help:
	@echo "Snowflake for Safari — Build & Distribution Targets"
	@echo ""
	@echo "  make sync      Sync upstream Tor snowflake-webext + translations into src/"
	@echo "  make webext    Build & validate Safari MV2 WebExtension into SafariApp/Extension/Resources/"
	@echo "  make project   Generate Snowflake.xcodeproj via XcodeGen"
	@echo "  make test      Run XCTest suite"
	@echo "  make app       Build & sign Universal Release dist/Snowflake.app (+ .zip)"
	@echo "  make dmg       Build & sign dist/Snowflake-<version>.dmg"
	@echo "  make pkg       Build & sign dist/Snowflake-<version>.pkg"
	@echo "  make dist      Full release pipeline: webext -> project -> app -> dmg -> pkg -> verify"
	@echo "  make appstore  Build Mac App Store signed .app and .pkg (Apple Distribution)"
	@echo "  make notarize  Notarize & staple dist/*.dmg and dist/*.pkg (requires NOTARY_PROFILE or APPLE_ID env)"
	@echo "  make verify    Verify architectures, signatures, entitlements, and bundled extension resources"
	@echo "  make clean     Remove dist/ and tmp/"
	@echo ""
	@echo "Options:"
	@echo "  SIGN_MODE=developer-id|dev|app-store|adhoc  (default: developer-id)"
	@echo "  ARCHS='arm64 x86_64'                        (default: arm64 x86_64)"

sync:
	bash ./scripts/sync-upstream.sh

webext:
	node ./scripts/build-webext.mjs

project: webext
	xcodegen generate

test: project
	@set -o pipefail; \
	trap ' \
		pluginkit -r "$$PWD/tmp/DerivedData/Build/Products/Debug/Snowflake.app/Contents/PlugIns/Snowflake Extension.appex" >/dev/null 2>&1 || true; \
		/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$$PWD/tmp/DerivedData/Build/Products/Debug/Snowflake.app" >/dev/null 2>&1 || true; \
		rm -rf "$$PWD/tmp/DerivedData/Build/Products/Debug/Snowflake.app" \
	' EXIT; \
	xcodebuild \
		-project Snowflake.xcodeproj \
		-scheme Snowflake \
		-configuration Debug \
		-destination "platform=macOS" \
		-derivedDataPath tmp/DerivedData \
		test

app: webext
	SIGN_MODE=$(SIGN_MODE) ARCHS="$(ARCHS)" bash ./scripts/build-app.sh

dmg:
	SIGN_MODE=$(SIGN_MODE) bash ./scripts/package-dmg.sh

pkg:
	SIGN_MODE=$(SIGN_MODE) bash ./scripts/package-pkg.sh

verify:
	SIGN_MODE=$(SIGN_MODE) bash ./scripts/verify-artifacts.sh

dist: app dmg pkg verify

appstore:
	SIGN_MODE=app-store ARCHS="$(ARCHS)" bash ./scripts/build-app.sh
	SIGN_MODE=app-store bash ./scripts/package-pkg.sh
	SIGN_MODE=app-store bash ./scripts/verify-artifacts.sh

upload-appstore:
	bash ./scripts/upload-appstore.sh

notarize:
	bash ./scripts/notarize.sh dist/Snowflake-*.dmg dist/Snowflake-*.pkg

clean:
	rm -rf dist tmp
