TARGET := iphone:clang:latest:14.4
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AMImportFix
AMImportFix_FILES = AMImportFix.m
AMImportFix_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore UniformTypeIdentifiers
AMImportFix_CFLAGS = -fobjc-arc -Wall -Wextra

include $(THEOS_MAKE_PATH)/tweak.mk
