# Sourced by gamingctl

# TV TCL 55T8B (Google TV) : pas de HDMI-CEC sur la carte graphique, on passe
# par le réseau avec ADB, autorisé une fois sur la TV. En veille, l'adaptateur
# Ethernet USB est coupé et seul le Wi-Fi écoute : un paquet Wake-on-LAN
# réveille la TV ~8 s, écran éteint, le temps de lui envoyer WAKEUP par ADB.
# Réglages nécessaires sur la TV : voir le README.
TV_WIFI_IP="192.168.1.24"
TV_WIFI_MAC="4c:6b:b8:e7:44:d5"
TV_ETH_IP="192.168.1.40"
# Entrée HDMI 1 : HW15 dans « adb shell dumpsys tv_input »
TV_INPUT_ID="com.tcl.tvinput/.TvPassThroughService/HW15"
TV_INPUT_URI="content://android.media.tv/passthrough/${TV_INPUT_ID//\//%2F}"
# Attente max du réveil par le réseau, puis de l'allumage à la télécommande
TV_WAKE_WAIT=20
TV_REMOTE_WAIT=30

# Serveur adb à part, neuf à chaque essai : l'habituel garde ~30 s les
# connexions coupées par la veille (« already connected » mais « offline »), et
# le redémarrer couperait le téléphone ou scrcpy
TV_ADB_CMD=(adb -P 5038)
# Adresse qui a répondu, remplie par tv_turn_on
TV_ADB=""

tv_adb() {
    timeout 10 "${TV_ADB_CMD[@]}" -s "$TV_ADB" "$@"
}

tv_adb_stop() {
    "${TV_ADB_CMD[@]}" kill-server > /dev/null 2>&1
}

tv_on_pc_input() {
    tv_adb shell dumpsys tv_input 2>/dev/null | grep -q "inputId: $TV_INPUT_ID"
}

# Allume la TV dès qu'elle répond, en essayant pendant $1 secondes
tv_turn_on() {
    local deadline=$((SECONDS + $1))
    local ip

    while (( SECONDS < deadline )); do
        for ip in "$TV_WIFI_IP" "$TV_ETH_IP"; do
            ping -c 1 -W 1 "$ip" > /dev/null 2>&1 || continue

            # Démarré à part pour ne garder ni la sortie du script (session
            # SSH) ni le verrou de gamingctl
            tv_adb_stop
            "${TV_ADB_CMD[@]}" start-server < /dev/null > /dev/null 2>&1 9>&-

            TV_ADB="$ip:5555"
            if timeout 2 "${TV_ADB_CMD[@]}" connect "$TV_ADB" 2>&1 | grep -q "connected to" &&
                timeout 2 "${TV_ADB_CMD[@]}" -s "$TV_ADB" wait-for-device &&
                tv_adb shell input keyevent KEYCODE_WAKEUP > /dev/null 2>&1; then
                return 0
            fi
        done
        sleep 0.2
    done

    TV_ADB=""
    return 1
}

# Allume la TV, même en veille. À lancer avant de changer d'écran : elle coupe
# son HDMI ~2 s en se réveillant
tv_wake() {
    local sender status

    # En boucle : des paquets se perdent, et la TV se rendort entre-temps
    python3 -Ic '
import socket, sys, time
packet = b"\xff" * 6 + bytes.fromhex(sys.argv[1].replace(":", "")) * 16
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
end = time.monotonic() + int(sys.argv[2])
while time.monotonic() < end:
    s.sendto(packet, ("192.168.1.255", 9))
    time.sleep(0.5)' "$TV_WIFI_MAC" "$TV_WAKE_WAIT" < /dev/null > /dev/null 2>&1 9>&- &
    sender=$!

    tv_turn_on "$TV_WAKE_WAIT"
    status=$?
    { kill "$sender" && wait "$sender"; } 2>/dev/null

    if (( status != 0 )); then
        echo "[tv] WARNING: la TV ne répond pas au réveil par le réseau"
        return 1
    fi

    local _
    for _ in {1..20}; do
        [[ "$(kscreen-doctor -o 2>/dev/null)" == *HDMI-A-1* ]] && break
        sleep 0.5
    done
    echo "[tv] TV allumée ($TV_ADB)"
}

# Passe la TV sur l'entrée du PC. Si tv_wake a échoué, attend d'abord qu'elle
# soit allumée à la télécommande
tv_switch_to_pc() {
    if [[ -z "$TV_ADB" ]]; then
        echo "[tv] Attente de l'allumage à la télécommande (${TV_REMOTE_WAIT}s max)"
        if ! tv_turn_on "$TV_REMOTE_WAIT"; then
            echo "[tv] WARNING: TV toujours éteinte après ${TV_REMOTE_WAIT}s, entrée non changée"
            tv_adb_stop
            return 1
        fi
        echo "[tv] TV allumée ($TV_ADB)"
    fi

    # Juste après le réveil, l'appli TV peut ignorer la première demande
    local attempt
    for attempt in 1 2 3; do
        tv_adb shell am start -n com.tcl.tv/com.tcl.player.TVActivity \
            -a android.intent.action.VIEW -d "$TV_INPUT_URI" > /dev/null 2>&1
        sleep 2
        if tv_on_pc_input; then
            echo "[tv] TV sur HDMI 1"
            tv_adb_stop
            return 0
        fi
    done

    echo "[tv] WARNING: la TV n'est pas passée sur HDMI 1"
    tv_adb_stop
    return 1
}
