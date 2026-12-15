# PhoneBox Legacy for iPad mini 1 (Apple A5, 32-bit armv7, iOS 8.4.1)
# Builds a zero-WebView native Objective-C UIKit application with Theos.

TARGET := iphone:clang:10.3:8.4
ARCHS := armv7
THEOS_PACKAGE_SCHEME :=
THEOS_PACKAGE_COMPRESS := gzip
_THEOS_PLATFORM_DPKG_DEB_COMPRESSION := gzip

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = PhoneBoxLegacy

PhoneBoxLegacy_FILES = $(wildcard Sources/*.m)
PhoneBoxLegacy_CFLAGS = -fobjc-arc -Os -Wall -Wno-deprecated-declarations -Wno-unused-parameter -I$(CURDIR)/Sources
PhoneBoxLegacy_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Security AVFoundation CoreMedia
PhoneBoxLegacy_CODESIGN_FLAGS = -SEntitlements.plist
PhoneBoxLegacy_INSTALL_PATH = /Applications

include $(THEOS_MAKE_PATH)/application.mk
