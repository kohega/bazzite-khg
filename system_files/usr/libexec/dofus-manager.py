#!/usr/bin/python3
"""Dofus Manager : FPS (MangoHud), son (PipeWire), icônes de classe.

  dofus fps off|standard|high|status      limites FPS de ce PC (off par défaut)
  dofus audio mute|duck [VOLUME]|status   comptes en arrière-plan : coupés, ou volume réduit
  dofus audio main on|off|status          son gardé sur le main + le dernier secondaire joué
  dofus profile on|off|status             addon : limites selon le profil d'alimentation
  dofus config edit|show|path             réglages avancés (~/.config/dofus-manager/config)
  dofus reload                            relit la config et les réglages (daemon)
  dofus help                              cette aide

Usage interne : dofus daemon (le service), dofus icon <ACCOUNT_ID> (zaap-start.sh)
"""
import configparser
import copy
import json
import os
import shutil
import subprocess
import sys
import time

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib


# --- FPS (MangoHud) : limites par profil d'alimentation ; 0 = illimité ---
LIMITS = {
    "performance": {"main": 0, "secondary": 60, "background": 30},
    "balanced": {"main": 0, "secondary": 60, "background": 30},
    "power-saver": {"main": 60, "secondary": 60, "background": 30},
}
# Préréglages par PC (sous-commande "fps"), même structure que LIMITS.
# "off" est le défaut : aucune limite tant que l'utilisateur n'en choisit pas une (opt-in).
NO_LIMIT = {"main": 0, "secondary": 0, "background": 0}
PRESETS = {
    "off": {"performance": NO_LIMIT, "balanced": NO_LIMIT, "power-saver": NO_LIMIT},
    "standard": LIMITS,
    "high": {
        "performance": {"main": 0, "secondary": 120, "background": 60},
        "balanced": {"main": 0, "secondary": 120, "background": 60},
        "power-saver": {"main": 60, "secondary": 60, "background": 30},
    },
}
DEFAULT_PROFILE = "balanced"
CONF_DIR = os.path.expanduser("~/.config/dofus-manager")
try:                         # compte principal, écrit par dofus-manager --main-id
    with open(os.path.join(CONF_DIR, "main-id")) as _f:
        MAIN_ID = _f.read().strip()
except OSError:
    MAIN_ID = ""
PROFILE_FLAG = os.path.join(CONF_DIR, "power-profile.enabled")
PRESET_FILE = os.path.join(CONF_DIR, "fps-preset")

# --- Audio (PipeWire) ---
KEEP_LAST_DOFUS = True       # le dernier compte Dofus garde le son si le focus va ailleurs
MUTE_DELAY_MS = 500          # délai avant de couper un compte qui perd le focus
AUDIO_FILE = os.path.join(CONF_DIR, "audio")
KEEP_MAIN_FLAG = os.path.join(CONF_DIR, "audio-keep-main")
DUCK_DEFAULT = 35            # volume (%) des comptes en arrière-plan en mode "duck"

# --- Daemon ---
IDLE_STOP = 60               # s sans instance Dofus avant l'arrêt
SAFETY_TICK = 60             # s entre deux vérifications de sécurité
DEBOUNCE_MS = 100
VERBOSE = False              # True : journalise aussi chaque changement de fenêtre active

# --- Icônes ---
ACCOUNTS = {}                # libellés : section [accounts] de la config (sinon l'ID sert de nom)
ICON_DIR = os.path.expanduser("~/.local/share/dofus-icons")
APP_DIR = os.path.expanduser("~/.local/share/applications")
ICON_LOG = os.path.expanduser("~/.cache/dofus-icons.log")
ICON_WAIT_WINDOW = 180       # s max pour voir apparaître la fenêtre
ICON_SETTLE = 5              # s après l'apparition (règles KWin)
ICON_WATCH_AFTER = 30        # s de surveillance après la première pose

