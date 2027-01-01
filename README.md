# Debian for Redmi Note 13 Pro 5G (garnet)

Debian forky arm64 and custom Linux kernel image for the Xiaomi Redmi Note
13 Pro 5G (`garnet`, Qualcomm SM7435 / Adreno 710).

The Debian image includes:

- Debian forky arm64 userland with selectable desktop bundles: KDE Plasma,
  GNOME, Phosh, Plasma Mobile, Xfce, LXQt, Cinnamon, Sway, or Hyprland
- Upstream Mesa (the `mesa` submodule), built for arm64
- Freedreno Gallium + Turnip Vulkan for the `msm` DRM/KMS driver, with
  softpipe only as an explicit software fallback
- Garnet firmware extracted into `/lib/firmware`
- ADSP sensors via `hexagonrpcd`, libssc and `iio-sensor-proxy` (SSC accelerometer
  enabled)
- WPSS startup script and `garnet-wpss.service` (plus QRTR/WPSS helper services)
- Garnet/SM7435 kernel configuration in the arm64 `defconfig` (loadable modules
  for display, touch, UFS, USB gadget and Waydroid: Binder, namespaces, cgroups,
  overlayfs and nftables/iptables NAT)
- NetworkManager, OpenSSH, and desktop network/audio integration
- Rootfs overlay support (`overlay=`) applied on top of everything
- Additional package list support (`additional_pkgs=`)

Mesa is compiled natively in a Debian build chroot with an arm64 cross
toolchain, not under QEMU.

The builder also produces the recovery initramfs, a U-Boot image, and a
bootable FAT32 image (sized to its contents) containing the kernel, DTB, initramfs, and
XimisBL entry.

## Hardware status

| Feature | Status | Notes |
| --- | --- | --- |
| Display | Working | 1220x2712 panel |
| Touch | Working | |
| GPU acceleration (3D/2D) | Working | Adreno 710, Mesa Freedreno + Turnip |
| UFS | Working | |
| Buttons | Working | |
| USB networking | Working | |
| USB OTG | Working | |
| Wi-Fi | Working | |
| GPS | Working | First fix can take 10+ minutes; use open sky |
| Speakers | Working | |
| Flashlight | Working | |
| Haptics | Working | Constant force only, same as downstream |
| Sensors | Working | Magnetometer, gyroscope etc.; orientation exposed to desktops through `iio-sensor-proxy` and libssc; proximity is listed separately |
| Modem: SMS | Working | |
| Modem: calls | Partial | No call audio |
| Modem: mobile data / roaming | Broken | Modem Crashes as soon as it tries to work |
| NFC | Untested | |
| Microphone | Partial | Bottom mic works; top mic is disabled (unreliable) |
| Suspend | Partial | Deep sleep; reliability not fully verified |
| Proximity sensor | Broken | Ultrasonic on this phone; no working driver or userspace replacement yet |
| Cameras | Broken | |
| Headphone Jack | Broken | |
| Fingerprint | Broken | |

## Directory layout

```text
debian-garnet-builder/
├── build.sh                  # entry point (rootfs, kernel, initrd, u-boot, boot image)
├── setup.sh                  # merge configs/ into build/config and init submodules
├── configs/                  # tracked configuration fragments (default merged last)
├── files/                    # boot entry, topology source, desktop/session configs
├── initramfs/                # recovery initramfs source tree
├── initramfs-overlay/        # files copied on top of the staged initramfs (ADSP firmware)
├── overlay/                  # rootfs overlay (units, scripts, display setup, sensor configs, UCM)
├── audioreach-topology/      # AudioReach topology building blocks (submodule)
├── buffybox/                 # buffyboard source (submodule)
├── linux/                    # Linux kernel submodule
├── mesa/                     # upstream Mesa submodule
├── u-boot/                   # U-Boot submodule
└── build/                    # generated outputs (config, images, kernel, Mesa, build trees)
```

## Host requirements

On Debian forky, install the cross-build and imaging tooling:

```sh
sudo apt install debootstrap qemu-user-static binfmt-support \
    gcc-aarch64-linux-gnu g++-aarch64-linux-gnu pkg-config \
    meson ninja-build e2fsprogs libwayland-bin dosfstools mtools \
    build-essential bc bison flex libssl-dev libelf-dev \
    android-sdk-libsparse-utils m4 alsa-utils git scdoc \
    rustc rust-src bindgen
```

`alsatplg` (alsa-utils, recent enough for AudioReach) and `m4` compile the
topology; `scdoc` may also be needed by buffybox.

