#!/usr/bin/env bash
set -Eeuo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
source "$repo/config/bakasu-umi.env"
work="${1:-$repo/.work/bakasu}"
work="$(cd "$work" && pwd)"
out="$work/dist"
image="$work/output/arch/arm64/boot/Image"
tools="$work/tools"
mkdir -p "$out" "$tools"
test -s "$image"
[[ "$(<"$work/output/include/config/kernel.release")" == "$STOCK_KERNEL_RELEASE" ]]

for entry in "mkbootimg android_system_tools_mkbootimg $MKBOOTIMG_SHA" \
             "avb android_external_avb $AVB_SHA"; do
    read -r name project pin <<< "$entry"
    target="$tools/$name"
    if [[ ! -d "$target/.git" ]]; then
        git init -q "$target"
    fi
    if [[ "$(git -C "$target" rev-parse --verify HEAD 2>/dev/null || true)" != "$pin" ]]; then
        git -C "$target" fetch --depth 1 "https://github.com/LineageOS/$project.git" "$pin"
        git -C "$target" checkout -q --detach FETCH_HEAD
    fi
    [[ "$(git -C "$target" rev-parse HEAD)" == "$pin" ]]
done

scratch="$(mktemp -d "$work/repack.XXXXXXXX")"
trap 'rm -r -- "$scratch"' EXIT
if [[ "$#" -eq 3 ]]; then
    stock="$(realpath "$2")"
    stock_sha="$3"
elif [[ "$#" -le 1 ]]; then
    stock="$work/stock-20261129-boot.img"
    stock_sha="$STOCK_BOOT_SHA"
    if [[ ! -f "$stock" ]]; then
        if ! curl -fLsS --connect-timeout 30 --max-time 300 --retry 2 \
            "$STOCK_BOOT_URL" -o "$scratch/stock-download.img"; then
            curl -fLsS --connect-timeout 30 --max-time 300 --retry 2 \
                'https://mirror.math.princeton.edu/pub/lineageos/full/umi/20261129/boot.img' \
                -o "$scratch/stock-download.img"
        fi
        printf '%s  %s\n' "$stock_sha" "$scratch/stock-download.img" | sha256sum -c -
        mv -- "$scratch/stock-download.img" "$stock"
    fi
else
    echo "usage: $0 [workdir [boot-template template-sha256]]" >&2
    exit 2
fi
[[ "$stock_sha" =~ ^[0-9a-f]{64}$ ]]
printf '%s  %s\n' "$stock_sha" "$stock" | sha256sum -c -

mkboot="$tools/mkbootimg"
avb="$tools/avb/avbtool.py"
python3 "$avb" info_image --image "$stock" > "$scratch/stock-avb.txt"
grep -Fq 'Algorithm:                NONE' "$scratch/stock-avb.txt"
grep -Fq 'Partition Name:        boot' "$scratch/stock-avb.txt"
grep -Fq "Prop: com.android.build.boot.os_version -> '17'" "$scratch/stock-avb.txt"
grep -Fq "Prop: com.android.build.boot.fingerprint -> '$STOCK_BOOT_FINGERPRINT'" "$scratch/stock-avb.txt"

python3 "$mkboot/unpack_bootimg.py" --boot_img "$stock" --out "$scratch/unpacked" \
    --format mkbootimg --null > "$scratch/args"
mapfile -d '' -t args < "$scratch/args"
replaced=0
for ((i=0; i<${#args[@]}-1; i++)); do
    if [[ "${args[$i]}" == --kernel ]]; then
        args[$((i+1))]="$image"
        replaced=$((replaced + 1))
    fi
done
[[ "$replaced" -eq 1 ]]
candidate="$scratch/boot.img"
python3 "$mkboot/mkbootimg.py" "${args[@]}" --output "$candidate"
kernel_sha="$(sha256sum "$image" | cut -d ' ' -f 1)"
python3 "$avb" add_hash_footer --image "$candidate" --partition_size 134217728 \
    --partition_name boot --algorithm NONE --hash_algorithm sha256 --salt "$kernel_sha" \
    --prop 'com.android.build.boot.os_version:17' \
    --prop "com.android.build.boot.fingerprint:$STOCK_BOOT_FINGERPRINT"
python3 "$avb" verify_image --image "$candidate"
python3 "$avb" info_image --image "$candidate" > "$scratch/boot-avb.txt"
python3 "$repo/scripts/check_experimental_boot.py" \
    "$stock" "$candidate" "$image" "$scratch/stock-avb.txt" "$scratch/boot-avb.txt" \
    --output "$scratch/boot-verification.json"

name=umi-LineageOS-24.0-20261129-BakaSU-boot.img
mv -- "$candidate" "$out/$name"
mv -- "$scratch/boot-verification.json" "$out/"
cp -- "$work/output/.config" "$out/kernel.config"
cp -- "$work/clang-version.txt" "$out/"
cat > "$out/provenance.txt" <<EOF
ROM=24.0-20261129-NIGHTLY-umi
KERNEL_COMMIT=$LINEAGE_KERNEL_SHA
KERNEL_RELEASE=$STOCK_KERNEL_RELEASE
BAKASU_COMMIT=$BAKASU_SHA
TEMPLATE_SHA256=$stock_sha
IMAGE_SHA256=$kernel_sha
RUNTIME_VALIDATED=false
EOF
(cd "$out" && sha256sum "$name" > SHA256SUMS)
printf 'Boot candidate: %s\n' "$out/$name"