CONFIG_FILE = os.path.join(CONF_DIR, "config")
CONFIG_TEMPLATE = """# Réglages avancés de Dofus Manager (ce PC). Jamais modifié par l'installateur.
# Décommente une ligne (retire le #) pour changer sa valeur ; sinon la valeur par défaut s'applique.
# Après modification : dofus reload  (fait automatiquement après « dofus config edit »)

[general]
# mute_delay_ms = 500      # délai avant de couper/baisser un compte qui perd le focus (0 à 10000)
# duck_default = 35        # volume (%) par défaut de « dofus audio duck »
# keep_last_dofus = true   # le dernier compte Dofus garde le son quand le focus va ailleurs
# idle_stop = 60           # secondes sans instance Dofus avant l'arrêt du service
# verbose = false          # journalise chaque changement de fenêtre active

# Limites FPS des préréglages (0 = illimité) : main = main au premier plan,
# secondary = secondaire au premier plan, background = arrière-plan
[standard]
# main = 0
# secondary = 60
# background = 30

[high]
# main = 0
# secondary = 120
# background = 60

# Limites en profil « power-saver » (addon dofus profile), pour standard et high
[power-saver]
# main = 60
# secondary = 60
# background = 30

# Libellés des comptes (lanceurs d'icônes) : ACCOUNT_ID = nom
[accounts]
# 123456789 = Pseudo (Classe)
"""

_DEFAULTS = {
    "MUTE_DELAY_MS": MUTE_DELAY_MS, "DUCK_DEFAULT": DUCK_DEFAULT,
    "KEEP_LAST_DOFUS": KEEP_LAST_DOFUS, "IDLE_STOP": IDLE_STOP, "VERBOSE": VERBOSE,
    "PRESETS": copy.deepcopy(PRESETS), "ACCOUNTS": dict(ACCOUNTS),
}
_GENERAL = {  # clé -> (constante, type, minimum, maximum)
    "mute_delay_ms": ("MUTE_DELAY_MS", int, 0, 10000),
    "duck_default": ("DUCK_DEFAULT", int, 0, 100),
    "keep_last_dofus": ("KEEP_LAST_DOFUS", bool, None, None),
    "idle_stop": ("IDLE_STOP", int, 10, 3600),
    "verbose": ("VERBOSE", bool, None, None),
}


def load_config(report=print):
    """Valeurs par défaut, puis le fichier de config par-dessus. Renvoie la liste des problèmes."""
    g = globals()
    for k, v in _DEFAULTS.items():
        g[k] = copy.deepcopy(v)
    problems = []
    if not os.path.exists(CONFIG_FILE):
        return problems
    c = configparser.ConfigParser(interpolation=None, inline_comment_prefixes=("#", ";"))
    c.optionxform = str
    try:
        c.read(CONFIG_FILE, encoding="utf-8")
    except configparser.Error as e:
        problems.append(f"fichier illisible, valeurs par défaut gardées : {e}")
        c = configparser.ConfigParser()
    if c.has_section("general"):
        for key, val in c["general"].items():
            if key not in _GENERAL:
                problems.append(f"[general] {key} : clé inconnue")
                continue
            name, typ, lo, hi = _GENERAL[key]
            try:
                if typ is bool:
                    v = c.getboolean("general", key)
                else:
                    v = int(val)
                    if not lo <= v <= hi:
                        raise ValueError
            except ValueError:
                problems.append(f"[general] {key} = {val} : valeur invalide"
                                + (f" ({lo} à {hi})" if lo is not None else " (true ou false)"))
                continue
            g[name] = v
    for section, presets, profiles in (
            ("standard", ["standard"], ["performance", "balanced"]),
            ("high", ["high"], ["performance", "balanced"]),
            ("power-saver", ["standard", "high"], ["power-saver"])):
        if not c.has_section(section):
            continue
        for key, val in c[section].items():
            if key not in ("main", "secondary", "background"):
                problems.append(f"[{section}] {key} : clé inconnue (main, secondary, background)")
                continue
            try:
                v = int(val)
                if not 0 <= v <= 1000:
                    raise ValueError
            except ValueError:
                problems.append(f"[{section}] {key} = {val} : valeur invalide (0 à 1000)")
                continue
            for pr in presets:
                for prof in profiles:
                    g["PRESETS"][pr][prof][key] = v
    if c.has_section("accounts"):
        for key, val in c["accounts"].items():
            if key.isdigit() and val.strip():
                g["ACCOUNTS"][key] = val.strip()
            else:
                problems.append(f"[accounts] {key} : ACCOUNT_ID attendu (nombre = nom)")
    for p in problems:
        report(f"Config : {p}")
    return problems


