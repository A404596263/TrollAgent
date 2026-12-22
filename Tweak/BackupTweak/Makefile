TARGET := iphone:clang:latest:14.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = BackupTweak

BackupTweak_FILES = Tweak.x
BackupTweak_CFLAGS = -fobjc-arc
BackupTweak_FRAMEWORKS = Foundation UIKit
BackupTweak_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
