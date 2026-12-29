#!/usr/bin/env python3
"""Keep the WayVR music panel showing what's playing, and run its buttons.

    watch.py            follow the music (the wayvr-music service runs this)
    watch.py PlayPause  press a button (panel.xml runs this); also Previous, Next

It works with any player that supports MPRIS, the standard Linux interface for
controlling media players. It sleeps while WayVR is closed.
"""

import json
import os
import shlex
import subprocess
import sys
import time
from pathlib import Path

MPRIS = "org.mpris.MediaPlayer2"
FAVOURITE = f"{MPRIS}.io.github.lullabyX.sone"  # wins if several are playing
# KDE Connect is the phone, and playerctld only repeats the other players
IGNORED = (f"{MPRIS}.kdeconnect", f"{MPRIS}.playerctld")

PANEL = "music"  # the name of this folder
ICONS = Path(__file__).resolve().parent / "icons"
WAYVR_SOCKET = "@/tmp/wayvr_ipc.sock"

# Holds the name of the player on the panel, so the buttons control that one
RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
CURRENT = Path(RUNTIME_DIR) / "wayvr-music-player"


def run(*command, stdin=None):
    """Run a command and return its output, or None if it failed."""
    try:
        result = subprocess.run(
            command, input=stdin, capture_output=True, text=True, timeout=5
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    return result.stdout if result.returncode == 0 else None


def busctl(*arguments):
    # Without --auto-start=no, asking about a closed player can launch it.
    # The short timeout stops a frozen player from holding up the panel.
    options = ("--user", "--auto-start=no", "--timeout=1", "--json=short")
    return run("busctl", *options, *arguments)


def wayvr_instance():
    """An ID for the running WayVR, or None. It changes when WayVR restarts."""
    for line in Path("/proc/net/unix").read_text().splitlines():
        fields = line.split()
        # Flag 00010000 marks the listening socket rather than a connection
        if fields[-1] == WAYVR_SOCKET and fields[3] == "00010000":
            return fields[6]
    return None


def open_players():
    """Return {name: (status, metadata)} for each open player, favourite first."""
    names = [entry["name"] for entry in json.loads(busctl("list") or "[]")]
    names = [
        name
        for name in names
        if name.startswith(f"{MPRIS}.") and not name.startswith(IGNORED)
    ]
    names.sort(key=lambda name: name != FAVOURITE)

    players = {}
    for name in names:
        output = busctl(
            *("get-property", name, "/org/mpris/MediaPlayer2", f"{MPRIS}.Player"),
            *("PlaybackStatus", "Metadata"),
        )
        if output is not None:
            status, metadata = output.splitlines()
            players[name] = json.loads(status)["data"], json.loads(metadata)["data"]
    return players


def choose(players, current):
    """Pick the player to show, given the one on the panel now."""
    playing = [name for name, (status, _) in players.items() if status == "Playing"]
    if FAVOURITE in playing:
        return FAVOURITE
    candidates = playing or list(players)
    if current in candidates:
        return current
    return candidates[0] if candidates else None


def describe(status, metadata):
    """Return (title, artist, icon) for the panel."""
    title = metadata.get("xesam:title", {}).get("data", "")
    artists = metadata.get("xesam:artist", {}).get("data", [])
    if isinstance(artists, str):  # should be a list, but not every player agrees
        artists = [artists]
    icon = "pause" if status == "Playing" else "play"
    return title or "Nothing playing", ", ".join(artists), icon


def update_panel(title, artist, icon):
    def line(element, command, value):
        # One command per line, so newlines in a title have to go
        value = shlex.quote(" ".join(value.split()))
        return f"panel-modify {PANEL} {element} {command} -- {value}\n"

    commands = (
        line("title", "set-text", title)
        + line("artist", "set-text", artist)
        + line("play_icon", "set-image", str(ICONS / f"{icon}.svg"))
        # Updates get no reply, and wayvrctl can hang up before a busy WayVR has
        # read them. A command that does get a reply makes it wait.
        + "window-list\n"
    )
    return run("wayvrctl", "batch", stdin=commands) is not None


def press(method):
    """Call an MPRIS method on the player shown on the panel."""
    player = CURRENT.read_text() if CURRENT.exists() else ""
    if player:
        busctl("call", player, "/org/mpris/MediaPlayer2", f"{MPRIS}.Player", method)


def watch():
    ready = None  # the WayVR instance known to have loaded the panel
    shown = None  # what the panel currently says
    current = CURRENT.read_text() if CURRENT.exists() else None

    while True:
        instance = wayvr_instance()
        if instance is None:
            ready = shown = None
            time.sleep(3)
            continue

        if instance != ready:
            # WayVR drops updates sent before it has loaded the panel
            if PANEL not in (run("wayvrctl", "window-list") or "").splitlines():
                time.sleep(2)
                continue
            ready, shown = instance, None

        players = open_players()
        chosen = choose(players, current)
        if chosen != current:
            current = chosen
            CURRENT.write_text(current or "")

        if current:
            playing = describe(*players[current])
        else:
            playing = "No music player open", "", "play"
        if playing != shown and update_panel(*playing):
            shown = playing
        time.sleep(0.5)


if __name__ == "__main__":
    if len(sys.argv) > 1:
        press(sys.argv[1])
    else:
        watch()
