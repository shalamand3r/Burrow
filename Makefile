export THEOS ?= $(HOME)/theos
export THEOS_PACKAGE_SCHEME = rootless
export TARGET = iphone:16.5:15.0
export ARCHS = arm64 arm64e

FINALPACKAGE = 1
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Burrow
BUNDLE_NAME = BurrowPrefs

# Drawn on the Home Screen and in the settings preview.
COVER_FILES = BurrowCover.m BurrowCoverView.m BurrowWiper.m

Burrow_FILES = Tweak.x BurrowStore.m $(COVER_FILES)
Burrow_FRAMEWORKS = UIKit QuartzCore CoreGraphics
Burrow_LIBRARIES = sqlite3
Burrow_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter

BurrowPrefs_FILES = BurrowPrefs/BurrowRootListController.m BurrowPrefs/BurrowShelf.m $(COVER_FILES)
BurrowPrefs_INSTALL_PATH = /Library/PreferenceBundles
BurrowPrefs_FRAMEWORKS = UIKit QuartzCore CoreGraphics
BurrowPrefs_PRIVATE_FRAMEWORKS = Preferences
BurrowPrefs_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
BurrowPrefs_RESOURCE_DIRS = BurrowPrefs/Resources

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp BurrowPrefs/entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/BurrowPrefs.plist$(ECHO_END)
	$(ECHO_NOTHING)chmod -R a+rX $(THEOS_STAGING_DIR)$(ECHO_END) # SpringBoard and Settings run as mobile.
