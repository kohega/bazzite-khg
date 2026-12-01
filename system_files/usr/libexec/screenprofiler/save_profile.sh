#!/bin/bash

default_konsave_state=1

if [ $# -eq 1 ]; then
    filename="$1"
    konsave_state="$default_konsave_state"
elif [ $# -eq 2 ] && [[ "$2" =~ ^[01]$ ]]; then
    filename="$1"
    konsave_state="$2"
else
    echo "Usage: $0 filename [konsave_state (0 or 1)]"
    exit 1
fi

# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"

mkdir -p "$profiles_dir"

current_config=$(kscreen-console json | sed -n '/^{/,$p')

primary_monitor=$(xrandr --query |
    awk '/ connected primary / {print $1; exit}')

current_config=$(jq \
    --arg pm "$primary_monitor" \
    --argjson ki "$konsave_state" \
    '. + {
        primaryMonitor: $pm,
        konsaveintegration: $ki
    }' <<< "$current_config")

echo "$current_config" > "$profiles_dir/$filename"

echo "Screen profile saved: $filename"

if [ "$konsave_state" -eq 1 ] && command -v konsave >/dev/null 2>&1; then
    konsave -s "$filename" -f
    echo "Konsave profile saved: $filename"
fi
