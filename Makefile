ROOT := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))
SDK := $(shell xcrun --sdk iphoneos --show-sdk-path)
CC := xcrun -sdk iphoneos clang
ARCH := arm64
MIN_IOS := 13.0
MODE ?= unsigned
IPA ?= SubwaySurfers.ipa
OUTPUT ?= SnowSubwayMod.ipa
IDENTITY ?=

SOURCES := $(addprefix $(ROOT),src/snow_il2cpp.c src/snow_hooks.c src/snow_packs.m src/snow_gui.m src/snow_tweak.m)
CFLAGS := -arch $(ARCH) -isysroot $(SDK) -miphoneos-version-min=$(MIN_IOS) \
          -O2 -fobjc-arc -fobjc-runtime=ios-$(MIN_IOS) -Wall -I$(ROOT)src
FRAMEWORKS := -framework UIKit -framework Foundation -framework QuartzCore

.PHONY: all dylib xcode ipa dump selftest clean

all: dylib

xcode:
	xcodegen generate
	xcodebuild \
		-project SnowSubwayMod.xcodeproj \
		-scheme libsnow \
		-configuration Release \
		-sdk iphoneos \
		-derivedDataPath build \
		CODE_SIGNING_ALLOWED=NO \
		CODE_SIGNING_REQUIRED=NO \
		CODE_SIGN_IDENTITY="" \
		build

dylib: $(SOURCES)
	$(CC) $(CFLAGS) -dynamiclib $(FRAMEWORKS) -ldl -o $(ROOT)libsnow.dylib $(SOURCES)

ipa: $(IPA)
	python3 $(ROOT)scripts/build_ipa.py --ipa $(IPA) --output $(OUTPUT) --mode $(MODE) \
		$(if $(IDENTITY),--identity "$(IDENTITY)",)

dump: $(IPA)
	python3 $(ROOT)scripts/dump_il2cpp.py --ipa $(IPA) --out $(ROOT)src/snow_symbols.h

selftest:
	python3 $(ROOT)scripts/build_ipa.py --selftest

clean:
	rm -f $(ROOT)libsnow.dylib $(ROOT)$(OUTPUT)
