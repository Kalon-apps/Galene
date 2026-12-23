.PHONY: setup setup-tools test doctor format format-check lint lint-fix build run dev-install use-dev use-release test-dev-tools test-shards energy-profile test-skylight-live release-check verify check check-tool-versions check-swiftformat-version check-swiftlint-version check-pins luau-check hooks

include Scripts/dev-tools.env

NIX_BUILD := nix --extra-experimental-features "nix-command flakes" build
DEV_TOOLS := $(if $(GALENE_DEV_TOOLS),$(GALENE_DEV_TOOLS),$(CURDIR)/.cache/flake-tools)
SWIFTFORMAT := $(DEV_TOOLS)/bin/swiftformat
SWIFTLINT := $(DEV_TOOLS)/bin/swiftlint
LUAU_CHECK := $(DEV_TOOLS)/bin/luau-check
SWIFT ?= swift

setup: setup-tools

setup-tools:
	$(NIX_BUILD) .#default -o .cache/flake-tools

doctor:
	./Scripts/doctor.sh

check-pins:
	python3 Scripts/check-pinned-downloads.py

luau-check:
	python3 Scripts/luau_check.py "$(LUAU_CHECK)"

hooks:
	git config core.hooksPath .githooks

check-swiftformat-version:
	@actual="$$("$(SWIFTFORMAT)" --version 2>/dev/null || true)"; if [ "$$actual" != "$(SWIFTFORMAT_VERSION)" ]; then echo "error: SwiftFormat $(SWIFTFORMAT_VERSION) required; found $${actual:-missing}" >&2; exit 1; fi

check-swiftlint-version:
	@actual="$$("$(SWIFTLINT)" version 2>/dev/null || true)"; if [ "$$actual" != "$(SWIFTLINT_VERSION)" ]; then echo "error: SwiftLint $(SWIFTLINT_VERSION) required; found $${actual:-missing}" >&2; exit 1; fi

check-tool-versions: check-swiftformat-version check-swiftlint-version

format: check-swiftformat-version
	"$(SWIFTFORMAT)" .

format-check: check-swiftformat-version
	"$(SWIFTFORMAT)" --lint .

lint: check-swiftlint-version
	"$(SWIFTLINT)" lint

lint-fix: check-tool-versions
	"$(SWIFTFORMAT)" .
	"$(SWIFTLINT)" lint --fix || true
	"$(SWIFTFORMAT)" .
	"$(SWIFTLINT)" lint

build:
	"$(SWIFT)" build --arch arm64

run: dev-install

dev-install:
	./Scripts/galene-dev.sh install

use-dev:
	./Scripts/galene-dev.sh use dev

use-release:
	./Scripts/galene-dev.sh use release

test:
	./Scripts/run-tests.sh

test-dev-tools:
	python3 -m unittest discover -s Tests/DevToolingTests

test-shards:
	PATH="$(DEV_TOOLS)/bin:$$PATH" python3 Scripts/test_shards.py --swift "$(SWIFT)"$(if $(SHARDS), --shards $(SHARDS))

energy-profile:
	./Scripts/energy-profile.sh

test-skylight-live:
	GALENE_LIVE_CHECKS=1 "$(SWIFT)" test --filter SkyLightNativeSpaceInventoryLiveTests/testLiveTransactionMoveIsObservedThroughWindowServerBounds

release-check: luau-check

verify: format-check lint build

check: verify
