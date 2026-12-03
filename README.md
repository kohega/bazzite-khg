# Bazzite - KHG's ver.

## Purpose

My own custom [bootc](https://github.com/bootc-dev/bootc) image based on [Bazzite](https://github.com/ublue-os/bazzite/) (`bazzite:stable`). It started as a personal image for my HTPC, running the desktop variant. It now runs on all my PCs except the Steam Deck.

## System changes

- Mount points `/data`, `/videos`, `/games` and `/freebox`
- Services enabled: Podman socket, Syncthing, ZeroTier, LACT, Samba, TuneD and automatic updates (uupd)
- Wake-on-LAN on `enp*s0` network interfaces
- udev rules for the Nintendo Switch in RCM mode and for Xbox controller LEDs
- EDID file for a virtual display for Sunshine, dumped from my TV, up to 4K120 HDR10+/DV:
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
| `gamingctl start\|stop\|toggle` | Switch to my TV couch gaming mode and back: `start` also switches the TCL TV to HDMI 1 over ADB once it is on, `stop` also restores the desktop audio output and closes Big Picture. Private log in `~/.local/state/gamingctl/gamingctl.log` |
| `hdr-on <command>` | Wrapper with Proton Wayland and HDR enabled |
| `boot-windows` | Reboot once into Windows |
| `pwrate` | Change the PipeWire sample rate |
| `padctl-update` | Build and install [padctl](https://github.com/BANANASJIM/padctl) for the controller |

The **Retour bureau** application runs `gamingctl stop`: add it to Steam as a non-Steam game to leave TV mode with the controller.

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
| scrcpy | Control an Android device from the PC |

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
| virt-manager | Virtual machines (KVM/QEMU) |
| gh | GitHub command line |
| ydotool | Keyboard and mouse automation |
| Gaze | Face authentication, an alternative to Windows Hello |

## ujust recipes

Run them with `ujust <recipe>`.

| Recipe | Action |
|---|---|
| `restore-khg` | Restore the main PC (dotfiles, services, firewall, setup recipes) |
| `install-system-flatpaks` | Install the [Flatpak list](system_files/usr/share/kohega/flatpaks) |
| `install-appimages` | Install the [AppImage list](system_files/usr/share/kohega/appimages) through Gear Lever |
| `virtual-display` | Add a virtual display from the EDID file |
| `enable-amdgpu-oc` | Enable AMD GPU overclocking |
| `install-spotx` | Patch the Spotify Flatpak with SpotX |
| `install-discord-rpc` | Install the Discord Flatpak RPC bridge |
| `dofus-manager` | Install or update the Dofus Manager in your home folder (`--help` for options, `--uninstall` to remove); `config`, `fps`, `audio`, `profile` and `reload` are passed to the installed `dofus` command |
| `fix-bt` | Restart the Bluetooth driver and service |
| `fix-webcam` | Restart the webcam driver |
| `clean` | Remove unused container images and Flatpaks, clear rpm-ostree temporary files and cached metadata, empty `~/.cache`, trim system logs and drop the RAM cache |

## Samba

`/data`, `/videos` and `/games` are shared with administrators (the `wheel` group). Set a Samba password once with `sudo smbpasswd -a $USER`. `ujust setup-fstab` gives the shared folders the SELinux label Samba needs.
