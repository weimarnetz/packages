FEED_APK_DIR:=$(dir $(abspath $(lastword $(MAKEFILE_LIST))))

include $(TOPDIR)/rules.mk

PKG_NAME:=weimarnetz-feed-apk
PKG_VERSION:=1.0.1
PKG_RELEASE:=2

PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

WEIMARNETZ_OPENWRT_RELEASE?=unknown
FEED_BASE_URL:=https://buildbot.weimarnetz.de/builds/brauhaus/packages/stable
FEED_URL:=$(FEED_BASE_URL)/$(WEIMARNETZ_OPENWRT_RELEASE)/$(BOARD)/$(SUBTARGET)

define Package/weimarnetz-feed-apk
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Weimarnetz package feed configuration for apk
  PKGARCH:=all
endef

define Package/weimarnetz-feed-apk/description
  Configures the Weimarnetz and Freifunk package repositories for apk,
  installs the feed signing key for package verification and sets the
  Weimarnetz ASU as upgrade server.
endef

define Build/Prepare
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/weimarnetz-feed-apk/install
	$(INSTALL_DIR) $(1)/etc/apk/repositories.d
	$(INSTALL_DIR) $(1)/etc/apk/keys
	$(INSTALL_DATA) $(FEED_APK_DIR)/files/public-key.pem $(1)/etc/apk/keys/weimarnetz-public-key.pem
	echo "$(FEED_URL)/weimarnetz_packages/packages.adb" > $(1)/etc/apk/repositories.d/weimarnetz.list
	echo "$(FEED_URL)/freifunk_packages/packages.adb" >> $(1)/etc/apk/repositories.d/weimarnetz.list
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) $(FEED_APK_DIR)/files/90-weimarnetz-asu $(1)/etc/uci-defaults/
endef

$(eval $(call BuildPackage,weimarnetz-feed-apk))
