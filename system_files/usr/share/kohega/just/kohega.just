
install-system-flatpaks:
    #!/usr/bin/bash
    set -euo pipefail
    FLATPAK_LIST="$(tr '\n' ' ' < /usr/share/kohega/flatpaks)"
    flatpak --system -y install ${FLATPAK_LIST}

install-appimages:
    #!/usr/bin/env bash
    set -euo pipefail

    APP_DIR="$HOME/Applications"
    DOWNLOAD_DIR="${XDG_DOWNLOAD_DIR:-${HOME}/Downloads}"
    [ ! -d "$DOWNLOAD_DIR" ] && DOWNLOAD_DIR="$HOME"

    # Install Gear Lever if not installed
    flatpak list | grep -q "it.mijorus.gearlever" || flatpak --user -y install it.mijorus.gearlever

    gearlever() { flatpak run it.mijorus.gearlever "$@" < /dev/null; }
    list_appimages() { find "$APP_DIR" -maxdepth 1 -iname '*.appimage' 2> /dev/null | sort; }

    # The first column is the file name Gear Lever gives the app in ~/Applications
    while IFS=, read -r name url <&3 || [[ -n "${name:-}" ]]; do
        [[ -z "$name" || -z "$url" ]] && continue
        echo "Processing $name..."
        app_path="$APP_DIR/${name}.appimage"

        repo=""
        pattern=""
        if [[ "$url" =~ github\.com/([^/]+/[^/]+)/releases/download/[^/]+/([^/]+)$ ]]; then
            repo="${BASH_REMATCH[1]}"
            pattern="${BASH_REMATCH[2]}"
        fi

        if [[ -f "$app_path" ]]; then
            echo "$name already installed"
        else
            download_url="$url"
            # Resolve wildcard URL: latest stable release holding a matching file
            if [[ -n "$repo" && "$url" == *"*"* ]]; then
                regex="^$(sed 's/\./\\./g; s/\*/.*/g' <<< "$pattern")\$"
                download_url=$(curl -fsSL -H "User-Agent: appimage-installer" "https://api.github.com/repos/$repo/releases" |
                    jq -r --arg re "$regex" 'first(.[] | select((.draft or .prerelease) | not) | .assets[] | select(.name | test($re)) | .browser_download_url) // empty') || download_url=""
                if [[ -z "$download_url" ]]; then
                    echo "No matching release found for $name"
                    continue
                fi
            fi

            appimage="$DOWNLOAD_DIR/${name}.AppImage"
            before=$(list_appimages)
            if aria2c --dir="$DOWNLOAD_DIR" --out="${name}.AppImage" --allow-overwrite=true --max-tries=3 --connect-timeout=30 "$download_url" < /dev/null &&
                chmod +x "$appimage" &&
                gearlever --integrate "$appimage" -y; then
                echo "$name integrated successfully."
                new_path=$(comm -13 <(echo "$before") <(list_appimages) | sed -n '1p')
                if [[ -n "$new_path" && "$new_path" != "$app_path" ]]; then
                    echo "WARNING: $name was saved as $(basename "$new_path"), update the list"
                    app_path="$new_path"
                fi
            else
                echo "Failed to install $name"
            fi
            rm -f "$appimage"
        fi

        [[ -f "$app_path" ]] || continue

        if [[ -n "$repo" ]]; then
            source_options=(GithubUpdater "repo=$repo" "repo_filename=$pattern" allow_prereleases=false)
        else
            source_options=(StaticFileUpdater "url=$url")
        fi
        if gearlever --set-update-source "$app_path" --manager "${source_options[@]}"; then
            echo "Update source configured for $name."
        else
            echo "Failed to set the update source for $name"
        fi
    done 3< /usr/share/kohega/appimages

    echo "AppImages installation and update source configuration complete."
    echo "Restart Gear Lever GUI to see the changes."

