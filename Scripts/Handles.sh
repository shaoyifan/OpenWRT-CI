#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

FEEDS_PATH="./feeds"
PACKAGE_PATH="./package"

#FIX <名称> <守卫文件或目录> <命令...>：守卫不存在则跳过，兼容 bash -e
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || [ -f "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#关闭GnuTLS的TPM2自动探测，避免引入未声明的TSS2依赖
GNUTLS_FILE="$FEEDS_PATH/packages/libs/gnutls/Makefile"
FIX "gnutls" "$GNUTLS_FILE" sed -i '/package.mk/a CONFIGURE_ARGS += --without-tpm2' "$GNUTLS_FILE"

#修改argon主题字体和颜色
ARGON_FILE="$PACKAGE_PATH/luci-theme-argon/luci-app-argon-config/root/etc/config/argon"
FIX "theme-argon" "$ARGON_FILE" sed -i "s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" "$ARGON_FILE"

#修改aurora菜单式样
AURORA_PATH="$PACKAGE_PATH/luci-app-aurora-config/root/usr/share/aurora"
FIX "theme-aurora" "$AURORA_PATH" find "$AURORA_PATH" -type f -name '*.template' -exec sed -i \
	"s/nav_type '.*'/nav_type 'dropdown'/g; s/struct_radius_base '.*'/struct_radius_base '0.125rem'/g" {} +

#maofan首页：曲线线宽/状态卡bar厚度走CSS覆盖，路由器状态温度之上加硬解（NSS/PPE）横排两段条并互换「上网信息」与「路由器状态」（增量补丁，锚点失配则整体跳过）
MF_JS="$PACKAGE_PATH/luci-theme-maofan/packages/luci-app-maofan/htdocs/luci-static/resources/maofan/dashboard.js"
MF_DIR="$(dirname "$MF_JS")"
MF_PATCH="$(dirname "$0")/patches/luci-app-maofan"
mf_stroke() {
	grep -q 'mf-ath-stroke' "$MF_DIR/dashboard.css" || cat "$MF_PATCH/stroke.css" >> "$MF_DIR/dashboard.css"
}
mf_patch() { grep -q 'makeAccelGauge' "$1" || { patch --batch --forward --dry-run "$1" "$2" && patch --batch --forward --no-backup-if-mismatch "$1" "$2"; }; }
FIX "theme-maofan-stroke" "$MF_DIR" mf_stroke
FIX "theme-maofan-card" "$MF_DIR" mf_patch "$MF_JS" "$MF_PATCH/dashboard-card.patch"

#修改mini-diskmanager菜单位置
FIX "mini-diskmanager" "$PACKAGE_PATH/luci-app-mini-diskmanager" sed -i "s/services/system/g" \
	"$PACKAGE_PATH/luci-app-mini-diskmanager/luci-app-mini-diskmanager/root/usr/share/luci/menu.d/luci-app-mini-diskmanager.json"

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"

#添加并配置 luci-app-athena-led
ATHENA_LED_DIR="$PACKAGE_PATH/viking/luci-app-athena-led"
ATHENA_TMP=$(mktemp -d)
if git clone -q -b main --depth=1 https://github.com/shaoyifan/athena-led.git "$ATHENA_TMP/repo"; then
	echo " "
	rm -rf "$ATHENA_LED_DIR"
	mkdir -p "$ATHENA_LED_DIR"
	cp -r "$ATHENA_TMP/repo/luci-app-athena-led/." "$ATHENA_LED_DIR/"
	MAKEFILE_PATH="$ATHENA_LED_DIR/Makefile"
	if [ -f "$MAKEFILE_PATH" ] && grep -q '@TARGET_qualcommax_ipq60xx_DEVICE_jdcloud_re-cs-02' "$MAKEFILE_PATH"; then
		sed -i 's/@TARGET_qualcommax_ipq60xx_DEVICE_jdcloud_re-cs-02//g' "$MAKEFILE_PATH"
	fi
	chmod +x "$ATHENA_LED_DIR/root/usr/sbin/athena-led" "$ATHENA_LED_DIR/root/etc/init.d/athena_led" 2>/dev/null || true
	echo "luci-app-athena-led has been added and fixed!"
fi
rm -rf "$ATHENA_TMP"

#首页概览：CPU/NSS/PPE 三行统一进度条
SYS_10="$FEEDS_PATH/luci/modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js"
FIX "luci-mod-status" "$(dirname "$SYS_10")" cp -f "$(dirname "$0")/patches/luci-mod-status/10_system.js" "$SYS_10"

#honk：官方配方要求源码预置在 honk/src，tag 从 Makefile 读取
HONK_PKG="$PACKAGE_PATH/openwrt-packages/honk"
if grep -qs '^CONFIG_PACKAGE_luci-app-honk=y' "${GITHUB_WORKSPACE:-.}"/Config/*.txt; then
	HONK_TAG=$(sed -n 's/^HONK_GIT_TAG:=.*,\([^),]*\))$/\1/p' "$HONK_PKG/Makefile" | head -n 1)
	FIX "honk-src" "$HONK_PKG/Makefile" sh -c 'rm -rf "$1/src" && git clone -q --depth=1 --branch "$2" https://github.com/daeuniverse/honk "$1/src"' _ "$HONK_PKG" "${HONK_TAG:-v0.1.0-beta.8}"
	# honk/Makefile 的 Build/Compile 执行的是 $(PKG_DIR)/build.sh（openwrt-packages 提供），
	# 不是 honk/src/build.sh；这里强制它走 rustup 的 pinned toolchain，避开 OpenWrt tools/rust 1.99.1
	FIX "honk-build-path" "$HONK_PKG/build.sh" sed -i '/^unset CFLAGS /a unset RUSTC CARGO RUSTUP_TOOLCHAIN CARGO_HOME\nexport PATH="$HOME/.cargo/bin:$PATH"\necho "honk: cargo=$(command -v cargo) $(cargo --version)"\necho "honk: rustc=$(rustc --version) sysroot=$(rustc --print sysroot)"' "$HONK_PKG/build.sh"
fi

#honk 配置目录加入 sysupgrade 保留列表（幂等；auth.dae/config.dae/data 一并保留，data 与 keep.d 重叠处由 sysupgrade sort -u 去重）
SYS_CONF="$PACKAGE_PATH/base-files/files/etc/sysupgrade.conf"
FIX "honk-keep" "$SYS_CONF" sh -c 'grep -qsE "^/etc/honk/?$" "$1" || echo "/etc/honk/" >> "$1"' _ "$SYS_CONF"
FIX "maofan-stats-keep" "$SYS_CONF" sh -c 'grep -qsE "^/etc/maofan/?$" "$1" || echo "/etc/maofan/" >> "$1"' _ "$SYS_CONF"