BUS_NAME = "org.kohega.DofusManager"
OBJ_PATH = "/org/kohega/DofusManager"
XML = """<node><interface name="org.kohega.DofusManager">
<method name="SetActive"><arg type="i" name="pid" direction="in"/></method>
<method name="Reload"/>
</interface></node>"""

state = {"active": 0, "last": 0, "last_sec": 0, "profile": DEFAULT_PROFILE, "preset": None}
profile_sub = {"conn": None, "ids": []}
last_seen = {"t": time.monotonic()}
pending = {"id": 0, "dirty": False}
mute_timer = {"id": 0}
audio_key = {"v": None}      # dernière situation son appliquée (cible, mode, comptes)
warned = set()


def warn_once(msg):
    if msg not in warned:
        warned.add(msg)
        print(msg, flush=True)


# ---------------------------------------------------------------- daemon

def scan():
    """{pid: (account_id, conf_path ou None)} pour chaque Dofus.x64."""
    found = {}
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            with open(f"/proc/{d}/cmdline", "rb") as f:
                argv0 = f.read().split(b"\0")[0].decode(errors="ignore")
            if not argv0.endswith("Dofus.x64"):
                continue
            with open(f"/proc/{d}/environ", "rb") as f:
                env = dict(
                    e.split("=", 1)
                    for e in f.read().decode(errors="ignore").split("\0")
                    if "=" in e
                )
            found[int(d)] = (env.get("ACCOUNT_ID"), env.get("MANGOHUD_CONFIGFILE"))
        except (OSError, ValueError):
            continue
    return found


def set_limit(conf, limit):
    try:
        with open(conf) as f:
            lines = f.read().splitlines()
    except OSError:
        lines = ["no_display", "control=dofus-%p"]
    if f"fps_limit={limit}" in lines:
        return
    out, done = [], False
    for ln in lines:
        if ln.startswith("fps_limit="):
            out.append(f"fps_limit={limit}")
            done = True
        else:
            out.append(ln)
    if not done:
        out.append(f"fps_limit={limit}")
    # écriture en place (même fichier) : MangoHud recharge le fichier tout seul
    with open(conf, "w") as f:
        f.write("\n".join(out) + "\n")
    print(f"Limite FPS : {conf} -> fps_limit={limit}", flush=True)


def current_limits():
    table = PRESETS.get(state["preset"], PRESETS["off"])
    return table.get(state["profile"], table[DEFAULT_PROFILE])


def apply_fps(found):
    lim = current_limits()
    # le compte qui a le focus est traité en premier
    for pid, (acc, conf) in sorted(found.items(), key=lambda kv: kv[0] != state["active"]):
        if not acc or not conf:
            continue  # instance lancée sans MangoHud
        active = pid == state["active"]
        if acc == MAIN_ID:
            limit = lim["main"] if active else lim["background"]
        else:
            limit = lim["secondary"] if active else lim["background"]
        try:
            set_limit(conf, limit)
        except OSError as e:
            print(f"Erreur sur {conf} : {e}", flush=True)


def list_streams():
    try:
        r = subprocess.run(["pactl", "--format=json", "list", "sink-inputs"],
                           capture_output=True, text=True, timeout=5)
        return json.loads(r.stdout)
    except (OSError, subprocess.SubprocessError, ValueError) as e:
        warn_once(f"Lecture des flux audio impossible : {e}")
        return []


