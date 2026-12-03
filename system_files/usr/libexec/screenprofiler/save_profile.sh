#!/bin/bash

if [ $# -ne 1 ]; then
    echo "Usage: $0 filename"
    exit 1
fi

filename="$1"

# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"

mkdir -p "$profiles_dir"

current_config=$(kscreen-console json | sed -n '/^{/,$p')

primary_monitor=$(xrandr --query |
    awk '/ connected primary / {print $1; exit}')

current_config=$(jq \
    --arg pm "$primary_monitor" \
    '. + {primaryMonitor: $pm}' <<< "$current_config")

echo "$current_config" > "$profiles_dir/$filename"

echo "Screen profile saved: $filename"
