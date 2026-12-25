#!/usr/bin/bash
# Set the modification time of everything this build added or changed to the Unix epoch,
# like Bazzite's build_files/reset-mtimes.sh. chunkah (Justfile, rechunk) then writes the same
# layer for unchanged content in the next build. Without it, the build-time mtimes of files and
# of shared directories (/usr/bin, /usr/lib…) give almost every layer a new digest
# (https://github.com/coreos/chunkah/issues/198), and the PCs download them all again.
# Bazzite's files are already at the epoch, so only this build's files are touched.
set -euo pipefail

trap '[[ $BASH_COMMAND != echo* ]] && [[ $BASH_COMMAND != log* ]] && echo "+ $BASH_COMMAND"' DEBUG

log() {
  echo "=== $* ==="
}

log "Resetting modification times"
find /usr /etc /opt /data /videos /games /freebox \
    -newermt '1970-01-01T00:00:00Z' \
    -exec touch -h -a -m -d '1970-01-01T00:00:00Z' {} +

log "Reset completed"