# Restart Bluetooth to fix issues
fix-bt:
    #!/usr/bin/env bash
    set -euo pipefail
    trap '[[ $BASH_COMMAND != echo* ]] && echo "+ $BASH_COMMAND"' DEBUG

    echo "Fixing Bluetooth..."
    sudo rfkill unblock all
    # Unlike rmmod, succeeds when the module is not loaded
    sudo modprobe -r btusb
    sudo modprobe btusb
    sudo systemctl restart bluetooth
    echo "Bluetooth fix complete."

# Restart Webcam to fix issues
fix-webcam:
    #!/usr/bin/env bash
    set -euo pipefail
    trap '[[ $BASH_COMMAND != echo* ]] && echo "+ $BASH_COMMAND"' DEBUG

    echo "Fixing Webcam..."
    sudo modprobe -r uvcvideo
    sudo modprobe uvcvideo
    echo "Webcam fix complete."

# Clean up old packages, container images, caches and logs
clean:
    #!/usr/bin/env bash
    # Pas de -e : une commande en échec ne doit pas bloquer les suivantes
    set -uo pipefail

    echo "Cleaning up system..."
    for engine in docker podman; do
        command -v "$engine" > /dev/null || continue
        "$engine" image prune -af
        sudo "$engine" image prune -af
    done
    flatpak uninstall --unused -y
    rpm-ostree cleanup -bm
    if command -v nix-collect-garbage > /dev/null; then
        nix-collect-garbage -d
        sudo -i nix-collect-garbage -d
    fi

    echo "Cleaning user cache..."
    if [[ -d "$HOME/.cache" ]]; then
        find "$HOME/.cache/" -xdev -mindepth 1 -delete 2> /dev/null || true
    fi

    echo "Cleaning system logs older than 2 weeks..."
    sudo journalctl --vacuum-time=2weeks

    echo "Dropping RAM cache..."
    sync
    echo 3 | sudo tee /proc/sys/vm/drop_caches > /dev/null

