# Bazzite - KHG's ver.

## Purpose

My own custom [bootc](https://github.com/bootc-dev/bootc) image based on [Bazzite](https://github.com/ublue-os/bazzite/) (`bazzite:stable`). It started as a personal image for my HTPC, running the desktop variant because I use [flex-launcher](https://github.com/complexlogic/flex-launcher) as a home launcher. It now runs on all my PCs except the Steam Deck.

## System changes

- Mount points `/data`, `/videos` and `/games`
- Services enabled: Podman socket, Syncthing, ZeroTier, LACT, Samba, TuneD and automatic updates (uupd)
- Wake-on-LAN on `enp*s0` network interfaces
- udev rules for the Nintendo Switch in RCM mode and for Xbox controller LEDs
- Bazzite's default Flatpak install list is removed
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

The screen profile scripts need [screenprofiler](https://github.com/kohega/screenprofilerswap) in `~/.local/bin`, and are tailored to my hardware.

| Command | Action |
|---|---|
| `screenprofilerswap` | Load the screen profile matching the last Sunshine resolution and set the MangoHud FPS limit |
| `screenprofilertv` | Switch to the TV profile and HDMI audio, then open Steam Big Picture |
| `screenprofilerback` | Restore the native profile and FPS limit |
| `gamingctl start\|stop` | Start or stop TV gaming mode |
| `hdr-on <command>` | Run a command with Proton Wayland and HDR enabled |
| `boot-windows` | Reboot once into Windows |
| `pwrate` | Change the PipeWire sample rate |
| `padctl-update` | Build and install [padctl](https://github.com/BANANASJIM/padctl) for the controller |

## Look and feel

- [Monochrome KDE theme](https://gitlab.com/pwyde/monochrome-kde) (Plasma, Kvantum, window decorations and colors)
- Kuro OLED look-and-feel
- KWin scripts and a thermal monitor widget
- Wallpapers

## Installed on top of Bazzite

The package list is in [install_packages.sh](build_files/install_packages.sh).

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
| Flex Launcher | 10-foot home screen for the HTPC |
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

Eddie and OmniRCM are downloaded from their latest release at build time.

## ujust recipes

Run them with `ujust <recipe>`.

| Recipe | Action |
|---|---|
| `restore-khg` | Restore the main PC (dotfiles, services, firewall and the setup recipes below) |
| `install-system-flatpaks` | Install the [Flatpak list](system_files/usr/share/kohega/flatpaks) |
| `install-appimages` | Install the [AppImage list](system_files/usr/share/kohega/appimages) through Gear Lever |
| `setup-fstab` | Add the data, video and network drives |
| `setup-ssh` | Set the SSH port |
| `setup-sudoers` | Allow selected commands without a password |
| `virtual-display` | Add a virtual display from the EDID file |
| `enable-amdgpu-oc` | Enable AMD GPU overclocking |
| `install-spotx` | Patch the Spotify Flatpak with SpotX |
| `install-discord-rpc` | Install the Discord Flatpak RPC bridge |
| `fix-bt` | Restart Bluetooth |
| `fix-webcam` | Restart the webcam driver |
| `clean` | Remove unused images, Flatpaks and old deployments, empty `~/.cache`, trim system logs and drop the RAM cache |

## Samba

`/data`, `/videos` and `/games` are shared with the `kohega` user only. Set its password once with `sudo smbpasswd -a kohega`.