`mkbootimg` is required for `uboot`; `mkfs.ext4` and `losetup` are used to create
and loop-mount `debian-garnet.img`. `ssh` (openssh-client) is used by the incremental `deploy` command. Sudo is used for
`losetup`, loop mounts, chroot operations, and filesystem formatting. Run
`./build.sh` as a normal user (not with `sudo`), so host build outputs stay
owned by the user.

## Setup and configuration

Run `./setup.sh` before building (and after changing configs). It merges the
selected files from `configs/` into the generated, untracked `build/config`
file, then initializes and updates the git submodules:

```sh
./setup.sh                 # merge all configs, with configs/default always last
./setup.sh default         # use configs/default
./setup.sh base local      # merge configs/base then configs/local (later wins)
```

When merging all fragments, `configs/default` is always placed at the bottom
(last), regardless of alphabetical order. Edit files under `configs/` rather
than editing `build/config` directly, then re-run `./setup.sh`. If
`build/config` is missing, `./build.sh` will remind you to run `./setup.sh`.

The configuration parameters are:

| Parameter | Meaning |
| --- | --- |
| `kernel_src=linux` | Path to the Linux kernel source tree (relative or absolute) |
| `configs="defconfig"` | Kconfig targets merged in order. The arm64 `defconfig` includes the SM7435/garnet platform and Waydroid/Binder options (drivers as modules where supported). |
| `output=build` | Output directory. Everything the builder produces goes here (relative to the project or absolute). |
| `envs="ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-"` | Environment passed to `make` for kernel builds. |
| `kernel_targets="Image dtbs modules"` | Kernel targets built after configuration. |
| `fw=linux-firmware-garnet.tar.gz` | Firmware tarball. Extracted into `<rootfs>/lib/firmware`; it must contain `qcom/sm7435/garnet/wpss.mdt` etc. |
| `jobs=$(nproc)` | Parallel build jobs. |
| `busybox_link=...` | Busybox binary for the recovery initramfs (cached as `<output>/busybox` and installed as `bin/busybox`). |
| `initramfs_overlay=initramfs-overlay` | Directory copied on top of the staged recovery initramfs (contains the ADSP firmware files). |
| `initrd-modules="..."` | Kernel module names copied into the initramfs under `/lib/modules/<kernelrelease>`. Dependencies from each module's `.modinfo` are included automatically and loaded in dependency order by the initrd before mounting the root filesystem. Defaults include the USB gadget/RNDIS, UFS, display panel, touch, and Type-C modules needed for recovery and early boot. |
| `rootfs_size=auto` | `auto` uses a 16G rootfs partition during the build, shrinks it to contents + 512 MiB afterwards, and the first-boot service expands it to fill the USB/UFS device. A fixed size like `12G` overrides the build-time size only. |
| `rootfs_label=rootfs` | ext4 label for a newly created rootfs image (also used by `root=LABEL=rootfs`). |
| `desktop=plasma-mobile` | Desktop bundle: `kde`/`plasma`, `gnome`, `phosh`, `plasma-mobile`, `xfce`, `lxqt`, `cinnamon`, `sway`, `hyprland`/`hypr`, or `none` (console only; add `initrd.buffyboard=true initrd.set-scaled-font=true` to `cmdline=` for an on-screen keyboard and scaled console font). KDE and GNOME use SDDM and GDM; Xfce, LXQt, Cinnamon, Sway, and Hyprland use LightDM; Phosh and Plasma Mobile use greetd. Most desktops are rotated to landscape with the camera notch on the left; X11 display rotation and touch mapping are handled by `overlay/usr/bin/garnet-display-setup` (also used by SDDM Xsetup). LightDM auto-starts Onboard in the greeter. |
| `rootfs_release=forky` | Debian release for debootstrap. |
| `rootfs_mirror=http://deb.debian.org/debian` | Debian mirror for debootstrap. |
| `rootfs_user=user`, `rootfs_password=1234` | User created in a fresh rootfs; groups: `sudo audio video render input plugdev netdev bluetooth dialout`. |
| `rootfs_locales="en_US.UTF-8"`, `rootfs_lang=en_US.UTF-8` | Generated locales and default locale. |
| `mesa_src=mesa` | Mesa source tree (relative to project or absolute). |
| `overlay=overlay` | Rootfs overlay directory (relative or absolute). Its contents are copied onto the rootfs after everything else. |
| `buffyboard_initrd=yes` | Bundles buffyboard into the recovery initramfs (glibc binary + libs under `/opt/buffyboard`, started via its own loader). Runtime use is opt-in via `initrd.buffyboard=true` on the kernel command line. Needs `uinput` in the kernel. Run `./build.sh rootfs` (or `buffyboard`) before `initrd`. |
| `buffybox_src=buffybox` | buffybox git submodule (buffyboard source), cross-compiled for `buffyboard_initrd=yes`. |
| `audioreach_src=audioreach-topology` | AudioReach topology submodule used to compile `files/*.m4`. |
| `additional_pkgs=""` | Extra space-separated packages to install into the rootfs. |
| `cmdline="..."` | Kernel command line written into the Linux entry of XimisBL's `entries.ini` (replaces the template's `cmdline = @CMDLINE@` line). The default enables normal boot from `PARTLABEL=userdata`; initrd options are listed under [Initrd command line options](#initrd-command-line-options). |
| `uboot_src=u-boot` | U-Boot source tree (git submodule, relative or absolute). |

## Usage

```sh
# Build everything: kernel, rootfs, initramfs, u-boot, and boot images
./build.sh

# Rootfs only: packages, firmware, WPSS, overlay, Mesa compile + install
./build.sh rootfs

# Rebuild Mesa and install it into the existing rootfs image
./build.sh mesa

# Kernel only (uses kernel_src, configs, envs, kernel_targets)
./build.sh kernel

# Build the recovery initramfs
./build.sh initrd

# Build U-Boot and create build/u-boot.img
./build.sh uboot

# Stage XimisBL files in build/esp
./build.sh esp

# Incrementally deploy boot files, modules and rootfs files to a running device
./build.sh deploy user@192.168.0.123
./build.sh deploy user@192.168.0.123 --mesa --rootfs-dir path/to/tree

# Recreate the rootfs from debootstrap instead of updating the existing image
./build.sh rootfs --from-scratch

# Re-download busybox when building the initramfs
./build.sh initrd --refresh-busybox

# Override config values without editing the file
./build.sh --kernel-src "$HOME/.local/linux" --fw "$HOME/fw.tar.gz"
./build.sh --jobs 8
```

If `build/debian-garnet.img` already exists, `./build.sh` updates it
incrementally. Use `--from-scratch` to recreate it with `debootstrap`.

### What the rootfs stage does

1. Creates/bootstraps the arm64 ext4 image if needed (`debootstrap --foreign` +
   second stage via QEMU), or mounts the existing image.
2. Writes apt sources (`main contrib non-free-firmware`, source entries),
   hostname `garnet`, and hosts.
3. Installs the base package set and the selected desktop package set, plus any
   packages in `additional_pkgs`.
4. Creates/configures the `rootfs_user` user and locales if missing.
5. Installs the Mesa dependencies (`--no-install-recommends`).
6. Extracts `fw` into `/lib/firmware`, then installs the topologies compiled
   from `files/*.m4` (`m4 -I audioreach-topology` + `alsatplg`, output in
   `build/topology/`), replacing the stale one in the tarball. The same
   binaries are added to the initramfs (the ASoC card binds before the rootfs
   is mounted).
7. Installs desktop files from `files/`:
   - Phosh: `files/start-phosh.service` as `/etc/greetd/config.toml` with
     `user` replaced by `rootfs_user`.
   - Plasma Mobile: installs `files/plasma-mobile-session` as
     `/usr/bin/plasma-mobile-session` and `files/greetd-plasma-mobile.toml`
     as `/etc/greetd/config.toml` (with `user` replaced by `rootfs_user`).
   - Sway/Hyprland: installs the LightDM session files, `garnet-wayland-session`,
     and the Sway/Hyprland display, touch, and keybind configs.
   - KDE: installs `files/kwinoutputconfig.json` for landscape output.
   - LightDM desktops: selects the matching LightDM `user-session`.
8. Stages the built kernel modules from `build/kernel` into
   `build/kernel-artifacts/<kernelrelease>`, installs them into
   `/lib/modules/<kernelrelease>` (`modules_install`), and runs `depmod`.
9. Bootstraps a Mesa build chroot in `build/mesa-builder/` (first run only)
    and configures Mesa with:

    ```text
    --prefix=/usr --libdir=lib/aarch64-linux-gnu
    -Dplatforms=wayland,x11
    -Dgallium-drivers=freedreno,softpipe
    -Dvulkan-drivers=freedreno
    -Dfreedreno-kmds=msm
    -Dllvm=disabled
    -Dglx=dri
    -Degl=enabled
    -Dgbm=enabled
    -Dgles1=disabled
    -Dgles2=enabled
    -Dvulkan-layers=
    -Dvideo-codecs=
    -Dgallium-rusticl=false
    ```

10. Compiles with `ninja`, stages to `build/mesa-stage/`, removes stale Debian
    `libgallium-*.so` and `*_drv_video.so`, copies the staged Mesa into the
    rootfs, and runs `ldconfig`.
11. Copies the configured `overlay` directory on top of the rootfs (WPSS,
    sensors, GNSS, grow-rootfs, X11 display rotation/touch mapping, Onboard
    autostart, and desktop configs), then enables the systemd services
    including the display manager for the selected desktop (`sddm`, `gdm3`,
    `lightdm`, `greetd`; none for `none`). When `buffyboard_initrd=yes`,
    buffyboard is cross-compiled before this step.
12. Unmounts the image and runs `e2fsck -f -n` (auto mode also shrinks the image
    to its contents + 512 MiB first).

### Kernel stage

The kernel is built out-of-tree with `O=build/kernel`, using the configured
`envs`, `configs`, and `kernel_targets`. If the kernel source tree still
contains artifacts from an earlier in-tree build, the builder automatically
runs `make mrproper` first (generated files only) so the out-of-tree build can
proceed. Convenience copies end up in `build/kernel-artifacts/`:

```text
build/kernel-artifacts/Image
build/kernel-artifacts/sm7435-xiaomi-garnet.dtb
```

The full kbuild tree remains in `build/kernel/`.

### Initramfs, U-Boot, and XimisBL files

- `build/initramfs.img` is packed from `initramfs/`, the cached busybox
  binary downloaded from `busybox_link`, `initramfs_overlay` copied on top
  (ADSP firmware under `/lib/firmware/qcom/sm7435/garnet/adsp.*`), and the
  modules listed in `initrd-modules` with their dependencies under
  `/lib/modules/<kernelrelease>` (loaded by `/sbin/init` in dependency order).
- `build/u-boot.img` is built from `uboot_src` with out-of-tree output in
  `build/u-boot/`:
  `xiaomi_garnet_defconfig qcom-phone.config`, then `make`, then
  `mkbootimg --header_version 4`.
- `build/esp/` holds `linux/vmlinuz.efi` (kernel `Image`), the DTB,
  `linux/initramfs.img`, and `XimisBL/entries.ini` (with the Linux entry's
  `cmdline` filled in from `cmdline=` in the config).
- `build/debian-garnet.img` is a plain ext4 filesystem.

### Initrd command line options

The recovery initramfs parses these kernel command line options:

| Option | Meaning |
| --- | --- |
| `root=` or `ROOT=` | Root device or tag to boot: `PARTLABEL=...`, `LABEL=...`, `UUID=...`, `PARTUUID=...`, or a `/dev` path. Required for booting. |
| `gpt_part=` or `GPT_PART=` | GPT container block device to attach with `losetup -P` when the root is a loop subpartition (`/dev/loop*p*`). |
| `rootfstype=` | Filesystem type used when mounting the root device. |
| `rootflags=` | Extra mount options appended to `rw` when mounting the root device. |
| `init=` | Init binary to execute after `switch_root` (default `/sbin/init`). |
| `initrd.ip=` | Device-side USB RNDIS address/CIDR used by recovery networking (default `172.16.42.1/24`). |
| `initrd.debug=true` | Enter the interactive recovery/debug shell instead of booting the root device immediately. |
| `initrd.buffyboard=true` | Start the bundled buffyboard on-screen keyboard and keep it alive (requires building with `buffyboard_initrd=yes`). Disabled by default; add it to `cmdline=` to enable. |
| `initrd.set-scaled-font=true` | Load the scaled console font (`Uni2-Terminus28x14`) in the initrd. Disabled by default; add it to `cmdline=` to enable. |

The default `cmdline=` in `configs/default` enables normal boot only; the two
optional initrd features above are left out unless added. For a console system
with on-screen keyboard, set `desktop=none` and add both to `cmdline=`:
`initrd.buffyboard=true initrd.set-scaled-font=true`. Other kernel
arguments (for example `rdinit=`, `console=`, `loglevel=`, `rw`, and
`initrd=`/`dtb=`) are passed to Linux/EFI or XimisBL rather than handled by
the initrd script.

## Mesa source (`mesa`)

`mesa/` is a submodule of upstream Mesa,
`https://gitlab.freedesktop.org/mesa/mesa.git`.

## Using the image

`build/debian-garnet.img` is a plain ext4 filesystem (label `rootfs`). Flash it
with `fastboot flash userdata build/debian-garnet.img`. The first-boot service
grows the filesystem to the partition size; the partition table is not touched.

Booting is done by [XimisBL](https://github.com/ximiyad123/XimisBL). Clone it
into `XimisBL/` (needs `clang` and `lld`), run `./build.sh esp` and flash
`build/esp.img` to the EFI system partition. This replaces everything on it. To
inspect the image: `sudo mount -o loop build/esp.img build/esp`.

`./build.sh deploy user@host` updates `\linux\` on the FAT partition that has
`XimisBL/entries.ini`, plus kernel modules and rootfs files, over SSH.
