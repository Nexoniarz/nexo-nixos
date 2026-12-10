#!/usr/bin/env python3
"""Apply desktop privacy preferences before Xfce starts; keep unrelated settings."""

import os
import re
import stat
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

HOME = Path.home()
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
DATA = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache")


def atomic_write(path, data):
    """Never overwrite a symlink; update only the requested user's own file."""
    if path.is_symlink():
        print(f"Privacy setup: skipped managed/symlinked file {path}", file=sys.stderr)
        return
    if path.exists() and not path.is_file():
        raise OSError(f"Not a regular file: {path}")
    if path.exists() and path.read_bytes() == data:
        return
    mode = stat.S_IMODE(path.stat().st_mode) if path.exists() else 0o600
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as handle:
            os.fchmod(handle.fileno(), mode)
            handle.write(data)
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def set_keys(path, group, updates):
    """Change only the specified INI keys, preserving comments and other groups."""
    if path.is_symlink():
        print(f"Privacy setup: skipped managed/symlinked file {path}", file=sys.stderr)
        return
    original = path.read_text(encoding="utf-8") if path.exists() else ""
    lines = original.splitlines(keepends=True)
    output = []
    active = group is None
    found_group = active
    written = set()

    def add_missing():
        if output and not output[-1].endswith("\n"):
            output[-1] += "\n"
        output.extend(f"{key}={value}\n" for key, value in updates.items() if key not in written)
        written.update(updates)

    for line in lines:
        section = re.fullmatch(r"\s*\[([^\]]+)\]\s*", line)
        if section and group is not None:
            if active:
                add_missing()
            active = section.group(1) == group
            found_group |= active
            output.append(line)
            continue
        key = line.split("=", 1)[0].strip() if "=" in line else ""
        if active and key in updates:
            if key not in written:
                output.append(f"{key}={updates[key]}\n")
                written.add(key)
        else:
            output.append(line)
    if not found_group:
        if output and not output[-1].endswith("\n"):
            output[-1] += "\n"
        if output:
            output.append("\n")
        output.append(f"[{group}]\n")
    if active or not found_group:
        add_missing()
    atomic_write(path, "".join(output).encode("utf-8"))


def set_xfconf_property(root, name, kind, value):
    node = root.find(f"property[@name='{name}']")
    if node is None:
        node = ET.SubElement(root, "property", name=name)
    # Only a scalar privacy preference is replaced.
    node.set("type", kind)
    node.set("value", str(value))
    for child in list(node):
        node.remove(child)


def edit_xml(path, channel, edit):
    if path.is_symlink():
        print(f"Privacy setup: skipped managed/symlinked file {path}", file=sys.stderr)
        return
    parser = ET.XMLParser(target=ET.TreeBuilder(insert_comments=True))
    root = ET.fromstring(path.read_bytes(), parser=parser) if path.exists() else ET.Element("channel", name=channel, version="1.0")
    if root.tag != "channel" or root.get("name") != channel:
        raise ValueError(f"Unexpected Xfconf channel: {path}")
    old = ET.tostring(root, encoding="utf-8")
    edit(root)
    if ET.tostring(root, encoding="utf-8") != old:
        ET.indent(root, space="  ")
        atomic_write(path, ET.tostring(root, encoding="utf-8", xml_declaration=True) + b"\n")


def remove_clipman(root):
    plugins = root.find("property[@name='plugins']")
    if plugins is None:
        return
    ids = set()
    for plugin in list(plugins):
        match = re.fullmatch(r"plugin-(\d+)", plugin.get("name", ""))
        name = plugin.get("value", "")
        if match and name in ("clipman", "xfce4-clipman-plugin"):
            ids.add(match.group(1))
            plugins.remove(plugin)
        elif match and name == "whiskermenu":
            set_xfconf_property(plugin, "recent-items-max", "int", "0")
            recent = plugin.find("property[@name='recent']")
            if recent is not None:
                plugin.remove(recent)
    for prop in root.findall(".//property[@name='plugin-ids']"):
        for entry in list(prop):
            if entry.tag == "value" and entry.get("value") in ids:
                prop.remove(entry)


def disable_session_restore(root):
    general = root.find("property[@name='general']")
    if general is None:
        general = ET.SubElement(root, "property", name="general", type="empty")
    set_xfconf_property(general, "SaveOnExit", "bool", "false")
    set_xfconf_property(general, "AutoSave", "bool", "false")


def disable_thunar_restore(root):
    set_xfconf_property(root, "last-restore-tabs", "bool", "false")
    for name in ("last-tabs-left", "last-tabs-right"):
        prop = root.find(f"property[@name='{name}']")
        if prop is not None:
            root.remove(prop)


def xfconf_is_running():
    """Do not edit channel XML behind an already-running Xfconf daemon."""
    for proc in Path("/proc").iterdir():
        if not proc.name.isdecimal():
            continue
        try:
            if proc.stat().st_uid == os.getuid() and (proc / "comm").read_text().strip() == "xfconfd":
                return True
        except (OSError, PermissionError):
            continue
    return False


def clear_file(path):
    # Unlink only known history files, never a user's files or a directory tree.
    if path.is_file() or path.is_symlink():
        path.unlink()


def main():
    if os.geteuid() == 0:
        raise RuntimeError("Run Xfce privacy setup as the desktop user, not root.")
    set_keys(CONFIG / "gtk-3.0/settings.ini", "Settings", {
        "gtk-recent-files-enabled": "0", "gtk-recent-files-max-age": "0",
    })
    set_keys(CONFIG / "kdeglobals", "RecentDocuments", {"UseRecent": "false", "MaxEntries": "0"})
    # Block old user autostart overrides; the program itself is no longer installed.
    for name in ("xfce4-clipman-plugin-autostart.desktop", "xfce4-clipman.desktop"):
        set_keys(CONFIG / "autostart" / name, "Desktop Entry", {
            "Type": "Application", "Name": "Clipboard Manager", "Hidden": "true",
        })

    # Older Whisker versions use an rc file; current versions use Xfconf.
    for path in (CONFIG / "xfce4/panel").glob("whiskermenu-*.rc"):
        set_keys(path, None, {"recent-items-max": "0", "recent": ""})

    if not xfconf_is_running():
        channels = CONFIG / "xfce4/xfconf/xfce-perchannel-xml"
        panel = channels / "xfce4-panel.xml"
        if panel.is_file():
            edit_xml(panel, "xfce4-panel", remove_clipman)
        edit_xml(channels / "xfce4-session.xml", "xfce4-session", disable_session_restore)
        edit_xml(channels / "thunar.xml", "thunar", disable_thunar_restore)

    for path in (
        DATA / "recently-used.xbel", HOME / ".recently-used.xbel",
        CACHE / "xfce4/clipman/textsrc", DATA / "xfce4/clipman/history",
    ):
        clear_file(path)
    for path in (CACHE / "sessions").glob("xfce4-session-*"):
        clear_file(path)
    for path in (DATA / "RecentDocuments").glob("*.desktop"):
        clear_file(path)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, ET.ParseError) as error:
        print(f"Xfce privacy setup: {error}", file=sys.stderr)
        sys.exit(1)
