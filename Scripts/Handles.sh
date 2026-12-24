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

#maofan首页：曲线线宽走CSS覆盖，NAT卡片改NSS/PPE占用（增量补丁，锚点失配则整体跳过）
MF_JS="$PACKAGE_PATH/luci-theme-maofan/packages/luci-app-maofan/htdocs/luci-static/resources/maofan/dashboard.js"
MF_DIR="$(dirname "$MF_JS")"
MF_PATCH="$(dirname "$0")/patches/luci-app-maofan"
mf_stroke() {
	grep -q 'mf-ath-stroke' "$MF_DIR/dashboard.css" || cat "$MF_PATCH/stroke.css" >> "$MF_DIR/dashboard.css"
}
mf_patch() { grep -q 'NSS / PPE 占用' "$1" || { patch --batch --forward --dry-run "$1" "$2" && patch --batch --forward --no-backup-if-mismatch "$1" "$2"; }; }
FIX "theme-maofan-stroke" "$MF_DIR" mf_stroke
FIX "theme-maofan-card" "$MF_DIR" mf_patch "$MF_JS" "$MF_PATCH/dashboard-card.patch"

#修改mini-diskmanager菜单位置
FIX "mini-diskmanager" "$PACKAGE_PATH/luci-app-mini-diskmanager" sed -i "s/services/system/g" \
	"$PACKAGE_PATH/luci-app-mini-diskmanager/luci-app-mini-diskmanager/root/usr/share/luci/menu.d/luci-app-mini-diskmanager.json"

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"

# 添加并配置 luci-app-athena-led
ATHENA_LED_DIR="./package/emortal/luci-app-athena-led"
REPO_URL="https://github.com/shaoyifan/athena-led.git"
TEMP_DIR="athena_led_temp"

rm -rf "$ATHENA_LED_DIR" "$TEMP_DIR" 2>/dev/null

if git clone -b main --depth=1 "$REPO_URL" "$TEMP_DIR"; then
    echo " "

    mkdir -p "$ATHENA_LED_DIR"
    cp -r "$TEMP_DIR/luci-app-athena-led/"* "$ATHENA_LED_DIR/"
    rm -rf "$TEMP_DIR"

    MAKEFILE_PATH="$ATHENA_LED_DIR/Makefile"
    if [ -f "$MAKEFILE_PATH" ]; then
        sed -i 's/@TARGET_qualcommax_ipq60xx_DEVICE_jdcloud_re-cs-02//g' "$MAKEFILE_PATH"
        echo "@TARGET_qualcommax_ipq60xx_DEVICE_jdcloud_re-cs-02 remove!"
    fi

    [ -f "$ATHENA_LED_DIR/root/usr/sbin/athena-led" ] && chmod +x "$ATHENA_LED_DIR/root/usr/sbin/athena-led"
    [ -f "$ATHENA_LED_DIR/root/etc/init.d/athena_led" ] && chmod +x "$ATHENA_LED_DIR/root/etc/init.d/athena_led"

    echo "luci-app-athena-led has been added and fixed!"
fi

# --- 10. 首页概览：CPU/NSS/PPE 三行统一进度条（整文件覆盖，保留 Settings.sh 的 luciversion 锚点）---
SYS_10="./feeds/luci/modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js"
SYS_10_SRC="$(dirname "$0")/patches/luci-mod-status/10_system.js"
FIX "luci-mod-status" "$(dirname "$SYS_10")" cp -f "$SYS_10_SRC" "$SYS_10"

# --- 12. honk：官方配方要求源码预置在 honk/src，tag 从 Makefile 读取 ---
HONK_PKG="$PACKAGE_PATH/openwrt-packages/honk"
if [ -f "$HONK_PKG/Makefile" ] && grep -qs "^CONFIG_PACKAGE_luci-app-honk=y" ./Config/*.txt "${GITHUB_WORKSPACE:-.}"/Config/*.txt; then
	echo " "
	HONK_TAG=$(sed -n 's/^HONK_GIT_TAG:=.*,\([^),]*\))$/\1/p' "$HONK_PKG/Makefile" | head -n 1)
	: "${HONK_TAG:=v0.1.0-beta.8}"
	rm -rf "$HONK_PKG/src"
	git clone --depth=1 --branch "$HONK_TAG" https://github.com/daeuniverse/honk "$HONK_PKG/src"
fi

# --- 13. honk 凭据 /etc/honk/auth.dae 加入 sysupgrade 保留列表（写法幂等）---
SYS_CONF="./package/base-files/files/etc/sysupgrade.conf"
if [ -f "$SYS_CONF" ]; then
	echo " "

	if grep -qs "^/etc/honk/auth.dae$" "$SYS_CONF"; then
		echo "sysupgrade.conf already keeps /etc/honk/auth.dae!"
	else
		echo "/etc/honk/auth.dae" >> "$SYS_CONF"
		echo "sysupgrade.conf now keeps /etc/honk/auth.dae!"
	fi
else
	echo " "
	echo "[skip] base-files sysupgrade.conf not found - auth.dae will NOT survive sysupgrade"
fi
