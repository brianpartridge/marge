APP_NAME   := Marge
CONFIG     ?= debug
BUILD_DIR  := .build
BIN        := $(BUILD_DIR)/$(CONFIG)/$(APP_NAME)
APP_DIR    := build
APP        := $(APP_DIR)/$(APP_NAME).app
LINT_PATHS := Sources Tests Package.swift
VERSION    ?= 0.2.0
BUILD      := $(shell git rev-list --count HEAD 2>/dev/null || echo 0)
INSTALL_DIR ?= $(HOME)/Applications
# The code signing identity: the name in .codesign-identity (see make signing-cert), else ad-hoc.
CODESIGN_IDENTITY ?= $(shell cat .codesign-identity 2>/dev/null || echo -)

.PHONY: all build release test lint format app run clean icon octicons install signing-cert

all: build

build:
	swift build -c $(CONFIG)

release:
	$(MAKE) build CONFIG=release

test:
	swift test

lint:
	xcrun swift-format lint --strict --recursive $(LINT_PATHS)
	swiftlint lint --strict --quiet

format:
	xcrun swift-format format --in-place --recursive $(LINT_PATHS)

app: build
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp "$(BIN)" "$(APP)/Contents/MacOS/$(APP_NAME)"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(APP)/Contents/Resources/AppIcon.icns"
	cp Resources/Assets.car "$(APP)/Contents/Resources/Assets.car"
	cp -R Sources/Marge/Octicons "$(APP)/Contents/Resources/Octicons"
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" -c "Set :CFBundleVersion $(BUILD)" "$(APP)/Contents/Info.plist"
	codesign --force --sign "$(CODESIGN_IDENTITY)" "$(APP)"
	@echo "Built $(APP), signed with $(CODESIGN_IDENTITY)"

signing-cert:
	Scripts/make-signing-cert.sh

install:
	$(MAKE) app CONFIG=release
	mkdir -p "$(INSTALL_DIR)"
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"
	cp -R "$(APP)" "$(INSTALL_DIR)/$(APP_NAME).app"
	@echo "Installed $(INSTALL_DIR)/$(APP_NAME).app $(VERSION) (build $(BUILD)). Launch with: open $(INSTALL_DIR)/$(APP_NAME).app"

run: app
	open "$(APP)"

icon:
	Scripts/make-icns.sh
	Scripts/make-assets.sh

octicons:
	Scripts/fetch-octicons.sh

clean:
	swift package clean
	rm -rf "$(APP_DIR)"
