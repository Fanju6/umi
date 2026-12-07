#!/usr/bin/env bash
set -Eeuo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
source "$repo/config/bakasu-umi.env"
work="${1:-$repo/.work/bakasu}"
mkdir -p "$work"
work="$(cd "$work" && pwd)"
kernel="$work/kernel"
driver="$work/BakaSU"
out="$work/output"

fetch_pin() {
    local url="$1" sha="$2" target="$3"
    shift 3
    if [[ ! -d "$target/.git" ]]; then
        git init -q "$target"
    fi
    if [[ "$(git -C "$target" rev-parse --verify HEAD 2>/dev/null || true)" != "$sha" ]]; then
        git -C "$target" fetch "$@" "$url" "$sha"
        git -C "$target" checkout -q --detach FETCH_HEAD
    fi
    [[ "$(git -C "$target" rev-parse HEAD)" == "$sha" ]]
}

fetch_pin "$LINEAGE_KERNEL_REPO" "$LINEAGE_KERNEL_SHA" "$kernel" --depth 1
# BakaSU derives its userspace protocol version from the complete commit count.
fetch_pin "$BAKASU_REPO" "$BAKASU_SHA" "$driver"
if [[ -f "$driver/.git/shallow" ]]; then
    git -C "$driver" fetch --unshallow "$BAKASU_REPO" "$BAKASU_SHA"
fi

patch="$repo/patches/bakasu-umi-4.19.patch"
if ! git -C "$kernel" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$kernel" apply "$patch"
fi
if [[ ! -L "$kernel/drivers/kernelsu" ]]; then
    ln -s ../../BakaSU/kernel "$kernel/drivers/kernelsu"
fi
[[ "$(readlink "$kernel/drivers/kernelsu")" == ../../BakaSU/kernel ]]
if ! grep -Fxq 'source "drivers/kernelsu/Kconfig"' "$kernel/drivers/Kconfig"; then
    printf '\nsource "drivers/kernelsu/Kconfig"\n' >> "$kernel/drivers/Kconfig"
fi
if ! grep -Fxq 'obj-$(CONFIG_KSU) += kernelsu/' "$kernel/drivers/Makefile"; then
    printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$kernel/drivers/Makefile"
fi

clang_dir="$work/tools/clang-r596125"
if [[ -n "${KERNEL_CLANG_BIN:-}" ]]; then
    clang_dir="$(cd "$KERNEL_CLANG_BIN/.." && pwd)"
elif [[ ! -x "$clang_dir/bin/clang" ]]; then
    mkdir -p "$clang_dir"
    curl -fLsS --retry 3 --connect-timeout 30 --max-time 900 "$CLANG_ARCHIVE" |
        tar -xzf - -C "$clang_dir"
fi
export PATH="$clang_dir/bin:$PATH"
# This Android LLD needs libxml2.so.16. Keep it in the working directory on Ubuntu 24.04.
host_lib="$work/tools/clang-host-libs/usr/lib/x86_64-linux-gnu"
if [[ ! -f "$host_lib/libxml2.so.16" ]]; then
    package="$work/tools/libxml2-16.deb"
    curl -fLsS --retry 3 --connect-timeout 20 --max-time 120 "$CLANG_LIBXML_DEB" -o "$package"
    printf '%s  %s\n' "$CLANG_LIBXML_SHA" "$package" | sha256sum -c -
    dpkg-deb -x "$package" "$work/tools/clang-host-libs"
fi
export LD_LIBRARY_PATH="$host_lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
clang --version | tee "$work/clang-version.txt"
grep -Fq 'clang version 22.0.2' "$work/clang-version.txt"

# Match the stock module release string even though this build applies a patch.
printf '%s\n' "-g${LINEAGE_KERNEL_SHA:0:12}" > "$kernel/.scmversion"
mkdir -p "$out"
args=(O="$out" ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu-
      CROSS_COMPILE_COMPAT=arm-linux-gnueabi-)
make -C "$kernel" "${args[@]}" vendor/kona-perf_defconfig
config_dir="$kernel/arch/arm64/configs/vendor"
bash "$kernel/scripts/kconfig/merge_config.sh" -m -O "$out" "$out/.config" \
    "$config_dir/debugfs.config" "$config_dir/xiaomi/sm8250-common.config" \
    "$config_dir/xiaomi/umi.config"
"$kernel/scripts/config" --file "$out/.config" \
    --enable KSU --enable KSU_MANUAL_HOOK \
    --enable KSU_MANUAL_HOOK_AUTO_SETUID_HOOK --enable KSU_MANUAL_HOOK_AUTO_INITRC_HOOK \
    --enable KSU_MANUAL_HOOK_AUTO_INPUT_HOOK --disable KSU_DEBUG --disable KSU_SUSFS
make -C "$kernel" "${args[@]}" olddefconfig
for option in KSU KSU_MANUAL_HOOK KALLSYMS_ALL CFI_CLANG LTO_CLANG MODVERSIONS SECURITY_SELINUX; do
    grep -Fxq "CONFIG_$option=y" "$out/.config"
done
for option in SUSFS TRACEPOINT_HOOK DEBUG; do
    if grep -Fxq "CONFIG_KSU_$option=y" "$out/.config"; then
        printf 'Unexpected BakaSU option: %s\n' "$option" >&2
        exit 1
    fi
done

if [[ "${DRIVER_ONLY:-0}" == 1 ]]; then
    make -C "$kernel" "${args[@]}" -j"${JOBS:-8}" security/selinux/
    make -C "$kernel" "${args[@]}" -j"${JOBS:-8}" drivers/kernelsu/
    exit
fi
make -C "$kernel" "${args[@]}" -j"${JOBS:-8}" Image dtbs
[[ "$(<"$out/include/config/kernel.release")" == "$STOCK_KERNEL_RELEASE" ]]
image="$out/arch/arm64/boot/Image"
grep -aFq "${BAKASU_SHA:0:8}" "$image"
grep -Eq '[[:space:]]ksu_handle_execveat$' "$out/System.map"
grep -Eq '[[:space:]]ksu_handle_sys_reboot$' "$out/System.map"
sha256sum "$image"