# Set kernel arguments: add the missing ones, replace the value of a key set to another value
[private]
kohega-kargs +args:
    #!/usr/bin/env bash
    set -euo pipefail

    current=" $(rpm-ostree kargs) "
    changes=()
    for arg in {{ args }}; do
      [[ "$current" == *" $arg "* ]] && continue
      if [[ "$current" == *" ${arg%%=*}="* ]]; then
        changes+=("--replace=$arg")
      else
        changes+=("--append=$arg")
      fi
    done

    if (( ${#changes[@]} )); then
      echo "Updating rpm-ostree kernel arguments: ${changes[*]}"
      sudo rpm-ostree kargs "${changes[@]}"
    else
      echo "Already enabled"
    fi

# Enable AMD GPU overclocking capability. This can then be changed in for example LACT.
enable-amdgpu-oc: (kohega-kargs "amdgpu.ppfeaturemask=0xFFF7FFFF")

# Add a Virtual Display from a EDID file. The image keeps Bazzite's initramfs: this PC rebuilds
# its own at every update to add the EDID (kohega-edid.conf), so ujust update uses rpm-ostree.
# Undo: sudo rpm-ostree initramfs --disable, then delete the two kernel arguments
virtual-display: (kohega-kargs "drm.edid_firmware=HDMI-A-1:edid/dummy-new-2026-latest.bin" "video=HDMI-A-1:e")
    #!/usr/bin/env bash
    set -euo pipefail

    # The first deployment is the one the next boot starts
    if [[ "$(rpm-ostree status --json | jq '.deployments[0]["regenerate-initramfs"]')" == true ]]; then
      echo "This PC already rebuilds its initramfs"
    else
      echo "Rebuilding the initramfs on this PC, with the EDID"
      sudo rpm-ostree initramfs --enable
    fi
    echo "Reboot to use the virtual display"

# Add drives
setup-fstab:
    #!/usr/bin/env bash
    set -euo pipefail

    sudo cp /etc/fstab /etc/fstab.bak
    add_entry() {
        local key="$1"; shift
        if grep -qF -- "$key" /etc/fstab; then
            echo "Déjà présent : $key"
        else
            printf '%s\n' "$@" | sudo tee -a /etc/fstab > /dev/null
            echo "Ajouté : $key"
        fi
    }

    add_entry "92a4365b-522a-4375-a054-3d8f1e85f8d9" \
        "" \
        "#DATA" \
        "UUID=92a4365b-522a-4375-a054-3d8f1e85f8d9   /data       btrfs   rw,nofail,noatime,lazytime,commit=120,compress-force=zstd:2,ssd,exec,space_cache=v2   0 0"

    add_entry "e2231536-a24b-428e-9f8c-ea456d43cb88" \
        "" \
        "#VIDEOS" \
        "UUID=e2231536-a24b-428e-9f8c-ea456d43cb88   /videos     xfs   defaults,noatime,nofail   0 0"

    add_entry "192.168.6.254" \
        "" \
        "#FREEBOX" \
        '//192.168.6.254/Disque\040dur/  /freebox cifs _netdev,nofail,noauto,rw,iocharset=utf8,uid=kohega,credentials=/home/kohega/.config/.freeboxcredentials,file_mode=0660,dir_mode=0775 0 0'

    for d in /data /videos /freebox; do
        [ -d "$d" ] || echo "ATTENTION : le point de montage $d n'existe pas"
    done

    # Les identifiants Freebox ne doivent être lisibles que par leur propriétaire
    creds="$HOME/.config/.freeboxcredentials"
    if [ -f "$creds" ]; then
        chmod 600 "$creds"
    else
        echo "ATTENTION : $creds n'existe pas, /freebox ne pourra pas être monté"
    fi

    sudo systemctl daemon-reload
    # Un disque déjà monté le serait une seconde fois, par-dessus le premier
    mountpoint -q /data || sudo mount /data || echo "Montage de /data impossible"
    mountpoint -q /videos || sudo mount /videos || echo "Montage de /videos impossible"

    # Samba est confiné par SELinux : les dossiers partagés doivent porter l'étiquette samba_share_t
    share_context='/(data|videos|games)(/.*)?'
    sudo semanage fcontext -a -t samba_share_t "$share_context" 2> /dev/null ||
        sudo semanage fcontext -m -t samba_share_t "$share_context"
    for d in /data /videos /games; do
        # Un dossier non monté fait partie de l'image, en lecture seule
        if mountpoint -q "$d"; then
            sudo restorecon -R "$d"
        fi
    done
    echo "Fstab à jour."

install-spotx:
    #!/usr/bin/env bash
    set -euo pipefail

    flatpak run com.spotify.Client &
    sleep 5
    flatpak kill com.spotify.Client || true
    bash <(curl -fsSL https://spotx-official.github.io/run.sh)

install-discord-rpc:
    rm -rf /tmp/discord-rpc
    git clone https://github.com/Arcitec/discord-flatpak-rpc-bridge.git /tmp/discord-rpc
    cd /tmp/discord-rpc && chmod +x install.sh && ./install.sh

[positional-arguments]
dofus-manager *args:
    /usr/bin/dofus-manager "$@"

setup-sudoers:
    #!/usr/bin/env bash
    set -euo pipefail

    echo "$USER ALL=(ALL) NOPASSWD: /usr/sbin/shutdown, /usr/sbin/reboot, /usr/bin/systemctl suspend" | sudo tee /etc/sudoers.d/"$USER" >/dev/null

    sudo chmod 440 /etc/sudoers.d/"$USER"
    sudo visudo -cf /etc/sudoers.d/"$USER"

# Configure SSH port privately
setup-ssh:
    #!/usr/bin/env bash
    set -euo pipefail

    SSH_PORT=$(cat "$HOME/.config/kohega/ssh-port")

    [[ "$SSH_PORT" =~ ^[0-9]+$ ]] || { echo "Invalid SSH port"; exit 1; }

    sudo semanage port -a -t ssh_port_t -p tcp "$SSH_PORT" 2>/dev/null || \
        sudo semanage port -m -t ssh_port_t -p tcp "$SSH_PORT"

    CONFIG=/etc/ssh/sshd_config
    DROPIN=/etc/ssh/sshd_config.d/30-custom-port.conf
    BACKUP=$(mktemp -d)
    sudo cp -a "$CONFIG" "$BACKUP/sshd_config"
    if sudo test -f "$DROPIN"; then sudo cp -a "$DROPIN" "$BACKUP/dropin"; fi

    # Les lignes Port actives s'ajouteraient à celle du drop-in
    sudo sed -i -E 's/^[[:space:]]*Port[[:space:]]/#&/' "$CONFIG"
    echo "Port $SSH_PORT" | sudo tee "$DROPIN" > /dev/null

    if ! sudo sshd -t; then
        echo "Invalid SSH configuration, restoring the previous one"
        sudo cp -a "$BACKUP/sshd_config" "$CONFIG"
        if sudo test -f "$BACKUP/dropin"; then
            sudo cp -a "$BACKUP/dropin" "$DROPIN"
        else
            sudo rm -f "$DROPIN"
        fi
        sudo rm -rf "$BACKUP"
        exit 1
    fi
    sudo rm -rf "$BACKUP"

    sudo firewall-cmd --permanent --add-port="$SSH_PORT/tcp"
    sudo firewall-cmd --reload
    sudo systemctl restart sshd

# Restore main PC
restore-khg: install-system-flatpaks
    #!/usr/bin/env bash
    set -euo pipefail
    command -v chezmoi >/dev/null || brew install chezmoi
    command -v scrcpy >/dev/null || brew install scrcpy
    gh auth status > /dev/null 2>&1 || gh auth login

    chezmoi init --apply kohega/dotfiles

    sudo loginctl enable-linger kohega
    sudo setsebool -P container_use_dri_devices 1
    sudo timedatectl set-local-rtc '0'
    sudo systemctl disable NetworkManager-wait-online.service
    systemctl disable --now --user ntfs-nag.service
    sudo systemctl enable --now lactd smb
    systemctl --user enable --now ydotoold.service
    systemctl mask --now --user ntfs-nag.service


    echo "" | sudo tee /etc/systemd/zram-generator.conf
    # ~/.steam/steam n'existe qu'après la première ouverture de Steam
    if [[ -d ~/.steam/steam ]]; then
        for line in "unShaderBackgroundProcessingThreads 10" "@nClientDownloadEnableHTTP2PlatformLinux 0"; do
            grep -qxF -- "$line" ~/.steam/steam/steam_dev.cfg 2> /dev/null || echo "$line" >> ~/.steam/steam/steam_dev.cfg
        done
    else
        echo "ATTENTION : steam_dev.cfg non écrit, ouvrir Steam une fois puis relancer cette recette"
    fi

    interface=$(LC_ALL=C nmcli -t -f DEVICE,TYPE,STATE device | awk -F: '$2 == "ethernet" && $3 ~ /^connected/ { print $1; exit }')
    if [[ -n "$interface" ]]; then
        sudo firewall-cmd --change-interface="$interface" --zone=home --permanent
    else
        echo "No connected Ethernet interface, firewall zone not assigned"
    fi
    sudo firewall-cmd --set-default-zone=home
    sudo firewall-cmd --permanent --add-port={47984,47989,47990,48010}/tcp --add-port={47998,47999,48000,48002,48010}/udp
    sudo firewall-cmd --permanent --add-service={ssh,samba,samba-client,syncthing,syncthing-gui,syncthing-relay,zerotier,spotify-sync,steam-lan-transfer,steam-streaming}
    sudo firewall-cmd --reload

    # Après le choix de la zone par défaut ; sshd ne démarre qu'avec le bon port
    just setup-ssh
    sudo systemctl enable sshd

    prism="$HOME/.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher"
    mkdir -p "${prism%/*}"
    # Un vrai dossier contient les mondes : le mettre de côté, ne jamais le supprimer
    if [[ -d "$prism" && ! -L "$prism" ]]; then
        mv -v "$prism" "$prism.bak-$(date +%Y%m%d-%H%M%S)"
    fi
    ln -sfn "$HOME/.local/share/PrismLauncher" "$prism"

    just install-discord-rpc
    just install-spotx
    just setup-fstab
    just setup-sudoers

    sudo systemctl daemon-reload
    sudo udevadm control --reload-rules && sudo udevadm trigger
    sudo fc-cache -fv
