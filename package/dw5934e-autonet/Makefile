include $(TOPDIR)/rules.mk

# Derived from Angrtoy/dw5934e-5g-toolkit
# (3dd53979099c93d18ccc9bb2bfd56fbf2f5acde), openwrt/package/dw5934e-autonet.
# Local changes: drop the BPI-R4-only ModemManager hotplug gate from postinst,
# default the APN to 3gnet for China Unicom, and fix mmcli key and firewall
# zone discovery validated on R86S, cold-plug WWAN port reporting and netifd
# pending retry handling, and add bounded recovery for a cold-boot registration
# stall via ModemManager's official reset, timed from the first observed stall
# because netifd can autostart cellular without an autonet last_ifup marker.
# r10 keeps that timer on the contiguous stalled observation rather than an
# explicit ifup retry, so retries cannot postpone recovery forever.
# r12 leaves MM transitional states alone, adds bounded official ModemManager
# enable after a settled disabled stall, and keeps it separate from the r10
# enabled-without-radio reset budget. Host runtime-PM and LuCI stay unchanged.
# r13 also treats enabled/searching with no registration or radio as a stalled
# radio for the same reset budget, and recovers missing ModemManager enumera-
# tion on the native MHI stack with at most two service-only restarts.
# r14 adds a separate once-per-boot standard PCI function reset for the exact
# supported native-bound endpoint only when MHI stays pre-mission READY /
# INVALID_EE without ports for 180s; it never overrides or rebinds a driver.
# r15 adds a bounded service-only re-enumeration for the paired native modem
# when the kernel AT node exists but ModemManager omits it after probing; the
# restart shares the two-per-boot / 180s service budget and never uses AT or
# changes the enabled/radio-reset counters.
# r16 keeps that bounded recovery active when the data interface is up but
# ModemManager still lacks its AT port, so telemetry can recover without a
# radio reset; the service restart may briefly interrupt the data session.
# r17 shortens only that paired missing-AT guard to 30s because live r16
# connections can drop naturally before 90s; the shared budget and cooldown
# and every radio enable/reset rule remain unchanged.
# r9 makes netifd force_connection configurable (new default 0 to avoid a tight
# restart loop after connect failure) and adds the optional R86S-only host
# runtime-PM guard (separate service/config): it validates the target PCI
# function, reapplies on across re-enumeration, and restores auto on stop or
# bounded host thermal trips. IMM's rootfs stage enables
# rc.common init scripts in images by default; the postinst handles
# enable/start for runtime package installation. See docs and README.
PKG_NAME:=dw5934e-autonet
PKG_VERSION:=20260830
PKG_RELEASE:=17
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE
PKG_MAINTAINER:=r86s-dw5934e-imm contributors

include $(INCLUDE_DIR)/package.mk

define Package/dw5934e-autonet
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Safe DW5934e (105b:e11d/e11e) MHI/MBIM AutoNet orchestration
  DEPENDS:=+kmod-mhi-bus +kmod-mhi-pci-generic +kmod-wwan +kmod-mhi-wwan-ctrl +kmod-mhi-wwan-mbim +modemmanager +libmbim +mbim-utils +libqmi +qmi-utils
endef

define Package/dw5934e-autonet/description
 Wait for the DW5934e 105b:e11d PCIe/MHI endpoint and configure one
 ModemManager/netifd cellular interface. Kernel modules remain external,
 ABI-matched OpenWrt dependencies; this package contains no kernel binary.
endef

define Package/dw5934e-autonet/conffiles
/etc/config/dw5934e-autonet
/etc/config/dw5934e-pm-guard
endef

define Build/Compile
endef

define Package/dw5934e-autonet/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/dw5934e-autonet $(1)/etc/config/dw5934e-autonet
	$(INSTALL_CONF) ./files/etc/config/dw5934e-pm-guard $(1)/etc/config/dw5934e-pm-guard
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/dw5934e-autonet $(1)/etc/init.d/dw5934e-autonet
	$(INSTALL_BIN) ./files/etc/init.d/dw5934e-pm-guard $(1)/etc/init.d/dw5934e-pm-guard
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/dw5934e-autonet $(1)/usr/sbin/dw5934e-autonet
	$(INSTALL_BIN) ./files/usr/sbin/dw5934e-autonet-status $(1)/usr/sbin/dw5934e-autonet-status
	$(INSTALL_BIN) ./files/usr/sbin/dw5934e-pm-guard $(1)/usr/sbin/dw5934e-pm-guard
endef

define Package/dw5934e-autonet/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
/etc/init.d/modemmanager enable || exit 1
/etc/init.d/modemmanager start || exit 1
/etc/init.d/dw5934e-pm-guard enable || exit 1
/etc/init.d/dw5934e-pm-guard start || exit 1
/etc/init.d/dw5934e-autonet enable || exit 1
/etc/init.d/dw5934e-autonet start || exit 1
exit 0
endef

$(eval $(call BuildPackage,dw5934e-autonet))
