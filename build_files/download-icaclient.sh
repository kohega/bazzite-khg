#!/usr/bin/bash
set -euo pipefail

url=https://www.citrix.com/downloads/workspace-app/legacy-workspace-app-for-linux/workspace-app-for-linux-250810.html

_page="$(curl -fsSL --retry 3 "$url")"
_path="$(sed -En 's|^.*rel="(//[^"]*-rhel-[^"]*\.x86_64\.rpm\?__gda__[^"]*)".*$|\1|p' <<< "$_page" | sed -n '1p')"

if [ -z "$_path" ]; then
    echo "Citrix RPM link not found on $url" >&2
    exit 1
fi

_source64="https:${_path}"
_rpmFile="$(basename "${_source64%%\?*}")"

[ -f "$_rpmFile" ] || curl -fsSL --retry 3 "$_source64" -o "$_rpmFile"

# Fail if the download is not a readable RPM
rpm -qp --nosignature "$_rpmFile" > /dev/null

echo "Downloaded: $_rpmFile into: $(pwd)"
