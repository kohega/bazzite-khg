#!/usr/bin/bash

set ${SET_X:+-x} -eou pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

log() {
  echo "=== $* ==="
}

log "Installing RPM packages"
# /usr/local links to /var/usrlocal, which the Canon RPM needs to exist
mkdir -p /var/usrlocal
for rpm_file in /ctx/rpm/*.rpm; do
    if [ -f "$rpm_file" ]; then
        dnf5 install -y "$rpm_file"
    fi
done
# The Canon RPM has no digest, which dnf5 rejects. Its dependencies are in the base image
rpm -i --nodigest --nosignature /ctx/rpm/nodigest/cnijfilter2-5.40-1.x86_64.rpm

log "Installing Eddie (AirVPN)"
# No Fedora repository (https://airvpn.org/linux/eddie/): fetch the latest stable release
EDDIE_URL="$(curl -fsSL --retry 3 -o /dev/null -w '%{url_effective}' https://github.com/AirVPN/Eddie/releases/latest)"
EDDIE_VERSION="${EDDIE_URL##*/}"
EDDIE_RPM="eddie-ui_${EDDIE_VERSION}_linux_x64_fedora.rpm"
curl -fsSL --retry 3 -o "/tmp/${EDDIE_RPM}" \
    "https://eddie.website/repository/eddie/${EDDIE_VERSION}/${EDDIE_RPM}"
dnf5 install -y "/tmp/${EDDIE_RPM}"
rm -f "/tmp/${EDDIE_RPM}"

log "Moving Canon files out of /usr/local"
# cleanup.sh wipes /usr/local; tmpfiles.d/canon-usrlocal.conf links these back at boot
mkdir -p /usr/libexec/canon /usr/share/canon/usrlocal
mv /usr/local/bin/{cnijlgmon3,tocanonij,tocnpwg} /usr/libexec/canon/
mv /usr/local/share/{cmdtocanonij2,cnijlgmon3} /usr/share/canon/usrlocal/
for lang in de fr ja zh; do
    install -D -m 0644 "/usr/local/share/locale/$lang/LC_MESSAGES/cnijlgmon3.mo" \
        "/usr/share/canon/usrlocal/locale/$lang/LC_MESSAGES/cnijlgmon3.mo"
done

log "Enabling COPR and repos"
COPR_REPOS=(
    ilyaz/LACT
    zliced13/YACR
    faugus/faugus-launcher
    atim/heroic-games-launcher
    #lnvso/heroic-games-launcher
    pvermeer/sunshine
)
for repo in "${COPR_REPOS[@]}"; do
    dnf5 -y copr enable "$repo"
done

# YACR is only used for NAPS2 and for a newer BleachBit than Fedora ships
dnf5 -y config-manager setopt "copr:copr.fedorainfracloud.org:zliced13:YACR.includepkgs=naps2,bleachbit"

dnf5 -y install \
        https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm \
        https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm
dnf5 -y config-manager setopt "*rpmfusion*".priority=5 "*rpmfusion*".exclude="mesa-*" "*rpmfusion*".enabled=0

# ZeroTier repo, same trust settings as the official installer (https://install.zerotier.com),
# which itself does not recognise Bazzite
ZT_KEY=/etc/pki/rpm-gpg/RPM-GPG-KEY-zerotier
curl -fsSL -o "$ZT_KEY" 'https://raw.githubusercontent.com/zerotier/ZeroTierOne/main/doc/contact%40zerotier.com.gpg'
rpm --import "$ZT_KEY"
cat << 'EOT' | tee /etc/yum.repos.d/zerotier.repo
[zerotier]
name=ZeroTier, Inc. RPM Release Repository
baseurl=https://download.zerotier.com/redhat/fc/$releasever
enabled=1
gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-zerotier
# Take precedence over the zerotier-one build in RPM Fusion (priority 5)
priority=4
EOT

# Gaze (facial-auth)
rpm --import https://packages.gundulabs.com/keys/gundulabs-repo.asc
tee /etc/yum.repos.d/gundulabs.repo >/dev/null <<'EOF'
[gundulabs]
name=Gundu Labs
baseurl=https://packages.gundulabs.com/rpm/fedora/$releasever/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://packages.gundulabs.com/keys/gundulabs-repo.asc
EOF
# -y accepts the new repository keys
dnf5 makecache -y

log "Install layered applications"
LAYERED_PACKAGES=(
    aria2
    kcalc
    konsole
    krename
    haruna
    okular
    gwenview
    syncthing
    filezilla
    firefox
    firefox-langpacks
    thunderbird
    naps2
    lact
    heroic-games-launcher-bin
    faugus-launcher
    kodi
    kodi-inputstream-adaptive
    audacity
    bleachbit
    gh
    qbittorrent
    discord
    xorg-x11-font-utils
    nss-mdns
    merkuro
    kdepim-runtime
    kdepim-addons
    akonadi
    lsp-plugins-lv2
    pipewire-module-filter-chain-lv2
    sunshine-beta
    zerotier-one
    gaze
    gaze-gui
    gaze-kde
    ydotool
    kvantum
    # PyQt6 built on the system Qt, so Python apps get Kvantum and the KDE dialogs (pip/Homebrew ship their own Qt)
    python3-pyqt6-base
)
# Firefox needs mozilla-openh264. Take the one matching Bazzite's openh264: the Cisco build
# replaces openh264 and libheif, which loses the HEIC decoder
dnf5 install --setopt=install_weak_deps=False --enable-repo=fedora-multimedia -y mozilla-openh264
# No --allowerasing: the build must fail rather than remove packages of the base image
dnf5 install --setopt=install_weak_deps=False --enable-repo="*rpmfusion*" -y "${LAYERED_PACKAGES[@]}"

log "Installing Citrix"
/ctx/download-icaclient.sh
# The Citrix installer lowers UID_MIN to 800 in login.defs to create its log user: keep the original
cp -p /etc/login.defs /tmp/login.defs.orig
rpm -i --nodeps --nosignature ICAClient-rhel-*.rpm
rm -f ICAClient-rhel-*.rpm
cp -p /tmp/login.defs.orig /etc/login.defs
rm -f /etc/login.defs.bak /tmp/login.defs.orig

log "Installing OmniRCM"
# Too large for git: fetch the latest release
curl -fsSL --retry 3 -o /tmp/OmniRCM \
    https://github.com/DefenderOfHyrule/OmniRCM/releases/latest/download/OmniRCM-linux-x64
install -m 0755 /tmp/OmniRCM /usr/bin/OmniRCM
rm -f /tmp/OmniRCM

log "Installing Microsoft fonts"    
rpm -i --nodigest --nodeps --nosignature https://downloads.sourceforge.net/project/mscorefonts2/rpms/msttcore-fonts-installer-2.6-1.noarch.rpm

log "Disable COPR repos as we do not need it anymore"
for repo in "${COPR_REPOS[@]}"; do
    dnf5 -y copr disable "$repo"
done
rm -f /etc/yum.repos.d/zerotier.repo /etc/yum.repos.d/gundulabs.repo