def read_audio():
    """("mute", None) par défaut, ou ("duck", volume en %)."""
    try:
        with open(AUDIO_FILE) as f:
            parts = f.read().split()
    except OSError:
        parts = []
    if parts[:1] == ["duck"]:
        try:
            pct = int(parts[1]) if len(parts) > 1 else DUCK_DEFAULT
        except ValueError:
            pct = DUCK_DEFAULT
        return "duck", max(0, min(100, pct))
    return "mute", None


def stream_volume(it):
    try:
        ch = next(iter(it.get("volume", {}).values()))
        return int(str(ch.get("value_percent", "")).strip().rstrip("%"))
    except (StopIteration, ValueError, AttributeError):
        return None


def apply_audio(pids, defer_mutes, force=True, found=None):
    if not pids:
        return
    found = found or {}
    if state["active"] in pids:
        state["last"] = state["active"]
        target = state["active"]
    elif KEEP_LAST_DOFUS and state["last"] in pids:
        target = state["last"]
    else:
        target = 0
    targets = {target} if target else set()
    # option "main + secondaire" : le main et le dernier secondaire joué gardent le son
    if os.path.exists(KEEP_MAIN_FLAG):
        mains = {p for p, (acc, _) in found.items() if acc == MAIN_ID}
        if target and target not in mains:
            state["last_sec"] = target
        targets |= mains
        if state["last_sec"] in pids:
            targets.add(state["last_sec"])
    mode, duck = read_audio()
    # changement de focus sans effet sur le son : pas d'appel à pactl
    key = (frozenset(targets), mode, duck, frozenset(pids))
    if not force and key == audio_key["v"]:
        return
    audio_key["v"] = key
    todo = []  # (réduction ?, index du flux, pid, "volume" ou "mute", valeur)
    for it in list_streams():
        try:
            pid = int(it.get("properties", {}).get("application.process.id", ""))
        except ValueError:
            continue
        if pid not in pids:
            continue
        idx = it["index"]
        muted = bool(it.get("mute"))
        vol = stream_volume(it)
        if pid in targets:
            # le compte actif est toujours remis à 100 % : WirePlumber réapplique aux nouveaux
            # flux Dofus (même nom d'application) le dernier volume mémorisé, parfois le volume réduit
            if vol is not None and vol != 100:
                todo.append((False, idx, pid, "volume", 100))
            if muted:
                todo.append((False, idx, pid, "mute", 0))
        elif mode == "duck":
            # volume baissé d'abord, puis son rétabli : pas de pic sonore
            if vol is not None and vol != duck:
                todo.append((True, idx, pid, "volume", duck))
            if muted:
                todo.append((True, idx, pid, "mute", 0))
        elif not muted:
            todo.append((True, idx, pid, "mute", 1))
    deferred = False
    # le compte actif d'abord, les réductions ensuite (après MUTE_DELAY_MS sur un changement de focus)
    for reduce, idx, pid, action, value in sorted(todo, key=lambda t: t[0]):
        if reduce and defer_mutes:
            deferred = True
            continue
        if action == "volume":
            subprocess.run(["pactl", "set-sink-input-volume", str(idx), f"{value}%"], check=False)
            print(f"Flux {idx} (pid {pid}) volume {value} %", flush=True)
        else:
            subprocess.run(["pactl", "set-sink-input-mute", str(idx), str(value)], check=False)
            print(f"Flux {idx} (pid {pid}) {'coupé' if value else 'rétabli'}", flush=True)
    if deferred and not mute_timer["id"]:
        mute_timer["id"] = GLib.timeout_add(MUTE_DELAY_MS, mute_pass)


def apply(defer_mutes=False, force_audio=True):
    found = scan()
    apply_fps(found)
    apply_audio(set(found), defer_mutes, force_audio, found)
    return len(found)


def apply_seen(**kw):
    """Un passage complet ; note qu'une instance Dofus existe encore (arrêt automatique)."""
    n = apply(**kw)
    if n > 0:
        last_seen["t"] = time.monotonic()
    return n


