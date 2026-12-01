# Sourced by gamingctl and the screenprofiler scripts

# Exporte l'affichage de la session graphique : le nom du socket Wayland
# change d'un démarrage à l'autre, et SSH ne le fournit pas. Plasma le publie
# dans le gestionnaire systemd de l'utilisateur, partagé par les sessions SSH.
import_session_env() {
    export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

    local line
    while IFS= read -r line; do
        case "$line" in
            WAYLAND_DISPLAY=*|DISPLAY=*|XAUTHORITY=*) export "$line" ;;
        esac
    done < <(systemctl --user show-environment 2>/dev/null)

    if [ -z "${WAYLAND_DISPLAY:-}" ]; then
        echo "Session graphique introuvable : WAYLAND_DISPLAY absent" >&2
        return 1
    fi
}
