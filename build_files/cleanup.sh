#!/usr/bin/bash
set ${SET_X:+-x} -euo pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

log() {
  echo "=== $* ==="
}

log "Starting system cleanup"

# Clean package manager cache
dnf5 clean all

# Remove tmp files and everything in dirs that make bootc unhappy
rm -rf /tmp/* || true
rm -rf /run/dnf
rm -rf /usr/etc
rm -rf /boot
rm -rf /usr/local

# (re)create essential system directories
ln -sT ../var/usrlocal /usr/local
mkdir -p /sysroot /boot /usr/lib/ostree /var /tmp /var/tmp
chmod -R 1777 /var/tmp

# Clean /var directory while preserving essential files
find /var/* -maxdepth 0 -type d \! -name cache \! -name log -exec rm -rf {} \;
find /var/cache/* -maxdepth 0 -type d \! -name libdnf5 -exec rm -rf {} \;


log "Cleanup completed"
