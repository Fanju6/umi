# BakaSU on LineageOS 24.0 for Xiaomi Mi 10

The target is Xiaomi Mi 10 (`umi`) on `24.0-20261129-NIGHTLY-umi`. The build uses the pinned Linux 4.19 source and the Android Clang r596125 toolchain reported by this ROM. It builds BakaSU into the kernel with the manual hooks and the original SELinux, CFI, LTO and module-versioning configuration.

The packaging step checks the downloaded boot image against LineageOS's SHA-256, replaces its kernel, and verifies that the ramdisk, DTB, header and command line match the original. It rebuilds and verifies the AVB hash footer on the candidate. The named GitHub Actions artifact includes the boot candidate, checksum and verification report.

On Ubuntu 24.04, install `bc bison cpio flex libssl-dev libelf-dev binutils-aarch64-linux-gnu binutils-arm-linux-gnueabi` and run:

```sh
bash scripts/build_bakasu_umi.sh
bash scripts/package_bakasu_umi.sh
```

The output is in `.work/bakasu/dist/`. For an offline build with an already verified backup from this same ROM, pass the working directory, the template path and its recorded SHA-256 to the packaging script. Keep the original image for rollback.

The first device test must check normal Android startup, unlocking the primary user's storage, SELinux Enforcing and approval of an app's Root request in BakaSU Manager. Automated build and boot image verification cannot establish these runtime results.