def mute_pass():
    mute_timer["id"] = 0
    apply_seen()
    return False


def run_now():
    apply_seen(defer_mutes=True, force_audio=False)


def release():
    pending["id"] = 0
    if pending.get("dirty"):
        pending["dirty"] = False
        schedule()
    return False


def schedule():
    # 1er événement : application immédiate ; les suivants : un seul passage 100 ms plus tard
    if pending["id"]:
        pending["dirty"] = True
        return
    run_now()
    pending["id"] = GLib.timeout_add(DEBOUNCE_MS, release)


def later():
    apply_seen()
    return False


# ------------------------------------------------------- préréglage FPS du PC

def read_preset():
    try:
        with open(PRESET_FILE) as f:
            name = f.read().strip()
    except OSError:
        name = ""
    if name == "default":  # alias de "off" (le défaut)
        name = "off"
    return name if name in PRESETS else "off"


def preset_load():
    name = read_preset()
    if name != state["preset"]:
        state["preset"] = name
        print(f"Préréglage FPS : {name}", flush=True)
        return True
    return False


# ------------------------------------------------- addon : profil d'alimentation

def profile_start():
    if profile_sub["ids"]:
        return
    try:
        sysbus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    except GLib.Error as e:
        print(f"Bus système indisponible : {e.message}", flush=True)
        return
    names = [
        ("org.freedesktop.UPower.PowerProfiles", "/org/freedesktop/UPower/PowerProfiles"),
        ("net.hadess.PowerProfiles", "/net/hadess/PowerProfiles"),
    ]

    def on_props(conn, sender, path, iface, signal, params, user):
        prof = params.unpack()[1].get("ActiveProfile")
        if prof and prof != state["profile"]:
            state["profile"] = prof
            print(f"Profil d'alimentation : {prof}", flush=True)
            schedule()

    got = False
    ids = []
    for name, path in names:
        ids.append(sysbus.signal_subscribe(
            name, "org.freedesktop.DBus.Properties", "PropertiesChanged",
            path, None, Gio.DBusSignalFlags.NONE, on_props, None))
        if got:
            continue
        try:
            r = sysbus.call_sync(name, path, "org.freedesktop.DBus.Properties", "Get",
                                 GLib.Variant("(ss)", (name, "ActiveProfile")),
                                 GLib.VariantType("(v)"), Gio.DBusCallFlags.NONE, 2000, None)
            state["profile"] = r.unpack()[0]
            print(f"Profil d'alimentation : {state['profile']}", flush=True)
            got = True
        except GLib.Error:
            continue
    profile_sub["conn"] = sysbus
    profile_sub["ids"] = ids


def profile_stop():
    conn = profile_sub["conn"]
    for i in profile_sub["ids"]:
        conn.signal_unsubscribe(i)
    profile_sub["ids"] = []
    state["profile"] = DEFAULT_PROFILE
    print("Addon profil d'alimentation désactivé", flush=True)


def profile_sync():
    enabled = os.path.exists(PROFILE_FLAG)
    if enabled and not profile_sub["ids"]:
        profile_start()
        schedule()
    elif not enabled and profile_sub["ids"]:
        profile_stop()
        schedule()


