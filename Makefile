export THEOS ?= $(HOME)/theos
export THEOS_PACKAGE_SCHEME = rootless
export TARGET = iphone:16.5:15.0
export ARCHS = arm64 arm64e

FINALPACKAGE = 1
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Lint
BUNDLE_NAME = LintPrefs

# Drawn on the Home Screen and in the settings preview.
DUST_FILES = LintDust.m LintDustView.m LintWiper.m

Lint_FILES = Tweak.x LintStore.m $(DUST_FILES)
Lint_FRAMEWORKS = UIKit QuartzCore CoreGraphics
Lint_LIBRARIES = sqlite3
Lint_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter

LintPrefs_FILES = LintPrefs/LintRootListController.m LintPrefs/LintShelf.m $(DUST_FILES)
LintPrefs_INSTALL_PATH = /Library/PreferenceBundles
LintPrefs_FRAMEWORKS = UIKit QuartzCore CoreGraphics
LintPrefs_PRIVATE_FRAMEWORKS = Preferences
LintPrefs_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
LintPrefs_RESOURCE_DIRS = LintPrefs/Resources

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences$(ECHO_END)
	$(ECHO_NOTHING)cp LintPrefs/entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/LintPrefs.plist$(ECHO_END)
	$(ECHO_NOTHING)chmod -R a+rX $(THEOS_STAGING_DIR)$(ECHO_END) # SpringBoard and Settings run as mobile.
