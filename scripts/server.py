#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Keep an always-on Mac awake. Does nothing on a Mac without ~/.config/dotfiles/server.toml.

usage: scripts/server.py            apply the settings in server.toml
       scripts/server.py setup      make this Mac a server: create server.toml, allow switching without
                                    a password from then on, then apply it
       scripts/server.py travel     let it sleep in a bag, until the next plain `server.py`
       scripts/server.py status     show the settings in use, change nothing

To stop being a server, set every option to false, run this, then delete server.toml
and /etc/sudoers.d/server-mode.
"""

import argparse
import getpass
import itertools
import os
import shlex
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "dotfiles/server.toml"

DEFAULT_CONFIG = """\
# This Mac is an always-on server. Apply changes with: ~/.dotfiles/scripts/server.py

# Never sleep while plugged in.
awake_on_power = true

# Never sleep on battery either, while the lid is open. It runs until the battery is empty.
awake_on_battery = true

# Also stay awake with the lid closed, on battery too. In a closed bag the Mac would get hot,
# so run `server.py travel` before packing it, and `server.py` when it is back.
awake_lid_closed = true
"""
OPTIONS = [key for key in tomllib.loads(DEFAULT_CONFIG)]
PMSET = "/usr/bin/pmset"
SUDOERS = Path("/etc/sudoers.d/server-mode")


def read_config(text: str) -> dict[str, bool]:
    """Every option must be there and be true or false, so a typo can't silently turn one off."""
    config = tomllib.loads(text)
    if wrong := sorted(set(config) ^ set(OPTIONS)):
        raise ValueError(f"missing or unknown option: {', '.join(wrong)}")
    if wrong := [key for key in OPTIONS if not isinstance(config[key], bool)]:
        raise ValueError(f"must be true or false: {', '.join(wrong)}")
    return config


def commands(config: dict[str, bool]) -> list[list[str]]:
    """The pmset calls for a configuration. When an option is off, macOS's usual times come back."""
    power = "0" if config["awake_on_power"] else "60"
    battery = "0" if config["awake_on_battery"] else "10"
    return [
        [PMSET, "-c", "sleep", power, "disksleep", power, "womp", "1"],  # womp: wake for network access
        [PMSET, "-b", "sleep", battery, "disksleep", battery],
        [PMSET, "-a", "disablesleep", "1" if config["awake_lid_closed"] else "0"],
    ]


def summary(custom: str, current: str) -> str:
    """Describe the output of `pmset -g custom` and `pmset -g`."""
    values: dict[tuple[str, str], str] = {}
    section = ""
    for line in custom.splitlines():
        if line.endswith("Power:"):
            section = line.removesuffix(" Power:")
        elif len(words := line.split()) == 2:
            values[section, words[0]] = words[1]

    def sleep(source: str) -> str:
        minutes = values.get((source, "sleep"))
        return "unknown" if minutes is None else "never" if minutes == "0" else f"after {minutes} min"

    lid = any(line.split() == ["SleepDisabled", "1"] for line in current.splitlines())
    return "\n".join([
        f"Sleep when plugged in:   {sleep('AC')}",
        f"Sleep on battery:        {sleep('Battery')}",
        f"Wake for network access: {'on' if values.get(('AC', 'womp')) == '1' else 'off'}",
        f"Awake with lid closed:   {'on' if lid else 'off'}",
    ])


def sudoers_rule(user: str) -> str:
    """Let one user run exactly the pmset calls this script can make, and nothing else, without a password."""
    states = [dict(zip(OPTIONS, values)) for values in itertools.product([True, False], repeat=len(OPTIONS))]
    calls = sorted({" ".join(call) for state in states for call in commands(state)})
    return f"# Made by the dotfiles' scripts/server.py setup\n{user} ALL=(root) NOPASSWD: {', '.join(calls)}\n"


def install_sudoers_rule() -> None:
    """Check the rule before installing it: a broken file in sudoers.d can lock everyone out of sudo."""
    with tempfile.NamedTemporaryFile("w", suffix=".sudoers") as file:
        file.write(sudoers_rule(getpass.getuser()))
        file.flush()
        subprocess.run(["/usr/sbin/visudo", "-cqf", file.name], check=True)
        subprocess.run(["sudo", "install", "-o", "root", "-g", "wheel", "-m", "0440", file.name, SUDOERS], check=True)


def run_as_admin(calls: list[list[str]]) -> None:
    """No password once `setup` has run. Before that, ask with sudo in a terminal, or in a macOS window elsewhere."""
    if all(subprocess.run(["sudo", "-n", *call], capture_output=True).returncode == 0 for call in calls):
        return
    if sys.stdin.isatty():
        for call in calls:
            subprocess.run(["sudo", *call], check=True)
        return
    script = " && ".join(shlex.join(call) for call in calls)
    subprocess.run(["osascript", "-e", f'do shell script "{script}" with administrator privileges'], check=True)


def refresh_widget() -> None:
    """Tell the Desktop widget from scripts/server-widget, if it is installed."""
    if (Path.home() / "Applications/Server Mode.app").exists():
        subprocess.run(["open", "-g", "servermode://refresh"], check=False)


def show() -> None:
    def pmset(*args: str) -> str:
        return subprocess.run(["pmset", "-g", *args], check=True, capture_output=True, text=True).stdout

    print(summary(pmset("custom"), pmset()))
    print(pmset("batt").splitlines()[0])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("command", nargs="?", default="apply", choices=["apply", "setup", "travel", "status"])
    command = parser.parse_args().command
    sys.stdout.reconfigure(line_buffering=True)  # keep our lines in order with those of pmset and sudo

    if command == "setup" and not CONFIG.exists():
        CONFIG.parent.mkdir(parents=True, exist_ok=True)
        CONFIG.write_text(DEFAULT_CONFIG)
        print(f"Created {CONFIG}")
    if command == "status":
        print(f"Server: {'yes' if CONFIG.exists() else 'no'} ({CONFIG})")
        show()
        return 0
    if not CONFIG.exists():
        print(f"Not a server, nothing to do. To make it one: {sys.argv[0]} setup")
        return 0

    try:
        config = read_config(CONFIG.read_text())
    except ValueError as error:  # includes TOML syntax errors
        print(f"{CONFIG}: {error}", file=sys.stderr)
        return 2
    if command == "travel":  # server.toml stays as it is, so a plain run goes back to it
        config |= {"awake_on_battery": False, "awake_lid_closed": False}
    try:
        if command == "setup":
            install_sudoers_rule()
        run_as_admin(commands(config))
    except subprocess.CalledProcessError:
        print("Not changed: macOS did not get the admin password.", file=sys.stderr)
        return 1
    refresh_widget()
    if command == "travel":
        print("Ready to travel: it sleeps when you close the lid. Run server.py again when it is back.")
    show()
    if command != "setup":
        return 0
    print(
        "\nStill manual on a server:\n"
        "  - Keep it plugged in, or it stops when the battery is empty.\n"
        "  - After a restart, FileVault waits for the password, so nothing runs until someone types it.\n"
        "  - Remote Login stays off unless you turn it on in System Settings > General > Sharing."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
