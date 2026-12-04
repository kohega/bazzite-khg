#!/bin/bash

set ${SET_X:+-x} -eou pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

function echo_group() {
    local WHAT
    WHAT="$(
        basename "$1" .sh |
            tr "-" " " |
            tr "_" " "
    )"
    echo "::group:: == ${WHAT^^} =="
    "$1"
    echo "::endgroup::"
}

log() {
  echo "== $* =="
}

log "Starting building"
### Create root directory for hdd mount points 
mkdir /data /videos /games /freebox

log "Remove /opt directory"
rm /opt
mkdir -p /opt /var/opt

log "Installing apps"
echo_group /ctx/install_packages.sh

log "Checking the libraries of bundled programs"
for program in /usr/bin/{spectacleb,spectacler,OmniRCM} /usr/lib64/ladspa/librnnoise_ladspa.so; do
    [ -f "$program" ] || { echo "Missing program: $program" >&2; exit 1; }
    # ldd fails on a static binary, which needs no library: only "not found" is an error
    libraries="$(ldd "$program" 2>&1 || true)"
    if grep 'not found' <<< "$libraries"; then
        echo "Missing library for $program" >&2
        exit 1
    fi
done

#log "Allow Samba on home dirs"
#setsebool -P samba_enable_home_dirs=1

#log "Enable loading kernel modules"
#setsebool -P domain_kernel_load_modules on

log "Remove Fedora's Firefox config"
rm -f /usr/lib64/firefox/browser/defaults/preferences/firefox-redhat-default-prefs.js

log "Enabling system services"
systemctl enable podman.socket zerotier-one.service lactd.service smb.service tuned-ppd.service tuned.service uupd.timer
systemctl --global enable syncthing.service playtime-sync.timer firefox-langpack-cleanup.service

log "Adding personal just recipes"
echo "import \"/usr/share/kohega/just/kohega.just\"" >> /usr/share/ublue-os/justfile

log "Rebuild initramfs"
echo_group /ctx/build-initramfs.sh

log "Post build cleanup"
echo_group /ctx/cleanup.sh

log "Build complete"