def run_daemon():
    def on_call(conn, sender, path, iface, method, params, invocation):
        if method == "SetActive":
            state["active"] = params.unpack()[0]
            if VERBOSE:
                print(f"Fenêtre active : pid {state['active']}", flush=True)
            schedule()
        elif method == "Reload":
            load_config()
            preset_load()
            profile_sync()
            schedule()
        invocation.return_value(None)

    def on_bus(conn, name):
        node = Gio.DBusNodeInfo.new_for_xml(XML)
        conn.register_object(OBJ_PATH, node.interfaces[0], on_call, None, None)

    def on_pactl(fd, cond):
        if cond & GLib.IO_IN:
            data = os.read(fd, 4096).decode(errors="ignore")
            if "'new' on sink-input" in data:
                GLib.timeout_add(300, later)  # laisse les propriétés du flux se remplir
        if cond & (GLib.IO_HUP | GLib.IO_ERR):
            print("pactl subscribe arrêté, seul le passage de sécurité reste actif", flush=True)
            return False
        return True

    def tick():
        # filet de sécurité + arrêt automatique
        if apply_seen() == 0 and time.monotonic() - last_seen["t"] >= IDLE_STOP:
            print("Aucune instance Dofus, arrêt du daemon", flush=True)
            loop.quit()
            return False
        return True

    Gio.bus_own_name(Gio.BusType.SESSION, BUS_NAME, Gio.BusNameOwnerFlags.NONE,
                     on_bus, None, None)
    sub = None
    try:
        # LC_ALL=C : pactl traduit ses messages, on_pactl attend le texte anglais
        sub = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE,
                               env={**os.environ, "LC_ALL": "C"})
        GLib.io_add_watch(sub.stdout.fileno(), GLib.PRIORITY_DEFAULT,
                          GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, on_pactl)
    except OSError as e:
        print(f"pactl subscribe impossible : {e}", flush=True)
    load_config()
    preset_load()
    profile_sync()
    GLib.timeout_add_seconds(SAFETY_TICK, tick)
    loop = GLib.MainLoop()
    try:
        loop.run()
    finally:
        if sub:
            sub.terminate()


# ------------------------------------------------------------------ icônes

def icon_log(acc, msg):
    try:
        os.makedirs(os.path.dirname(ICON_LOG), exist_ok=True)
        with open(ICON_LOG, "a") as f:
            f.write(time.strftime("%F %T ") + f"[{acc}] " + msg + "\n")
    except OSError:
        pass


def find_icon(acc):
    """Icône <ACCOUNT_ID>.png du compte ; None si aucune."""
    png = os.path.join(ICON_DIR, f"{acc}.png")
    return png if os.path.exists(png) else None


def run_icon(acc):
    if not acc:
        return  # un compte sans icône (<ACCOUNT_ID>.png) garde la sienne : test juste dessous
    png = find_icon(acc)
    if not png:
        return
    try:
        from PIL import Image
        from Xlib import Xatom, display, error
    except ImportError as e:
        icon_log(acc, f"Module manquant : {e}")
        return

    def log(msg):
        icon_log(acc, msg)

    def ensure_desktop_file():
        path = os.path.join(APP_DIR, f"dofus-{acc}.desktop")
        os.makedirs(APP_DIR, exist_ok=True)
        content = (
            "[Desktop Entry]\nType=Application\n"
            f"Name=Dofus - {ACCOUNTS.get(acc, acc)}\nExec=true\nNoDisplay=true\nIcon={png}\n"
            f"StartupWMClass=Dofus.x64-{acc}\n"
        )
        old = open(path).read() if os.path.exists(path) else None
        if old != content:
            with open(path, "w") as f:
                f.write(content)
            subprocess.run(["kbuildsycoca6"], check=False)
            log("Fichier .desktop créé ou mis à jour")

    def load_icon():
        raw = Image.open(png).convert("RGBA").resize((128, 128)).tobytes()
        return [128, 128] + [
            (raw[i + 3] << 24) | (raw[i] << 16) | (raw[i + 1] << 8) | raw[i + 2]
            for i in range(0, len(raw), 4)
        ]

    def env_account(pid):
        try:
            with open(f"/proc/{pid}/environ", "rb") as f:
                for e in f.read().split(b"\0"):
                    if e.startswith(b"ACCOUNT_ID="):
                        return e[11:].decode(errors="ignore")
        except OSError:
            pass
        return None

    def find_windows(d, root, A):
        out = []
        prop = root.get_full_property(A["list"], Xatom.WINDOW)
        for wid in (list(prop.value) if prop else []):
            try:
                win = d.create_resource_object("window", wid)
                cls = win.get_wm_class()
                if not cls or not cls[1].startswith("Dofus.x64"):
                    continue
                p = win.get_full_property(A["pid"], Xatom.CARDINAL)
                if p and env_account(int(p.value[0])) == acc:
                    out.append((wid, win, cls))
            except error.XError:
                continue
        return out

    ensure_desktop_file()
    data = load_icon()
    d = display.Display()
    root = d.screen().root
    A = {
        "list": d.intern_atom("_NET_CLIENT_LIST"),
        "pid": d.intern_atom("_NET_WM_PID"),
        "icon": d.intern_atom("_NET_WM_ICON"),
    }
    target = f"Dofus.x64-{acc}"
    log("Attente de la fenêtre")
    seen = {}
    start = time.monotonic()
    applied_at = None
    while True:
        now = time.monotonic()
        for wid, win, cls in find_windows(d, root, A):
            first = seen.setdefault(wid, now)
            if now - first < ICON_SETTLE:
                continue
            try:
                if cls[1] != target:
                    win.set_wm_class(target, target)
                    log(f"Classe {target} posée sur {hex(wid)}")
                cur = win.get_full_property(A["icon"], Xatom.CARDINAL)
                if cur is None or list(cur.value) != data:
                    win.change_property(A["icon"], Xatom.CARDINAL, 32, data)
                    log(f"Icône posée sur {hex(wid)}")
                d.sync()
                if applied_at is None:
                    applied_at = now
            except error.XError:
                continue
        if applied_at is not None and now - applied_at >= ICON_WATCH_AFTER:
            break
        if applied_at is None and now - start >= ICON_WAIT_WINDOW:
            log("Fenêtre introuvable, abandon")
            break
        time.sleep(1 if applied_at is None else 2)
    log("Terminé")


