TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CommissionTracker

CommissionTracker_FILES = Tweak.x
CommissionTracker_CFLAGS = -fobjc-arc -Wno-deprecated-declarations

include $(THEOS_FRAMWORKS)/Foundation.framework/Foundation.mk
include $(THEOS_FRAMWORKS)/UIKit.framework/UIKit.mk
include $(THEOS)/makefiles/tweak.mk
