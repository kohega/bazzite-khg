# Sourced by gamingctl

# TV TCL 55T8B (Google TV) : pas de HDMI-CEC sur la carte NVIDIA, on passe
# par le réseau avec ADB, autorisé une fois sur la TV. En veille, la TV coupe
# le réseau et ignore le Wake-on-LAN : elle s'allume à la télécommande.
TV_IP="192.168.1.40"
TV_ADB="$TV_IP:5555"
# Entrée HDMI 1 : HW15 dans « adb shell dumpsys tv_input »
TV_INPUT_ID="com.tcl.tvinput/.TvPassThroughService/HW15"
TV_INPUT_URI="content://android.media.tv/passthrough/${TV_INPUT_ID//\//%2F}"
# Attente max que la TV soit allumée à la télécommande
TV_WAIT=30

tv_reachable() {
    ping -c 1 -W 1 "$TV_IP" > /dev/null 2>&1
}

tv_adb() {
    timeout 10 adb -s "$TV_ADB" "$@"
}

tv_on_pc_input() {
    tv_adb shell dumpsys tv_input 2>/dev/null | grep -q "inputId: $TV_INPUT_ID"
}

# Passe la TV sur l'entrée du PC, en attendant qu'elle soit allumée si besoin
tv_switch_to_pc() {
    local deadline=$((SECONDS + TV_WAIT))

    if ! tv_reachable; then
        echo "[tv] TV éteinte, attente de l'allumage à la télécommande (${TV_WAIT}s max)"

        until tv_reachable; do
            if (( SECONDS >= deadline )); then
                echo "[tv] WARNING: TV toujours éteinte après ${TV_WAIT}s, entrée non changée"
                return 1
            fi
            sleep 1
        done
        echo "[tv] TV allumée"
    fi

    # Le serveur adb reste lancé en arrière-plan : démarré à part pour ne
    # garder ni la sortie du script (session SSH) ni le verrou de gamingctl
    adb start-server < /dev/null > /dev/null 2>&1 9>&-

    # Une connexion restée ouverte d'un précédent allumage peut être morte
    adb disconnect "$TV_ADB" > /dev/null 2>&1
    until timeout 5 adb connect "$TV_ADB" 2>&1 | grep -q "connected to"; do
        if (( SECONDS >= deadline )); then
            echo "[tv] WARNING: ADB ne répond pas sur $TV_ADB"
            return 1
        fi
        sleep 1
    done

    tv_adb shell input keyevent KEYCODE_WAKEUP > /dev/null 2>&1

    # Juste après le réveil, l'appli TV peut ignorer la première demande
    local attempt
    for attempt in 1 2 3; do
        tv_adb shell am start -n com.tcl.tv/com.tcl.player.TVActivity \
            -a android.intent.action.VIEW -d "$TV_INPUT_URI" > /dev/null 2>&1
        sleep 2
        if tv_on_pc_input; then
            echo "[tv] TV sur HDMI 1"
            return 0
        fi
    done

    echo "[tv] WARNING: la TV n'est pas passée sur HDMI 1"
    return 1
}
