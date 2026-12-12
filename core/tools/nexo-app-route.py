"""Persist the route for desktop applications launched through their XDG entry."""

import argparse
import fcntl
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

from gi.repository import Gio, GioUnix, GLib

ENTRY = "Desktop Entry"
ROUTE_KEY = "X-Nexo-App-Route"
PREFIX = "/run/current-system/sw/bin/nexo-app-route _launch "
ROUTES = ("direct", "vpn", "proxy")
VPN_HELPER = os.environ.get("NEXO_APP_ROUTE_VPN")
CONFIG = Path(GLib.get_user_config_dir(), "nexo-app-route")
APPLICATIONS = Path(GLib.get_user_data_dir(), "applications")
PROXY_FILE = CONFIG / "proxy"
PROXY_NAMES = ("http_proxy", "https_proxy", "all_proxy", "no_proxy")
VPN_ENV = (
    "DBUS_SESSION_BUS_ADDRESS", "DESKTOP_STARTUP_ID", "DISPLAY", "HOME", "LANG",
    "LOGNAME", "PATH", "PULSE_SERVER", "QT_QPA_PLATFORM", "SHELL", "TERM", "USER",
    "WAYLAND_DISPLAY", "XAUTHORITY", "XDG_ACTIVATION_TOKEN", "XDG_CONFIG_DIRS",
    "XDG_CONFIG_HOME", "XDG_CURRENT_DESKTOP", "XDG_DATA_DIRS", "XDG_DATA_HOME",
    "XDG_RUNTIME_DIR", "XDG_SESSION_TYPE", "XDG_STATE_HOME",
)


