include $(TOPDIR)/rules.mk

# R86S + DW5934E: a host-side ModemManager rules overlay.
# Uses the stock 1.24 bounded probe retry kernel property; no C changes.
PKG_NAME:=dw5934e-mm-probe-rule
PKG_VERSION:=20261223
PKG_RELEASE:=1
PKG_LICENSE:=MIT
PKG_MAINTAINER:=r86s-dw5934e-imm contributors

include $(INCLUDE_DIR)/package.mk

define Package/dw5934e-mm-probe-rule
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=DW5934E bounded AT probe retry rule for ModemManager
  DEPENDS:=+modemmanager
  PKGARCH:=all
endef

define Package/dw5934e-mm-probe-rule/description
  Allow the existing ModemManager 1.24 AT probe loop to retry a late
  DW5934E MHI kernel AT port for a bounded interval. Applies only to
  the supported 105b:e11d and 105b:e11e endpoints and their AT port.
endef

define Build/Compile
endef

define Package/dw5934e-mm-probe-rule/install
	$(INSTALL_DIR) $(1)/lib/udev/rules.d
	$(INSTALL_DATA) ./files/78-mm-dw5934e-port-types.rules $(1)/lib/udev/rules.d/78-mm-dw5934e-port-types.rules
endef

$(eval $(call BuildPackage,dw5934e-mm-probe-rule))
