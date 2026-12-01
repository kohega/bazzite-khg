# Sourced by the screenprofiler scripts

# Usage: set_fps_limit 120,0
set_fps_limit() {
    local conf="$HOME/.config/MangoHud/MangoHud.conf"

    if ! grep -q '^fps_limit=' "$conf" 2>/dev/null; then
        echo "MangoHud : aucune ligne fps_limit dans $conf" >&2
        return 1
    fi

    sed -i "s/^fps_limit=.*/fps_limit=$1/" "$conf" || return 1
    echo "MangoHud : fps_limit=$1"
}
