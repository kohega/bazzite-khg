#!/bin/bash

script_dir="$(dirname "$(realpath "$0")")"
# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"
state_file="$data_dir/last_profile"
mkdir -p "$profiles_dir"

display_help() {
    echo "Usage: $0 {save|load|remove|list|reload} [profilename] [konsave_state]"
    echo
    echo "  save   <name> [0|1]  Save a screen profile"
    echo "  load   <name>        Load a screen profile"
    echo "  remove <name>        Remove a screen profile"
    echo "  list                 List available profiles"
    echo "  reload               Reload the last loaded profile"
}

case "$1" in
    help|-help|--help|"")
        display_help
        exit 0
        ;;

    save)
        "$script_dir/save_profile.sh" "$2" "$3"
        ;;

    load)
        "$script_dir/load_profile.sh" "$2" || exit 1
        echo "$2" > "$state_file"
        ;;

    reload)
        if [ -f "$state_file" ]; then
            "$script_dir/load_profile.sh" "$(cat "$state_file")"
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
