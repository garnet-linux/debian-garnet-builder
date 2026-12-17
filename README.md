# Debian rootfs builder for Redmi Note 13 Pro 5G (garnet)

Builder for a Debian trixie arm64 rootfs and custom Linux kernel for the
Xiaomi Redmi Note 13 Pro 5G (`garnet`, Qualcomm SM7435 / Adreno 710).

The rootfs includes:

- Debian trixie arm64 userland and KDE Plasma (`kde-plasma-desktop`, SDDM)
- Mesa cross-compiled from `mesa-adreno710` (the `dev/adreno-main` branch of
  `mesa-for-android-container` at `eb3e7fd4f0`, with Adreno 710 support and
  the "no default Zink" EGL fix)
- Freedreno Gallium + Turnip Vulkan for the `msm` DRM/KMS driver, with
  softpipe only as an explicit software fallback
- Garnet firmware extracted into `/lib/firmware`
- WPSS startup script and `garnet-wpss.service` (plus QRTR/WPSS helper services)
- NetworkManager, OpenSSH, Plasma NetworkManager/PulseAudio integration

Mesa is always cross-compiled on the host; it is never compiled inside QEMU or
the chroot.

## Directory layout

```text
rootfs-debian/
├── build.sh                  # builder entry point
├── config                    # builder configuration
├── README.md
├── files/
│   ├── garnet-wpss-start     # exact WPSS remoteproc startup script
│   └── garnet-wpss.service   # Exact systemd unit for WPSS
├── mesa-adreno710/           # git repo ready to push (branch garnet-adreno710)
├── mesa-fix-no-default-zink.patch  # reference copy of the EGL fix
└── build/                    # all generated outputs live here
    ├── rootfs.img            # Debian trixie arm64 rootfs image
    ├── mesa-build/           # Mesa cross build tree
    ├── mesa-stage/           # staged Mesa install
    ├── cross-tools/          # generated cross wrappers / meson cross file
    ├── kernel/               # kbuild O= output
    ├── kernel-artifacts/     # convenient Image + DTB copies
    └── rootfs-mnt/           # temporary loop mount point
```

The top-level builder directory is intentionally **not** a git repository.
`mesa-adreno710/` is a git repository on branch `garnet-adreno710` with the
fix commit on top of `eb3e7fd4f0`, ready for the user to push.

## Host requirements

On Debian trixie, install the cross-build and rootfs tooling:

```sh
sudo apt install debootstrap qemu-user-static binfmt-support \
    gcc-aarch64-linux-gnu g++-aarch64-linux-gnu pkg-config \
    meson ninja-build e2fsprogs libwayland-bin \
    build-essential bc bison flex libssl-dev libelf-dev
```

Sudo is used for loop mounts, chroot operations, and installing files into the
rootfs image. Run `./build.sh` as a normal user (not with `sudo`, so the host
build outputs stay owned by the user).

## Configuration (`config`)

Edit `config` before building:

| Parameter | Meaning |
| --- | --- |
| `kernel_src=/path/to/linux` | Path to the Linux kernel source tree (e.g. `$HOME/.local/linux`) |
| `configs="defconfig garnet-display-panel.config"` | Kconfig targets merged in order. `garnet-display-panel.config` is required after `defconfig`. |
| `output=build` | Output directory. Everything the builder produces goes here (relative to the project or absolute). |
| `envs="ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-"` | Environment passed to `make` for kernel builds. |
| `kernel_targets="Image qcom/sm7435-xiaomi-garnet.dtb"` | Kernel targets built after configuration. |
| `fw=/path/to/firmware.tar.gz` | Firmware tarball (e.g. `$HOME/firmware-garnetonly.tar.gz`). Extracted into `<rootfs>/lib/firmware`; it must contain `qcom/sm7435/garnet/wpss.mdt` etc. |
| `jobs=$(nproc)` | Parallel build jobs. |
| `rootfs_size=auto` | `auto` grows the image during build, shrinks it to its contents + 512 MiB afterwards, and the first-boot service expands it to fill the USB/UFS device it was flashed to. A fixed size like `12G` overrides the build-time size only. |
| `rootfs_label=garnet-rootfs` | ext4 label for a newly created image. |
| `desktop=kde` | Desktop bundle: `kde`/`plasma`, `gnome`, `phosh`, or `plasma-mobile`. Phosh installs the greetd config from `files/start-phosh.service`, replacing its `user` line with `rootfs_user`. |
| `rootfs_release=trixie` | Debian release for debootstrap. |
| `rootfs_mirror=http://deb.debian.org/debian` | Debian mirror for debootstrap. |
| `rootfs_user=user`, `rootfs_password=1234` | User created in a fresh rootfs; groups: `sudo audio video render input plugdev netdev bluetooth dialout`. |
| `rootfs_locales="en_US.UTF-8 ru_RU.UTF-8"`, `rootfs_lang=en_US.UTF-8` | Generated locales and default locale. |
| `mesa_src=mesa-adreno710` | Mesa source tree (relative to project or absolute). |

