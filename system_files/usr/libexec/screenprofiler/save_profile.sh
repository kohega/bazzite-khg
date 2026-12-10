#!/bin/bash
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "Usage: $0 filename"
    exit 1
fi

filename="$1"

source /usr/libexec/screenprofiler/session.sh
# Affichage de la session locale, même lancé par SSH
import_session_env || exit 1

# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"

mkdir -p "$profiles_dir"

current_config=$(kscreen-console json | sed -n '/^{/,$p')

# Pas de « exit » dans awk : avec pipefail, xrandr coupé en pleine écriture ferait échouer le script
primary_monitor=$(xrandr --query |
    awk '/ connected primary / && !found {print $1; found = 1}')

tmp=$(mktemp "$profiles_dir/.save.XXXXXX")
trap 'rm -f "$tmp"' EXIT
jq --arg pm "$primary_monitor" '. + {primaryMonitor: $pm}' <<< "$current_config" > "$tmp"

# Une disposition vide ne doit pas écraser le profil existant
if [ ! -s "$tmp" ]; then
    echo "Screen layout is empty, profile not saved: $filename" >&2
    exit 1
fi
mv "$tmp" "$profiles_dir/$filename"

echo "Screen profile saved: $filename"
