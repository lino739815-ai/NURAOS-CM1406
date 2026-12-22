# NURAOS on the ASUS Chromebook CM1406

[![Build and offline tests](https://github.com/lino739815-ai/NURAOS-CM1406/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/lino739815-ai/NURAOS-CM1406/actions/workflows/build.yml)

**NURAOS** is an experimental postmarketOS-based system for the ASUS Chromebook
CM1406 (Google Tarkin). It uses Alpine Linux, musl, OpenRC and `apk` and is
installed to a USB drive. It is not an Ubuntu or Arch Linux port.

| | |
|---|---|
| **Version** | `1.02` |
| **Device** | ASUS Chromebook CM1406, `google,tarkin`, MediaTek MT8189 |
| **Graphics** | Mali-G57; hardware acceleration is not established |
| **Install target** | USB drive; the internal eMMC is not an install target |

> ## Status: experimental — no physical boot has been confirmed
>
> CI checks scripts, packages and image-building logic; it does not boot a
> CM1406. Hardware tables and reports distinguish source-level configuration
> from anything measured on the device. See
> [`docs/HARDWARE-AUDIT.md`](docs/HARDWARE-AUDIT.md) and
> [`docs/HARDWARE_TESTING.md`](docs/HARDWARE_TESTING.md) before relying on a
> component.

The USB installer leaves ChromeOS on the internal eMMC, but it **does change
ChromeOS USB-boot NVRAM flags** (`dev_boot_external` or `dev_boot_usb`, and
`dev_boot_signed_only`). It does not write the eMMC, GBB, or write-protect state.
The boot-flag changes can remain after the USB drive is removed.

## What the installer does

The installer runs on the CM1406 in ChromeOS Developer Mode. It prepares the
USB system from the Chromebook's own ChromeOS kernel and the NURAOS rootfs,
installs the selected packages and desktop, writes the USB layout, and reads
back the result. The kernel is re-signed with developer keys already on the
Chromebook. The script checks the target and asks for an explicit confirmation
before erasing it.

The installer does **not** install to the eMMC. A separate eMMC installer is
provided for people who deliberately choose that destructive operation; it is
never launched by the USB procedure.

## Hardware and software status

These are implementation notes, not a claim that each component has been
physically tested on NURAOS.

| Area | Current state |
|---|---|
| Display, keyboard, touchpad, Wi-Fi | Device-specific configuration is present; end-to-end operation on a booted NURAOS system is not confirmed here. |
| Audio | Userspace and OpenRC integration are present; capture, jack switching and full routing remain unverified. |
| GPU | The stock ChromeOS kernel exposes the Mali KBase interface, not a DRM render node. Mesa/Panfrost acceleration is therefore not available on this path. The vendor compatibility path is experimental and untested on this Alpine/musl rootfs. |
| Desktop | XFCE and Minimal use X11/software rendering and are the plausible options on the current kernel; even those have not been validated by a physical boot test. KDE Plasma and GNOME need a render node and may install without being able to start. |
| Video decoding | Not established; do not assume hardware decode is available. |
| Suspend/resume | Disabled pending safe device testing. |
| Touchscreen | The CM1406 model targeted here has no touchscreen. |

For the detailed evidence and the remaining hardware checks, see
[`docs/HARDWARE-AUDIT.md`](docs/HARDWARE-AUDIT.md),
[`docs/GRAPHICS.md`](docs/GRAPHICS.md),
[`docs/SESSIONS.md`](docs/SESSIONS.md), and
[`rootfs/usr/share/tarkin/hardware.json`](rootfs/usr/share/tarkin/hardware.json).

## Requirements

- ASUS Chromebook CM1406 (Google Tarkin / MT8189).
- ChromeOS **Developer Mode** enabled.
- USB drive of at least **8 GB**; everything on the selected drive will be erased.
- Internet access from ChromeOS for the Alpine rootfs and package downloads.
- A terminal with `sudo`: use **VT2**, not the crosh browser terminal.

Use a device you own. A managed Chromebook may prevent Developer Mode. The
installer refuses the internal disk and does not guess which disk you meant.

## Install to USB — one installer command

First obtain and extract the project files on the Chromebook (ChromeOS often
has no `git`; downloading the source ZIP in Chrome is fine). Open VT2 with
`Ctrl+Alt+Refresh`, log in as `chronos`, change to the extracted project folder,
plug in the USB drive, then run this **single installation command**:

```sh
sudo bash bootstrap.sh
```

`bootstrap.sh` fetches the pinned NURAOS revision (`852f3e2`), verifies the
archive layout and required installer files, then starts the installer as root.
The installer handles the remaining preparation itself; you do not need to run
the preflight, kernel extraction, rootfs staging or image-writing scripts by
hand.

The installer is interactive. It shows the disks it can safely use, asks which
desktop to install, collects account and network details, displays the selected
target, and requires you to confirm that exact USB device before writing. Do not
continue unless the displayed device is the USB drive you intend to erase.

If you already have a checkout and want to run that exact checkout rather than
the pinned bootstrap archive, use:

```sh
sudo bash install.sh
```

Read-only checks are available before installation:

```sh
sudo bash install.sh --select-only
sudo bash scripts/preflight-tarkin.sh
```

To show installer options or perform a no-write dry run:

```sh
sudo bash install.sh --help
sudo bash install.sh --dry-run
```

The bootstrap revision can also be supplied explicitly with
`sudo bash bootstrap.sh --revision <commit>`. The installer supports resuming an
interrupted run; rerun the same install command and follow its prompt.

## Desktop choices

The installer offers KDE Plasma, GNOME, XFCE and Minimal. Packages are not
silently substituted: it explains when a selected session cannot render on the
current kernel. With no DRM render node, KDE Plasma and GNOME are not expected to
start. XFCE or Minimal are the software-rendered choices, but their operation
still needs confirmation on a physical CM1406.

After the USB system boots, `tarkin-desktop --status` reports the configured
session. The available session-switching commands are documented in
[`docs/SESSIONS.md`](docs/SESSIONS.md).

## Booting and returning to ChromeOS

Leave the USB drive connected, reboot, then use `Ctrl+U` at the ChromeOS
Developer Mode screen (or select **Boot from external disk**, if shown). A
successful boot on physical hardware has not yet been demonstrated by this
project.

To return to ChromeOS, remove the USB drive and boot with `Ctrl+D`. If USB boot
is not offered, use the read-only checks and repair guidance in
[`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md) and
[`docs/BOOT.md`](docs/BOOT.md).

## Updates and diagnostics

On the installed USB system:

```sh
sudo tarkin-update --check   # inspect available updates
sudo tarkin-doctor           # summarize detected subsystems and their status
sudo tarkin-diag             # collect a diagnostic report
sudo tarkin-gpu-check        # inspect KBase, render-node and userspace status
```

Review diagnostic reports before sharing them. Do not publish Wi-Fi credentials,
serial numbers, HWIDs, partition identifiers or other personal device data.

## Troubleshooting

| Symptom | Next step |
|---|---|
| The installer lists no USB drive | Reconnect the drive, wait a few seconds, and try another port. Do not select the internal disk. |
| The installer reports a busy drive | Close file-manager windows, safely eject the USB drive, reconnect it, then rerun the same command. |
| Installation stops during a download | Check ChromeOS networking and rerun; the installer records progress and can resume. |
| `Ctrl+U` does not start the USB system | Boot ChromeOS and check the boot flags with `crossystem`; use the documented repair procedure if required. |
| The screen remains black after attempting USB boot | Power off, remove the drive, return to ChromeOS, then run `sudo bash scripts/check-usb.sh --full` from the project files. |
| The desktop does not start | Use the console and read [`docs/SESSIONS.md`](docs/SESSIONS.md); do not infer GPU acceleration from installed packages. |

The longer install guide is [`docs/INSTALL.md`](docs/INSTALL.md); the
Chromebook-only procedure is [`docs/INSTALLATION-SANS-PC.md`](docs/INSTALLATION-SANS-PC.md).
The ChromeOS boot-partition format is described in [`docs/PHASE11-VBOOT.md`](docs/PHASE11-VBOOT.md).
Recovery and subsystem-specific procedures are in the `docs/` directory.

## Credits and license

NURAOS uses postmarketOS and Alpine Linux components and includes board and
kernel work specific to Google Tarkin / MT8189. Reference code and third-party
materials are documented alongside their provenance; see `vendor/` and the
relevant notices before redistributing those materials. The project license is
in [`LICENSE`](LICENSE).
