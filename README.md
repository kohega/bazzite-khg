# Bazzite - KHG's ver.

## Purpose

My own custom [bootc](https://github.com/bootc-dev/bootc) image based on [Bazzite](https://github.com/ublue-os/bazzite/) (`bazzite:stable`). It started as a personal image for my HTPC, running the desktop variant. It now runs on all my PCs except the Steam Deck.

### Pinned image

The `pinned` tag is the same image built on an older Bazzite release, for a machine hit by a regression in a newer one. It is only built by hand: run the workflow with a `base_tag` such as `stable-45.20261105` (kernel 7.2.15, before the kernel 7.3 AMD bug that clamps the iGPU to 600 MHz after resume). The weekly build and pushes to `main` keep building `latest` on `bazzite:stable`.

```
gh workflow run build.yml --repo kohega/bazzite-khg -f base_tag=stable-45.20261105
rpm-ostree rebase ostree-unverified-registry:ghcr.io/kohega/bazzite-khg:pinned   # back: ...:latest
```

### Image layers

After the build, [chunkah](https://github.com/coreos/chunkah) splits the image into layers by content (one per package or group of packages), like Bazzite does. An update then downloads only the layers whose content changed, not the whole build. The build pushes chunkah's output as is with skopeo, so an unchanged layer keeps its digest. For that, `build_files/reset-mtimes.sh` sets the time of every file the build changed to 1970. The `Update size` step of the build prints how much a PC on the published image will download.

## System changes

- Mount points `/data`, `/videos`, `/games` and `/freebox`
- Services enabled: Podman socket, Syncthing, ZeroTier, LACT, Samba, TuneD and automatic updates (uupd)
- Wake-on-LAN on `enp*s0` network interfaces
- Caps Lock types the Shift character of every AZERTY key, like on Windows (digits, `%`, `?`…), without holding Shift, so Shift+wheel and Shift+click stay off (XKB option `khg:capslock_shiftlevel` in `/usr/share/xkeyboard-config.d/khg`, KDE default `kxkbrc`)
- udev rules for the Nintendo Switch in RCM mode and for Xbox controller LEDs
- EDID file for a virtual display, dumped from my TV, up to 4K120 HDR10+/DV. Unused for now, as punktfunk makes its own virtual display; `ujust virtual-display` puts it in the PC's own initramfs:
    - 1280x720@120
    - 1280x800@60/120
    - 1920x1080@60/120/240
    - 1920x1200@60/90/120
    - 2340x1600@60 (iPad 10th)
    - 2442x1290@120 (iPhone 14 Pro Max, safe area)
    - 2560x1440@120
    - 2560x1600@120
    - 2800x1800@120
    - 3840x2160@120

## Scripts

The screen profile scripts in [`system_files/usr/bin`](system_files/usr/bin) are tailored to my hardware. The image ships `screenprofilercmd`, a modified version of [screenprofiler](https://github.com/Kakiharu/screenprofiler) (GPL-3.0); profiles are stored in `~/.local/programs/screenprofiler`.

| Command | Action |
|---|---|
| `screenprofilercmd check <name>` | Check whether the screens match a profile; `load` checks the result and retries what did not apply |
| `screenprofilerswap` | Load the screen profile matching the last Sunshine resolution, with HDR following the Moonlight client, and set the MangoHud FPS limit |
| `screenprofilertv` | Switch to the TV profile, open Steam Big Picture, then switch to the HDMI audio |
| `screenprofilerback` | Restore the native profile and FPS limit |
| `gamingctl start\|stop\|toggle` | Switch to my TV couch gaming mode and back: `start` also turns the TCL TV on over Wi-Fi, even from standby, and switches it to HDMI 1 ([TV settings](#tv-settings)), `stop` also restores the desktop audio output and closes Big Picture. Private log in `~/.local/state/gamingctl/gamingctl.log` |
| `hdr-on <command>` | Wrapper with Proton Wayland and HDR enabled |
| `boot-windows` | Reboot once into Windows |
| `pwrate` | Change the PipeWire sample rate |
| `padctl-update` | Build and install [padctl](https://github.com/BANANASJIM/padctl) for the controller |
| `playtime-sync [--dry-run]` | Merge the [Decky PlayTime](https://github.com/0u73r-h34v3n/SDH-PlayTime) sessions of my devices through Syncthing |

The **Retour bureau** application runs `gamingctl stop`: add it to Steam as a non-Steam game to leave TV mode with the controller.

### TV settings

`gamingctl start` wakes the TV with Wake-on-LAN, then sends it commands over ADB. In standby only its Wi-Fi listens (its USB Ethernet adapter is off), so the TV needs:

- ADB debugging, accepted once for this PC
- Wi-Fi connected, with a DHCP reservation for the address in `/usr/libexec/screenprofiler/tv.sh`
- Wi-Fi kept on next to Ethernet: `adb shell settings put global wifi_always_requested 1`
- the "Optimisée" energy mode (`moderate_energy_use`): "Faible" turns network wake off. If the TV hides that menu: `adb shell content call --uri content://com.android.tv.settings.device.eco.energymodes --method setEnergyMode --arg moderate_energy_use`

Without them, `gamingctl start` still works: turn the TV on with the remote within 30 seconds.

### PlayTime sync

The PlayTime data folder `~/homebrew/data/SDH-PlayTime` is shared by Syncthing. Each device exports a copy of its database to `sync/<steam id>/<device>.db` in that folder. Each device writes only its own file, so Syncthing never sees a conflict. The device then imports the sessions of the other devices that it does not have yet. When two sessions of the same game overlap by more than a minute, the game was streamed and counted on both devices: every device keeps the longer one and deletes the other. Manual corrections are copied as they are. If the total of a game does not match the sum of its sessions, as in an old database or a time copied from an old shortcut, the difference becomes a `playtime-sync` correction that is copied too, so every device shows the same times. A session deleted by hand is not deleted on the other devices: they send it back. Game associations (parent/child) are merged as groups: in the Steam library, PlayTime only shows a group's total on its parent, so each device makes its own shortcut (read from `shortcuts.vdf`) the parent of the group. A shortcut of the device also joins the other non-Steam app IDs with exactly the same name and some play time: every reinstall or device creates a new app ID for the same game. File checksums (PlayTime's *Files checksum* option) are merged too, as each device only computes the checksums of its own shortcuts. Removing an association or a checksum is not copied. The local database is backed up to `~/.local/state/playtime-sync/backups` before each import.

The live databases must stay out of Syncthing, or a copy would overwrite the sessions of the device receiving it. The script adds them to the folder's `.stignore`, which Syncthing does not share: every device sharing the folder needs these lines, so run the script there too or add the lines by hand. A device that imports sessions needs the folder in Send & Receive mode.

The `playtime-sync.timer` user timer runs it every 15 minutes. On a device without this image, such as the Steam Deck, copy `/usr/bin/playtime-sync` there and run `python3 playtime-sync install`.

Tests of the merge rules: `python3 -m unittest discover tests` from the repo root.

A non-Steam game has a different app ID on every device: shortcuts with the same name are grouped automatically, and differently named ones can be linked with PlayTime's game association. The *Files checksum* option also groups them in the statistics, but the Steam library then shows the total on one device only (the smallest app ID of the group).

## Theme
- [Monochrome KDE theme](https://gitlab.com/pwyde/monochrome-kde)

## Installed on top of Bazzite


### Productivity and utilities
| Application | Description |
|---|---|
| BleachBit | System cleaner that frees space and protects privacy |
| NAPS2 | Document scanning |
| Merkuro (with Akonadi and KDE PIM) | Calendar for KDE |
| Citrix Workspace | Access to virtual applications and desktops |
| Canon and Epson drivers | Canon IJ (cnijfilter2) and Epson ESC/P-R printer drivers |
| Microsoft core fonts | msttcore fonts |

### Internet and network
| Application | Description |
|---|---|
| Firefox | Web browser |
| Thunderbird | E-mail client |
| Discord | Voice and text chat |
| FileZilla | FTP, FTPS and SFTP client |
| qBittorrent | BitTorrent client |
| aria2 | Command-line downloader |
| Syncthing | File synchronization |
| ZeroTier | Virtual networks |
| Eddie | AirVPN client |

### Gaming, streaming and multimedia
| Application | Description |
|---|---|
| Heroic Games Launcher | Epic Games, GOG and Amazon games |
| Faugus Launcher | Launcher for Windows games with Proton |
| Sunshine (beta) | Game streaming host for Moonlight |
| LACT | GPU control: clocks, power limit and fan curves |
| Kodi (with inputstream.adaptive) | Media center |
| Haruna | Video player |
| Audacity | Audio editor |
| LSP plugins | Audio effect plugins (LV2) |
| OmniRCM | Nintendo Switch payload injector |
| scrcpy | Control an Android device from the PC (Homebrew, installed by `ujust restore-khg`) |

### KDE applications
| Application | Description |
|---|---|
| Konsole | Terminal |
| KCalc | Calculator |
| KRename | Batch file renaming |
| Okular | Document viewer |
| Gwenview | Image viewer |
| Kvantum | Qt theme engine |

### System and development
| Application | Description |
|---|---|
| gh | GitHub command line |
| ydotool | Keyboard and mouse automation |
| Gaze | Face authentication, an alternative to Windows Hello |
| PyQt6 | Qt 6 for Python apps, built on the system Qt (native style) |

## ujust recipes

Run them with `ujust <recipe>`.

| Recipe | Action |
|---|---|
| `restore-khg` | Restore the main PC (dotfiles, services, firewall, setup recipes) |
| `install-system-flatpaks` | Install the [Flatpak list](system_files/usr/share/kohega/flatpaks) |
| `install-appimages` | Install the [AppImage list](system_files/usr/share/kohega/appimages) through Gear Lever |
| `virtual-display` | Add a virtual display from the EDID file: sets the kernel arguments and has this PC rebuild its initramfs at every update, so `ujust update` uses rpm-ostree instead of bootc (`sudo rpm-ostree initramfs --disable` to stop) |
| `enable-amdgpu-oc` | Enable AMD GPU overclocking |
| `install-spotx` | Patch the Spotify Flatpak with SpotX |
| `install-discord-rpc` | Install the Discord Flatpak RPC bridge |
| `dofus-manager` | Set up the Dofus Manager for your user (`--help` for options, `--uninstall` to undo); the program itself is in the image; `config`, `fps`, `audio`, `profile` and `reload` are passed to the `dofus` command. Give the main account once with `--main-id`; account icons go in `~/.local/share/dofus-icons/<ACCOUNT_ID>.png` and their names in the `[accounts]` section of `dofus config edit` |
| `fix-bt` | Restart the Bluetooth driver and service |
| `fix-webcam` | Restart the webcam driver |
| `clean` | Remove unused container images and Flatpaks, clear rpm-ostree temporary files and cached metadata, empty `~/.cache`, trim system logs and drop the RAM cache |

Virtual machines are not in the image. Bazzite's own `ujust setup-virtualization` installs virt-manager and QEMU as Flatpaks.

## Samba

`/data`, `/videos` and `/games` are shared with administrators (the `wheel` group). Set a Samba password once with `sudo smbpasswd -a $USER`. `ujust setup-fstab` gives the shared folders the SELinux label Samba needs.
