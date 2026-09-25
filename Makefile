APP_NAME   := Marge
CONFIG     ?= debug
BUILD_DIR  := .build
BIN        := $(BUILD_DIR)/$(CONFIG)/$(APP_NAME)
APP_DIR    := build
APP        := $(APP_DIR)/$(APP_NAME).app
LINT_PATHS := Sources Tests Package.swift

.PHONY: all build release test lint format app run clean icon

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
	codesign --force --sign - "$(APP)"
	@echo "Built $(APP)"

run: app
	open "$(APP)"

icon:
	Scripts/make-icns.sh

clean:
	swift package clean
	rm -rf "$(APP_DIR)"