# ------------------------------------------------------------ sous-commandes

def set_flag(path, on):
    if on:
        os.makedirs(CONF_DIR, exist_ok=True)
        open(path, "w").close()
    elif os.path.exists(path):
        os.remove(path)


def on_off(path):
    return "activé" if os.path.exists(path) else "désactivé"


def notify_daemon():
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        bus.call_sync(BUS_NAME, OBJ_PATH, BUS_NAME, "Reload", None, None,
                      Gio.DBusCallFlags.NONE, 2000, None)
        print("Daemon prévenu")
    except GLib.Error:
        print("Daemon arrêté : pris en compte à son prochain démarrage")


def run_fps(arg):
    if arg == "default":  # alias de "off" (le défaut)
        arg = "off"
    if arg in PRESETS:
        os.makedirs(CONF_DIR, exist_ok=True)
        with open(PRESET_FILE, "w") as f:
            f.write(arg + "\n")
    elif arg != "status":
        print("Usage : dofus fps " + "|".join(PRESETS) + "|status")
        sys.exit(2)
    print("Préréglage FPS :", read_preset())
    if arg in PRESETS:
        notify_daemon()


def run_profile(arg):
    if arg in ("on", "off"):
        set_flag(PROFILE_FLAG, arg == "on")
    elif arg != "status":
        print("Usage : dofus profile on|off|status")
        sys.exit(2)
    print("Addon profil d'alimentation :", on_off(PROFILE_FLAG))
    if arg in ("on", "off"):
        notify_daemon()


def run_audio(args):
    arg = args[0] if args else "status"
    if arg == "main":
        sub = args[1] if len(args) > 1 else "status"
        if sub in ("on", "off"):
            set_flag(KEEP_MAIN_FLAG, sub == "on")
        elif sub != "status":
            print("Usage : dofus audio main on|off|status")
            sys.exit(2)
        print("Son gardé sur le main + le dernier secondaire joué :", on_off(KEEP_MAIN_FLAG))
        if sub in ("on", "off"):
            notify_daemon()
        return
    if arg in ("mute", "duck"):
        line = "mute"
        if arg == "duck":
            pct = DUCK_DEFAULT
            if len(args) > 1:
                try:
                    pct = int(args[1].rstrip("%"))
                except ValueError:
                    pct = -1
                if not 0 <= pct <= 100:
                    print("Usage : dofus audio duck [VOLUME]   (VOLUME entre 0 et 100, défaut 35)")
                    sys.exit(2)
            line = f"duck {pct}"
        os.makedirs(CONF_DIR, exist_ok=True)
        with open(AUDIO_FILE, "w") as f:
            f.write(line + "\n")
    elif arg != "status":
        print("Usage : dofus audio mute|duck [VOLUME]|main on|off|status")
        sys.exit(2)
    mode, pct = read_audio()
    print("Son des comptes en arrière-plan :",
          "coupé" if mode == "mute" else f"volume réduit à {pct} %")
    print("Son gardé sur le main + le dernier secondaire joué :", on_off(KEEP_MAIN_FLAG))
    if arg in ("mute", "duck"):
        notify_daemon()


