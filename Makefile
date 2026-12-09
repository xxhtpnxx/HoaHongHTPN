TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CommissionTracker

CommissionTracker_FILES = Tweak.x
CommissionTracker_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-but-set-variable

include $(THEOS)/makefiles/tweak.mk
