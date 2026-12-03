#!/bin/bash

# /usr is read-only: profiles live in the user's home
data_dir="$HOME/.local/programs/screenprofiler"
profiles_dir="$data_dir/profiles"

# Un changement d'écran ne s'applique pas toujours en entier du premier coup
# (la TV surtout) : on vérifie le résultat et on réapplique ce qui manque
max_attempts=4

usage() {
    echo "Usage: $0 [--check] <profile> [hdr|sdr]"
    echo
    echo "  hdr|sdr  Force HDR and WCG on the primary monitor instead of the profile values"
    echo "  --check  Only compare the current screens with the profile"
}

check_only=0
if [[ "${1:-}" == "--check" ]]; then
    check_only=1
    shift
fi

name="${1:-}"
hdr_override="${2:-}"

if [[ -z "$name" || $# -gt 2 || ! "$hdr_override" =~ ^(hdr|sdr)?$ ]]; then
    usage >&2
    exit 1
fi

profile_path="$profiles_dir/$name"

if [[ ! -f "$profile_path" ]]; then
    echo "Profile not found: $profile_path" >&2
    exit 1
fi

profile=$(<"$profile_path")
primary_monitor=$(jq -r '.primaryMonitor' <<< "$profile")

# HDR et WCG voulus : ceux du profil, sauf sur l'écran principal quand
# hdr ou sdr est passé (screenprofilerswap suit ainsi le client Moonlight)
jq_lib='
def mode_name:
    . as $o
    | [$o.modes[] | select(.id == $o.currentModeId) | .name][0] // $o.modes[0].name;

def rotation_name:
    {"1": "normal", "2": "left", "4": "inverted", "8": "right"}[.rotation | tostring]
    // "normal";

def wanted($key):
    if .name == $pm and $force != "" then $force == "hdr" else (.[$key] // false) end;

def on_off: if . then "on" else "off" end;
def enable_disable: if . then "enable" else "disable" end;
'

# Disposition complète, appliquée en un seul appel comme le recommande
# kscreen-doctor
mapfile -t layout_args < <(
    jq -r --arg pm "$primary_monitor" --arg force "$hdr_override" "$jq_lib"'
        .outputs[]
        | if .enabled then
            "output.\(.name).enable",
            "output.\(.name).mode.\(mode_name)",
            "output.\(.name).scale.\(.scale)",
            "output.\(.name).rotation.\(rotation_name)",
            "output.\(.name).position.\(.pos.x),\(.pos.y)",
            (if .name == $pm then "output.\(.name).primary" else empty end)
          else
            "output.\(.name).disable"
          end' <<< "$profile"
)

# Une ligne par différence entre les écrans et le profil : type|argument|message
#   layout : à corriger en réappliquant toute la disposition
#   fix    : écran principal, corrigé par l'argument kscreen-doctor donné
#   color  : HDR ou WCG, corrigé par l'argument kscreen-doctor donné
profile_diff() {
    local current

    if ! current=$(kscreen-doctor -j 2>/dev/null); then
        echo "layout||kscreen-doctor -j failed"
        return
    fi

    jq -r -n --argjson want "$profile" --argjson have "$current" \
        --arg pm "$primary_monitor" --arg force "$hdr_override" "$jq_lib"'
        ($have.outputs | map({(.name): .}) | add) as $now
        | $want.outputs[]
        | . as $w
        | $now[$w.name] as $h
        | if $h == null then
            "layout||\($w.name): output not found"
          elif ($w.enabled | not) then
            if $h.enabled then "layout||\($w.name): enabled, wanted disabled" else empty end
          elif ($h.enabled | not) then
            "layout||\($w.name): disabled, wanted enabled"
          else
            ($h | mode_name) as $hm | ($w | mode_name) as $wm
            | (if $hm != $wm then
                "layout||\($w.name): mode \($hm), wanted \($wm)" else empty end),
              (if $h.scale != $w.scale then
                "layout||\($w.name): scale \($h.scale), wanted \($w.scale)" else empty end),
              (if $h.rotation != $w.rotation then
                "layout||\($w.name): rotation \($h | rotation_name), wanted \($w | rotation_name)"
               else empty end),
              (if $h.pos != $w.pos then
                "layout||\($w.name): position \($h.pos.x),\($h.pos.y), wanted \($w.pos.x),\($w.pos.y)"
               else empty end),
              (if $w.name == $pm and $h.priority != 1 then
                "fix|output.\($w.name).primary|\($w.name): not primary" else empty end),
              (["hdr", "HDR"], ["wcg", "WCG"]) as [$key, $label]
              | ($w | wanted($key)) as $want_on
              | if ($h[$key] // false) != $want_on then
                  "color|output.\($w.name).\($key).\($want_on | enable_disable)|\($w.name): \($label) \(($h[$key] // false) | on_off), wanted \($want_on | on_off)"
                else empty end
          end'
}

show_diff() {
    cut -d'|' -f3- <<< "$1" | sed 's/^/  /'
}

run_kscreen() {
    local out

    if ! out=$(kscreen-doctor "$@" 2>&1); then
        echo "kscreen-doctor failed: $*" >&2
        [[ -n "$out" ]] && tail -n 5 <<< "$out" >&2
        return 1
    fi
}

diff=$(profile_diff)

if (( check_only )); then
    if [[ -z "$diff" ]]; then
        echo "Screens match the profile: $name"
        exit 0
    fi
    echo "Screens differ from the profile $name:"
    show_diff "$diff"
    exit 1
fi

echo "Primary monitor: $primary_monitor"
[[ -n "$hdr_override" ]] && echo "HDR forced on the primary monitor: $hdr_override"

if [[ -z "$diff" ]]; then
    echo "Screens already match the profile: $name"
    exit 0
fi

for (( attempt = 1; attempt <= max_attempts; attempt++ )); do
    if grep -q '^layout|' <<< "$diff"; then
        run_kscreen "${layout_args[@]}"
        diff=$(profile_diff)
    fi

    mapfile -t fix_args < <(grep -E '^(fix|color)\|' <<< "$diff" | cut -d'|' -f2)
    if (( ${#fix_args[@]} )); then
        run_kscreen "${fix_args[@]}"
        diff=$(profile_diff)
    fi

    if [[ -z "$diff" ]]; then
        echo "Screen profile application completed (attempt $attempt)"
        exit 0
    fi

    echo "Attempt $attempt/$max_attempts incomplete:"
    show_diff "$diff"
    (( attempt < max_attempts )) && sleep 1
done

if grep -q -E '^(layout|fix)\|' <<< "$diff"; then
    echo "Failed to apply the profile $name" >&2
    exit 1
fi

# Seuls HDR ou WCG manquent : l'affichage est utilisable, on ne bloque pas la suite
echo "WARNING: HDR/WCG not fully applied, the rest of the profile $name is loaded" >&2
exit 0
