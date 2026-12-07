#!/bin/sh
# 自动检测所有 proto=dhcpv6 的接口并逐个重启，刷新 IPv6 地址/前缀（PD），不影响 IPv4
LOG_TAG="IPv6-Refresh"

ifaces=$(uci -q show network | grep "proto='dhcpv6'" | cut -d. -f2 | sort -u)

if [ -z "$ifaces" ]; then
	logger -t "$LOG_TAG" "未找到 proto=dhcpv6 的接口，跳过"
	exit 0
fi

for iface in $ifaces; do
	logger -t "$LOG_TAG" "重启接口 $iface"
	ubus call network.interface."$iface" down
	sleep 2
	ubus call network.interface."$iface" up
	sleep 2
done
