TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard HoaHong
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

# Tweak: nut noi / cham 3 ngon / URL scheme trong SpringBoard
TWEAK_NAME = HoahongHTPN
HoahongHTPN_FILES = Tweak.x CTCore.m
HoahongHTPN_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-but-set-variable

# App rieng ngoai man hinh chinh
APPLICATION_NAME = HoaHong
HoaHong_FILES = app/main.m CTCore.m
# App chay o che do arm64 thuong (nhu app App Store): toolchain Linux khong ky
# con tro class ObjC cho arm64e nen iOS 16 se chan neu chay arm64e.
HoaHong_ARCHS = arm64
HoaHong_RESOURCE_DIRS = app/Resources
HoaHong_FRAMEWORKS = UIKit Foundation CoreGraphics
HoaHong_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-but-set-variable
HoaHong_CODESIGN_FLAGS = -Sapp/entitlements.plist

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/application.mk

# Tren Linux: danh dau slice arm64e cua tweak la ABI moi roi ky lai
ifeq ($(shell uname -s),Linux)
before-package::
	@python3 tools/fix-arm64e-abi.py "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/HoahongHTPN.dylib"
	@ldid -S "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/HoahongHTPN.dylib"
endif