## Usage

```sh
# Build/update rootfs (incremental if build/rootfs.img exists) and build kernel
./build.sh

# Rootfs only: packages, firmware, WPSS, Mesa compile + install
./build.sh rootfs

# Rebuild Mesa and install it into the existing rootfs image
./build.sh mesa

# Kernel only (uses kernel_src, configs, envs, kernel_targets)
./build.sh kernel

# Recreate the rootfs from debootstrap instead of updating the existing image
./build.sh rootfs --from-scratch

# Override config values without editing the file
./build.sh --kernel-src "$HOME/.local/linux" --fw "$HOME/firmware-garnetonly.tar.gz"
./build.sh rootfs --fw "$HOME/firmware-garnetonly.tar.gz"
```

`./build.sh` does **not** start from zero when `build/rootfs.img` already
exists: it mounts the image read-write, skips already installed package groups,
extracts firmware, installs the WPSS files/service, compiles Mesa if needed,
installs Mesa into the rootfs, runs `ldconfig`, then unmounts and checks the
filesystem. If the image does not exist (or `--from-scratch` is given), it
creates the image and bootstraps Debian trixie arm64 with `debootstrap` first.

### What the rootfs stage does

1. Creates/bootstraps the arm64 ext4 image if needed (`debootstrap --foreign` +
   second stage via QEMU), or mounts the existing image.
2. Writes apt sources (`main contrib non-free-firmware`, source entries),
   hostname `garnet`, and hosts.
3. Installs the same base + KDE Plasma package set used for the working image:
   `systemd-sysv dbus sudo locales console-setup openssh-server network-manager
   plasma-nm plasma-pa tqftpserv qrtr-tools rmtfs protection-domain-mapper
   kde-plasma-desktop sddm kwin-wayland kwin-x11 xserver-xorg konsole dolphin`.
4. Creates/configures the `user` user and locales if missing.
5. Installs the Mesa cross-build dependencies (`--no-install-recommends`).
6. Extracts `fw` into `/lib/firmware`.
7. Installs `files/garnet-wpss-start` to `/usr/bin/garnet-wpss-start` (0755)
   and `files/garnet-wpss.service` to `/etc/systemd/system/`, installs
   `files/grow-rootfs` + `files/grow-rootfs.service` (first-boot expansion to
   full device size), and enables `garnet-wpss`, `tqftpserv`, `pd-mapper`,
   `qrtr-ns`, `rmtfs`, `NetworkManager`, `ssh`, `grow-rootfs`, and the display
   manager for the selected desktop (`sddm`, `gdm3`, or `greetd`).
   For `desktop=phosh`, `files/start-phosh.service` is installed as
   `/etc/greetd/config.toml` with its `user` line set to `rootfs_user`.
8. Installs the built kernel modules from `build/kernel` into
   `/lib/modules/<kernelrelease>` (`modules_install`) and runs `depmod`.
   `./build.sh kernel` also installs modules into an existing rootfs image;
   `./build.sh` builds the kernel first so the rootfs picks them up.
9. Generates cross wrappers under `build/cross-tools/` pointing at
   `build/rootfs-mnt`, configures Mesa with:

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
11. Unmounts the image and runs `e2fsck -f -n` (auto mode also shrinks the image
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

## Mesa source (`mesa-adreno710`)

`mesa-adreno710/` is a clone of
`https://github.com/lfdevs/mesa-for-android-container` checked out at
`eb3e7fd4f0` (`dev/adreno-main`, Mesa 27.0.0-devel) on branch
`garnet-adreno710`, with commit:

```text
egl: only enable zink when explicitly requested
```

This restores explicit-only Zink selection in `src/egl/main/eglapi.c` so
Wayland/EGL applications use the Adreno `msm` driver instead of failing to
create a Zink screen and falling back to softpipe/Kopper. The tree is clean and
ready for the user to push. The reference patch is also kept at
`mesa-fix-no-default-zink.patch`.

## Using the image

The resulting image is `build/rootfs.img` (ext4, label `garnet-rootfs`). The
USB rootfs is a separate mounted ext4 partition; the builder does not overwrite
it. If updating a mounted USB rootfs, copy the relevant rootfs contents with
`cp -a` (do not use `dd`).