def find_editor():
    for var in ("VISUAL", "EDITOR"):
        cmd = os.environ.get(var, "").split()
        if cmd and shutil.which(cmd[0]):
            return cmd, True
    if shutil.which("kate"):
        return ["kate", "--block"], True      # attend la fermeture du fichier
    for e in ("nano", "vim", "vi"):
        if shutil.which(e):
            return [e], True
    if shutil.which("xdg-open"):
        return ["xdg-open"], False            # rend la main tout de suite
    return None, False


def run_config(arg):
    if arg == "path":
        print(CONFIG_FILE)
        return
    if arg == "show":
        load_config()
        print(f"Fichier : {CONFIG_FILE}" + ("" if os.path.exists(CONFIG_FILE) else " (absent : valeurs par défaut)"))
        print(f"  mute_delay_ms = {MUTE_DELAY_MS}")
        print(f"  duck_default = {DUCK_DEFAULT}")
        print(f"  keep_last_dofus = {str(KEEP_LAST_DOFUS).lower()}")
        print(f"  idle_stop = {IDLE_STOP}")
        print(f"  verbose = {str(VERBOSE).lower()}")
        for pr in ("standard", "high"):
            n, ps = PRESETS[pr]["balanced"], PRESETS[pr]["power-saver"]
            print(f"  {pr} : main {n['main']}, secondaire {n['secondary']}, arrière-plan {n['background']}"
                  f" | power-saver : {ps['main']}/{ps['secondary']}/{ps['background']}")
        print("  comptes : " + ", ".join(f"{k} = {v}" for k, v in ACCOUNTS.items()))
        return
    if arg != "edit":
        print("Usage : dofus config edit|show|path")
        sys.exit(2)
    if not os.path.exists(CONFIG_FILE):
        os.makedirs(CONF_DIR, exist_ok=True)
        with open(CONFIG_FILE, "w") as f:
            f.write(CONFIG_TEMPLATE)
        print(f"Config créée : {CONFIG_FILE}")
    editor, blocking = find_editor()
    if not editor:
        print(f"Aucun éditeur trouvé : ouvre {CONFIG_FILE} à la main, puis lance « dofus reload »")
        sys.exit(1)
    subprocess.run(editor + [CONFIG_FILE], check=False)
    if not blocking:
        print("Une fois le fichier enregistré, lance « dofus reload »")
        return
    if load_config():
        print("Les valeurs invalides ci-dessus sont ignorées : relance « dofus config edit » pour corriger")
    else:
        print("Config valide")
    notify_daemon()


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    arg = sys.argv[2] if len(sys.argv) > 2 else None
    if mode in ("icon", "audio"):
        load_config(report=lambda m: None)
    if mode == "daemon":
        run_daemon()
    elif mode == "icon":
        run_icon(arg or os.environ.get("ACCOUNT_ID"))
    elif mode == "fps":
        run_fps(arg or "status")
    elif mode == "profile":
        run_profile(arg or "status")
    elif mode == "audio":
        run_audio(sys.argv[2:])
    elif mode == "config":
        run_config(arg or "show")
    elif mode == "reload":
        load_config()
        notify_daemon()
    elif mode in ("help", "-h", "--help"):
        print(__doc__)
    else:
        print(__doc__)
        sys.exit(2)


main()
