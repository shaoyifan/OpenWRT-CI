#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

# 上游已把 Rust 从 feeds/packages/lang/rust 提升为主仓库 tools/rust。
# 只有确实有包 select CONFIG_USE_RUST_TOOLCHAIN 时才需要准备宿主 Rust 并构建
# tools/rust + libstd-rust；本项目的 honk 自带 rustup 工具链，不需要这一整套。
make defconfig
if ! grep -Fxq 'CONFIG_USE_RUST_TOOLCHAIN=y' .config; then
	echo "No package needs the OpenWrt Rust toolchain - skipping tools/rust"
	exit 0
fi

RUST_VALUES="$PWD/include/rust-values.mk"
test -f "$RUST_VALUES"
RUST_VERSION=$(sed -n 's/^RUST_VERSION:=//p' "$RUST_VALUES" | head -n 1)
test -n "$RUST_VERSION"

RUSTUP_BIN=$(command -v rustup || true)
if [ -z "$RUSTUP_BIN" ]; then
	for candidate in "$HOME/.cargo/bin/rustup" /usr/bin/rustup; do
		if [ -x "$candidate" ]; then RUSTUP_BIN=$candidate; break; fi
	done
fi
if [ -z "$RUSTUP_BIN" ]; then
	echo "rustup is missing from the GitHub runner" >&2
	exit 1
fi
PATH="$(dirname "$RUSTUP_BIN"):$PATH"
export PATH

# tools/rust/Makefile 的 Host/Prepare/Toolchain 要求宿主 rustc 版本严格等于 RUST_VERSION
rustup toolchain install "$RUST_VERSION" --profile minimal
RUST_ROOT=$(rustup run "$RUST_VERSION" rustc --print sysroot)
test -x "$RUST_ROOT/bin/rustc"
test -x "$RUST_ROOT/bin/cargo"
HOST_RUST_VERSION=$("$RUST_ROOT/bin/rustc" --version | cut -d' ' -f2)
if [ "$HOST_RUST_VERSION" != "$RUST_VERSION" ]; then
	echo "host rustc $HOST_RUST_VERSION != OpenWrt RUST_VERSION $RUST_VERSION" >&2
	exit 1
fi

# 让 OpenWrt 直接使用该工具链；make defconfig 会 select USE_RUST_HOST / USE_RUST_TOOLCHAIN
sed -i -E '/CONFIG_RUST_TOOLCHAIN_(NONE|BUILD|PREBUILT|HOST)(=y| is not set)/d; /^CONFIG_RUST_TOOLCHAIN_HOST_PATH=/d' .config
{
	printf 'CONFIG_RUST_TOOLCHAINOPTS=y\n'
	printf 'CONFIG_RUST_TOOLCHAIN_HOST=y\n'
	printf 'CONFIG_RUST_TOOLCHAIN_HOST_PATH="%s"\n' "$RUST_ROOT"
} >> .config
make defconfig
grep -Fxq 'CONFIG_USE_RUST_HOST=y' .config || { echo "CONFIG_USE_RUST_HOST not enabled by defconfig" >&2; exit 1; }
grep -Fxq 'CONFIG_USE_RUST_TOOLCHAIN=y' .config || { echo "CONFIG_USE_RUST_TOOLCHAIN not enabled by defconfig" >&2; exit 1; }

REPORT_DIR="${GITHUB_WORKSPACE:-$PWD}/build-reports"
mkdir -p "$REPORT_DIR"
{
	printf 'Rust toolchain: %s\n' "$RUST_VERSION"
	printf 'Host Rust prefix: %s\n' "$RUST_ROOT"
	"$RUST_ROOT/bin/rustc" --version
} | tee "$REPORT_DIR/rust-toolchain.txt"
echo "Using runner Rust $RUST_VERSION for OpenWrt tools/rust (host mode)"
