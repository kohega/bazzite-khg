#!/bin/bash

# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"
profile_path="$profiles_dir/$1"
SUNSHINE_LOG="$HOME/.config/sunshine/sunshine.log"

map_orientation() {
    case "$1" in
        1) echo normal ;;
        2) echo left ;;
        3) echo inverted ;;
        4) echo right ;;
        *) echo normal ;;
    esac
}

if [ $# -ne 1 ]; then
    echo "Usage: $0 filename"
    exit 1
fi

if [ ! -f "$profile_path" ]; then
    echo "Profile not found: $profile_path"
    exit 1
fi

profile=$(cat "$profile_path")
primary_monitor=$(jq -r '.primaryMonitor' <<< "$profile")
konsave_integration=$(jq -r '.konsaveintegration' <<< "$profile")

echo "Primary monitor: $primary_monitor"
echo "Konsave integration: $konsave_integration"

############## Konsave ####################

if [ "$konsave_integration" -eq 1 ] && command -v konsave >/dev/null 2>&1; then
    konsave -a "$1"
    nohup plasmashell --replace >/dev/null 2>&1 &
fi

############## HDR ###################

sleep 1

last_disconnected=$(
    grep -n 'CLIENT DISCONNECTED' "$SUNSHINE_LOG" 2>/dev/null |
    tail -n 1 |
    cut -d: -f1
)

if [[ -n "$last_disconnected" ]]; then
    hdr_mode=$(
        tail -n +"$((last_disconnected + 1))" "$SUNSHINE_LOG" |
        grep 'hdrMode -- 1' |
        tail -n 1
    )
else
    hdr_mode=$(grep 'hdrMode -- 1' "$SUNSHINE_LOG" 2>/dev/null | tail -n 1)
fi

if [[ -n "$hdr_mode" ]]; then
    hdr_state=1
    echo "Moonlight HDR: enabled"
else
    hdr_state=0
    echo "Moonlight HDR: disabled"
fi

# Le profil native doit toujours rester sans HDR ni WCG
if [[ "$1" == "native" ]]; then
    hdr_state=0
fi

############## KScreen #####################

cmd=()
primary_output=""

while IFS= read -r output; do
    name=$(jq -r '.name' <<< "$output")
    enabled=$(jq -r '.enabled' <<< "$output")
    mode_id=$(jq -r '.currentModeId' <<< "$output")
    scale=$(jq -r '.scale' <<< "$output")
    rotation=$(map_orientation "$(jq -r '.rotation' <<< "$output")")
    pos_x=$(jq -r '.pos.x' <<< "$output")
    pos_y=$(jq -r '.pos.y' <<< "$output")

    if [[ "$enabled" == "true" ]]; then
        mode_name=$(jq -r --arg id "$mode_id" \
            '.modes[] | select(.id == $id) | .name' <<< "$output")
        [[ -z "$mode_name" ]] && mode_name=$(jq -r '.modes[0].name' <<< "$output")

        cmd+=(
            "output.$name.enable"
            "output.$name.mode.$mode_name"
            "output.$name.scale.$scale"
            "output.$name.rotation.$rotation"
            "output.$name.position.${pos_x},${pos_y}"
        )

        [[ "$name" == "$primary_monitor" ]] &&
            primary_output="output.$name.primary"
    else
        cmd+=("output.$name.disable")
    fi
done < <(jq -c '.outputs[]' <<< "$profile")

############## Apply display config #########

if ((${#cmd[@]})); then
    if ! kscreen-doctor "${cmd[@]}" >/dev/null 2>&1; then
        echo "Failed to apply the display configuration" >&2
        exit 1
    fi
fi

[[ -n "$primary_output" ]] &&
    kscreen-doctor "$primary_output" >/dev/null 2>&1

############## HDR / WCG ###################

if [[ -n "$hdr_state" ]]; then
    if [[ "$hdr_state" == 1 ]]; then
        echo "Enabling HDR + WCG"
        kscreen-doctor \
            output."$primary_monitor".hdr.enable \
            output."$primary_monitor".wcg.enable >/dev/null 2>&1
    else
        echo "Disabling HDR + WCG"
        kscreen-doctor \
            output."$primary_monitor".hdr.disable \
            output."$primary_monitor".wcg.disable >/dev/null 2>&1
    fi
fi

echo "Screen profile application completed"
