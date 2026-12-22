TARGET := iphone:clang:latest:14.0
ARCHS := arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = UniversalVCam
UniversalVCam_FILES = UniversalVCam.xm UVSettings.mm UVFrameProvider.mm UVHookInstaller.mm
UniversalVCam_CFLAGS = -fobjc-arc -I$(THEOS_PROJECT_DIR)/Tweak/UniversalVCam
UniversalVCam_FRAMEWORKS = Foundation UIKit AVFoundation CoreMedia CoreVideo
UniversalVCam_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