def atomic_write(path, contents, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as file:
            os.fchmod(file.fileno(), mode)
            file.write(contents)
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


def proxy_url(value):
    parsed = urlsplit(value)
    if (re.search(r"\s", value) or parsed.scheme != "http" or not parsed.hostname
            or not parsed.port or parsed.username is not None
            or parsed.path not in ("", "/") or parsed.query or parsed.fragment):
        raise ValueError("use an HTTP proxy URL such as http://127.0.0.1:8080")
    return value


def get_proxy():
    try:
        return proxy_url(PROXY_FILE.read_text(encoding="utf-8").rstrip("\n"))
    except FileNotFoundError:
        raise ValueError("set a proxy first with nexo-app-route proxy-url URL") from None


def app_mode(app):
    route = app.get_string(ROUTE_KEY)
    return route if route in ROUTES else "direct"


def desktop_path(app_id):
    if not app_id.endswith(".desktop") or Path(app_id).name != app_id:
        raise ValueError("enter a desktop application ID such as firefox.desktop")
    return APPLICATIONS / app_id


def load_entry(path):
    entry = GLib.KeyFile.new()
    flags = GLib.KeyFileFlags.KEEP_COMMENTS | GLib.KeyFileFlags.KEEP_TRANSLATIONS
    entry.load_from_file(str(path), flags)
    return entry


def set_route(app_id, route):
    target = desktop_path(app_id)
    CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (CONFIG / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        managed = None
        if target.is_symlink():
            raise ValueError(f"{target} is a custom launcher")
        if target.exists():
            managed = load_entry(target)
            try:
                old_route = managed.get_string(ENTRY, ROUTE_KEY)
            except GLib.Error:
                old_route = None
            if old_route not in ("vpn", "proxy"):
                raise ValueError(f"{target} is a custom launcher")
        if route == "direct":
            if managed:
                target.unlink()
            return
        if route == "vpn" and not VPN_HELPER:
            raise ValueError("enable nexo.appRouting.vpn in the host configuration first")
        if route == "proxy":
            get_proxy()

        if managed:
            entry = managed
            old_prefix = f"{PREFIX}{old_route} -- "
        else:
            app = GioUnix.DesktopAppInfo.new(app_id)
            if app is None or not app.get_filename():
                raise ValueError(f"desktop application {app_id} was not found")
            entry = load_entry(app.get_filename())
            old_prefix = ""

        groups = [ENTRY] + [group for group in entry.get_groups()[0]
                            if group.startswith("Desktop Action ")]
        for group in groups:
            if "Exec" not in entry.get_keys(group)[0]:
                if group == ENTRY:
                    raise ValueError(f"{app_id} has no Exec command")
                continue
            command = entry.get_value(group, "Exec")
            if not command.strip() or not command.startswith(old_prefix):
                raise ValueError(f"{app_id} has an invalid or edited Exec command")
            entry.set_value(group, "Exec", f"{PREFIX}{route} -- {command[len(old_prefix):]}")
        entry.set_boolean(ENTRY, "DBusActivatable", False)
        entry.set_string(ENTRY, ROUTE_KEY, route)
        atomic_write(target, entry.to_data()[0], 0o644)


def apps():
    entries = [app for app in Gio.AppInfo.get_all() if isinstance(app, GioUnix.DesktopAppInfo)
               and app.get_id() and app.should_show()]
    return sorted(entries, key=lambda app: (app.get_display_name().casefold(), app.get_id()))


def choose(options, title):
    result = subprocess.run(
        ["gum", "choose", "--header", title], input="\n".join(options) + "\n",
        stdout=subprocess.PIPE, text=True, check=False,
    )
    return result.stdout.rstrip("\n") if result.returncode == 0 else None


def pick_route():
    entries = {f"{app.get_display_name()} [{app.get_id()}]  {app_mode(app)}": app
               for app in apps()}
    if not entries:
        raise ValueError("no desktop applications were found in this session")
    selected = choose(entries, "Choose an application")
    if selected:
        routes = ROUTES if VPN_HELPER else ("direct", "proxy")
        route = choose(routes, f"Choose a route for {entries[selected].get_display_name()}")
        if route:
            set_route(entries[selected].get_id(), route)
            print("Route saved. Quit and reopen the app to apply it.")


def launch(route, command):
    if not command:
        raise ValueError("missing application command")
    env = os.environ.copy()
    for name in PROXY_NAMES:
        env.pop(name, None)
        env.pop(name.upper(), None)

    if route == "proxy":
        url = get_proxy()
        for name in ("http_proxy", "https_proxy", "all_proxy"):
            env[name] = env[name.upper()] = url
        os.execvpe(command[0], command, env)

    if not VPN_HELPER:
        raise ValueError("the VPN namespace is unavailable")
    assignments = [f"{name}={value}" for name, value in env.items()
                   if name in VPN_ENV or name.startswith("LC_")]
    sudo = "/run/wrappers/bin/sudo"
    os.execv(sudo, [sudo, "-n", "--", VPN_HELPER, *assignments, "--",
                    *command])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="action")
    subparsers.add_parser("list", help="list desktop applications and their routes")
    setter = subparsers.add_parser("set", help="save a route for a desktop application")
    setter.add_argument("desktop_id")
    setter.add_argument("route", choices=ROUTES)
    proxy = subparsers.add_parser("proxy-url", help="save an HTTP proxy URL")
    proxy.add_argument("url")
    runner = subparsers.add_parser("_launch")
    runner.add_argument("route", choices=("proxy", "vpn"))
    runner.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if args.action == "list":
        for app in apps():
            print(f"{app_mode(app):6} {app.get_id():40} {app.get_display_name()}")
    elif args.action == "set":
        set_route(args.desktop_id, args.route)
    elif args.action == "proxy-url":
        CONFIG.mkdir(mode=0o700, parents=True, exist_ok=True)
        atomic_write(PROXY_FILE, proxy_url(args.url) + "\n", 0o600)
    elif args.action == "_launch":
        command = args.command
        launch(args.route, command[1:] if command[:1] == ["--"] else command)
    else:
        pick_route()


if __name__ == "__main__":
    try:
        main()
    except (GLib.Error, OSError, ValueError) as error:
        sys.exit(f"nexo-app-route: {error}")
