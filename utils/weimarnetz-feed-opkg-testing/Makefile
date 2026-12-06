include $(TOPDIR)/rules.mk

PKG_NAME:=weimarnetz-feed-opkg-testing
PKG_VERSION:=1.0.0
PKG_RELEASE:=1

PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

WEIMARNETZ_OPENWRT_RELEASE?=unknown
FEED_BASE_URL:=https://buildbot.weimarnetz.de/builds/brauhaus/packages/testing
FEED_URL:=$(FEED_BASE_URL)/$(WEIMARNETZ_OPENWRT_RELEASE)/$(BOARD)/$(SUBTARGET)

define Package/weimarnetz-feed-opkg-testing
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Weimarnetz testing package feeds for opkg
  DEPENDS:=+weimarnetz-feed-opkg
  PKGARCH:=all
endef

define Package/weimarnetz-feed-opkg-testing/description
  Adds the Weimarnetz and Freifunk testing feeds to opkg, next to the
  stable ones. Packages from testing are installed when they carry a
  higher version than in stable. Meant for test devices only.
endef

define Build/Prepare
endef

define Build/Configure
endef

define Build/Compile
endef

# The signing key comes from weimarnetz-feed-opkg, testing uses the same one.
define Package/weimarnetz-feed-opkg-testing/install
	$(INSTALL_DIR) $(1)/etc/opkg
endef

define Package/weimarnetz-feed-opkg-testing/postinst
CFG="$${IPKG_INSTROOT}/etc/opkg/customfeeds.conf"
[ -f "$$CFG" ] || exit 0
grep -qF "src/gz weimarnetz_testing $(FEED_URL)/weimarnetz_packages" "$$CFG" || \
	echo "src/gz weimarnetz_testing $(FEED_URL)/weimarnetz_packages" >> "$$CFG"
grep -qF "src/gz freifunk_testing $(FEED_URL)/freifunk_packages" "$$CFG" || \
	echo "src/gz freifunk_testing $(FEED_URL)/freifunk_packages" >> "$$CFG"
exit 0
endef

define Package/weimarnetz-feed-opkg-testing/prerm
CFG="$${IPKG_INSTROOT}/etc/opkg/customfeeds.conf"
[ -f "$$CFG" ] || exit 0
sed -i -e '/^src\/gz weimarnetz_testing /d' -e '/^src\/gz freifunk_testing /d' "$$CFG"
exit 0
endef

$(eval $(call BuildPackage,weimarnetz-feed-opkg-testing))
