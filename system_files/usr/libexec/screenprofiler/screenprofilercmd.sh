#!/bin/bash

script_dir="$(dirname "$(realpath "$0")")"
# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"
# Ligne 1 : dernier profil chargé, ligne 2 : hdr ou sdr s'il était forcé
state_file="$data_dir/last_profile"
mkdir -p "$profiles_dir"

display_help() {
    echo "Usage: $0 {save|load|check|remove|list|reload} [profilename] [hdr|sdr]"
    echo
    echo "  save   <name>            Save the current screens as a profile"
    echo "  load   <name> [hdr|sdr]  Load a screen profile, HDR forced on the primary monitor"
    echo "                           with hdr or sdr, taken from the profile otherwise"
    echo "  check  <name>            Check whether the screens match a profile"
    echo "  remove <name>            Remove a screen profile"
    echo "  list                     List available profiles"
    echo "  reload                   Reload the last loaded profile"
}

case "$1" in
    help|-help|--help|"")
        display_help
        exit 0
        ;;

    save)
        "$script_dir/save_profile.sh" "$2"
        ;;

    load)
        "$script_dir/load_profile.sh" "$2" ${3:+"$3"} || exit 1
        printf '%s\n' "$2" ${3:+"$3"} > "$state_file"
        ;;

    check)
        "$script_dir/load_profile.sh" --check "$2"
        ;;

    reload)
        if [ -f "$state_file" ]; then
            mapfile -t last < "$state_file"
            "$script_dir/load_profile.sh" "${last[@]}"
        else
            echo "No profile has been loaded yet."
            exit 1
        fi
        ;;

    remove)
        rm "$profiles_dir/$2"
        echo "Profile removed: $2"
        ;;

    list)
        echo "Available profiles:"
        for file in "$profiles_dir"/*; do
            echo "$(basename "$file")"
        done
        ;;

    *)
        echo "Invalid command. Use 'help' for usage."
        exit 1
        ;;
esac
