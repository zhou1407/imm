# SPDX-License-Identifier: MIT
# R86S + Foxconn DW5934E IMM cellular controls.
include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-dw5934e
PKG_VERSION:=20261221
PKG_RELEASE:=3
PKG_LICENSE:=MIT
PKG_MAINTAINER:=R86S IMM adaptation

LUCI_TITLE:=R86S DW5934E cellular signal and connection controls
LUCI_DESCRIPTION:=Read-only DW5934E signal telemetry and bounded autonet start/stop/APN/IP-mode controls.
LUCI_DEPENDS:=+dw5934e-autonet +luci-base +rpcd +jshn
LUCI_PKGARCH:=all

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
