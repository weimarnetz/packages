include $(TOPDIR)/rules.mk

PKG_NAME:=weimarnetz-feed-apk-testing
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

WEIMARNETZ_OPENWRT_RELEASE?=unknown
FEED_BASE_URL:=https://buildbot.weimarnetz.de/builds/brauhaus/packages/testing
FEED_URL:=$(FEED_BASE_URL)/$(WEIMARNETZ_OPENWRT_RELEASE)/$(BOARD)/$(SUBTARGET)

define Package/weimarnetz-feed-apk-testing
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Weimarnetz testing package feeds for apk
  DEPENDS:=+weimarnetz-feed-apk
  PKGARCH:=all
endef

define Package/weimarnetz-feed-apk-testing/description
  Adds the Weimarnetz and Freifunk testing repositories to apk, next to
  the stable ones. Packages from testing are installed when they carry a
  higher version than in stable. Meant for test devices only.
endef

define Build/Prepare
endef

define Build/Configure
endef

define Build/Compile
endef

# The signing key comes from weimarnetz-feed-apk, testing uses the same one.
define Package/weimarnetz-feed-apk-testing/install
	$(INSTALL_DIR) $(1)/etc/apk/repositories.d
	echo "$(FEED_URL)/weimarnetz_packages/packages.adb" > $(1)/etc/apk/repositories.d/weimarnetz-testing.list
	echo "$(FEED_URL)/freifunk_packages/packages.adb" >> $(1)/etc/apk/repositories.d/weimarnetz-testing.list
endef

$(eval $(call BuildPackage,weimarnetz-feed-apk-testing))
