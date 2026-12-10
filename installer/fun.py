#!/usr/bin/env python3
"""nexo install — the fun parts.

  fun.py intro                                  animated logo with snow
  fun.py watch --log F --done F --total N --title T
        live install screen: progress, log, and Dependency Dash
        (press G). Exits with the install's exit code.

Dependency Dash: an endless runner. You're the build bot: jump over broken
packages, duck under flying segfaults. Space/Up jumps, Down ducks.
"""
import argparse
import curses
import locale
import os
import random
import re
import sys
import time

locale.setlocale(locale.LC_ALL, "")

LOGO = [
    r" _ __   _____  _____  ",
    r"| '_ \ / _ \ \/ / _ \ ",
    r"| | | |  __/>  < (_) |",
    r"|_| |_|\___/_/\_\___/ ",
]

# Catppuccin Mocha, as xterm-256 approximations (fallback: basic colors).
PALETTE = {
    "blue": (111, curses.COLOR_BLUE),
    "mauve": (183, curses.COLOR_MAGENTA),
    "green": (151, curses.COLOR_GREEN),
    "red": (211, curses.COLOR_RED),
    "yellow": (223, curses.COLOR_YELLOW),
    "dim": (102, curses.COLOR_WHITE),
    "text": (189, curses.COLOR_WHITE),
    "pink": (218, curses.COLOR_MAGENTA),
    "teal": (152, curses.COLOR_CYAN),
}
C = {}


def init_colors():
    try:
        curses.start_color()
        curses.use_default_colors()
    except curses.error:
        return
    rich = curses.COLORS >= 256
    for i, (name, (c256, cbasic)) in enumerate(PALETTE.items(), start=1):
        try:
            curses.init_pair(i, c256 if rich else cbasic, -1)
            C[name] = curses.color_pair(i)
        except curses.error:
            C[name] = 0
    if not rich:
        C["dim"] |= curses.A_DIM


def col(name, bold=False):
    return C.get(name, 0) | (curses.A_BOLD if bold else 0)


def put(scr, y, x, text, attr=0):
    """addstr that never throws at the screen edges."""
    h, w = scr.getmaxyx()
    if y < 0 or y >= h or x >= w:
        return
    if x < 0:
        text = text[-x:]
        x = 0
    text = text[: max(0, w - x - (1 if y == h - 1 else 0))]
    if text:
        try:
            scr.addstr(y, x, text, attr)
        except curses.error:
            pass


# ── snow ─────────────────────────────────────────────────────────────────────
class Snow:
    def __init__(self, h, w, density=0.04):
        self.h, self.w = h, w
        self.flakes = [self._new(random.uniform(0, h)) for _ in range(int(h * w * density))]

    def _new(self, y=0.0):
        return [y, random.uniform(0, self.w), random.uniform(3, 9), random.choice("*..+")]

    def step(self, dt):
        for f in self.flakes:
            f[0] += f[2] * dt
            f[1] += random.uniform(-1, 1) * dt * 3
            if f[0] >= self.h:
                f[:] = self._new()

    def draw(self, scr, top=0):
        for y, x, speed, ch in self.flakes:
            put(scr, top + int(y), int(x) % max(1, self.w), ch, col("dim" if speed < 6 else "text"))


# ── intro ────────────────────────────────────────────────────────────────────
def intro(scr):
    curses.curs_set(0)
    scr.nodelay(True)
    init_colors()
    h, w = scr.getmaxyx()
    snow = Snow(h, w, 0.03)
    start = time.time()
    subtitle = "NixOS  ·  Limine  ·  Secure Boot  ·  Btrfs"
    last = start
    while True:
        now = time.time()
        t = now - start
        snow.step(now - last)
        last = now
        scr.erase()
        snow.draw(scr)
        y0 = h // 2 - 4
        shown = int(t * 40)  # characters typed so far
        for i, line in enumerate(LOGO):
            part = line[: max(0, shown - i * 6)]
            put(scr, y0 + i, (w - len(line)) // 2, part, col("blue" if i < 2 else "mauve", True))
        if t > 1.0:
            sub = subtitle[: int((t - 1.0) * 50)]
            put(scr, y0 + 6, (w - len(subtitle)) // 2, sub, col("text"))
        if t > 1.8:
            hint = "press any key"
            put(scr, y0 + 8, (w - len(hint)) // 2, hint, col("dim") | (curses.A_BLINK if int(t * 2) % 2 else 0))
        scr.refresh()
        if scr.getch() != -1 and t > 0.3 or t > 3.5:
            return 0
        time.sleep(1 / 30)


# ── install log follower ─────────────────────────────────────────────────────
STORE_NAME = re.compile(r"/nix/store/[a-z0-9]{32}-([^'\s]+)")
# "these 97 derivations will be built:", "these 16 paths will be fetched (…)",
# "this derivation will be built:", "this path will be fetched (…)"
PLANNED = re.compile(r"^th(?:ese (\d+)|is) (?:derivations?|paths?) will be (?:built|fetched)")


class Install:
    def __init__(self, log, done, total):
        self.log, self.done_file = log, done
        self.total = total          # 0 until the dry run has printed its totals
        self.pos = 0
        self.lines = []
        self.copied = self.built = 0
        self.current = "evaluating the configuration (a few minutes)…"
        self.phase = "Planning"
        self.rc = None
        self.started = time.time()
        self.finished_at = None

    def poll(self):
        try:
            with open(self.log, "rb") as f:
                f.seek(self.pos)
                chunk = f.read()
                self.pos = f.tell()
        except FileNotFoundError:
            chunk = b""
        for raw in chunk.decode("utf-8", "replace").splitlines():
            line = raw.rstrip()
            if not line:
                continue
            self.lines.append(line)
            m = STORE_NAME.search(line)
            name = m.group(1).removesuffix(".drv") if m else None
            planned = PLANNED.match(line)
            if planned:
                self.total += int(planned.group(1) or 1)
                self.current = f"{self.total} packages to download or build"
            elif line.startswith("copying path"):
                self.copied += 1
                self.phase = "Downloading"
                self.current = name or line
            elif line.startswith("building '"):
                self.built += 1
                self.phase = "Building"
                self.current = name or line
            elif "installing the boot loader" in line:
                self.phase, self.current = "Boot loader", "Limine, signing with sbctl"
            elif "setting up /etc" in line or "activating the configuration" in line:
                self.phase, self.current = "Activating", "first-boot setup"
        self.lines = self.lines[-400:]
        if self.rc is None and os.path.exists(self.done_file):
            try:
                self.rc = int(open(self.done_file).read().strip() or "1")
            except ValueError:
                self.rc = 1
            self.finished_at = time.time()
            self.phase = "Done" if self.rc == 0 else "Failed"

    @property
    def fraction(self):
        if self.rc == 0:
            return 1.0
        if self.total <= 0:
            return 0.0
        return min(0.99, (self.copied + self.built) / self.total)

    def elapsed(self):
        end = self.finished_at or time.time()
        s = int(end - self.started)
        return f"{s // 60:02d}:{s % 60:02d}"


def draw_progress(scr, y, w, inst, t):
    frac = inst.fraction
    bar_w = max(10, w - 34)
    filled = int(bar_w * frac)
    put(scr, y, 2, "[", col("dim"))
    for i in range(bar_w):
        if i < filled:
            # a shimmer travelling along the filled part
            shimmer = (int(t * 25) - i) % 40 < 3 and inst.rc is None
            put(scr, y, 3 + i, "█", col("pink" if shimmer else "blue", True))
        else:
            put(scr, y, 3 + i, "░", col("dim"))
    put(scr, y, 3 + bar_w, "]", col("dim"))
    put(scr, y, 5 + bar_w, f"{int(frac * 100):3d}%", col("text", True))
    put(scr, y, 11 + bar_w, f"{inst.copied + inst.built}/{inst.total or '?'}", col("dim"))
    spin = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"[int(t * 12) % 10] if inst.rc is None else ("✔" if inst.rc == 0 else "✘")
    phase_col = "green" if inst.rc == 0 else "red" if inst.rc else "mauve"
    put(scr, y + 1, 2, f"{spin} {inst.phase}", col(phase_col, True))
    put(scr, y + 1, 18, inst.current[: w - 20], col("text"))


def header(scr, w, title, inst):
    put(scr, 0, 0, " " * w, col("blue") | curses.A_REVERSE)
    put(scr, 0, 1, f"❄ nexo install — {title}", col("blue", True) | curses.A_REVERSE)
    put(scr, 0, w - 9, inst.elapsed(), col("blue", True) | curses.A_REVERSE)


# ── Dependency Dash ──────────────────────────────────────────────────────────
BOT_RUN = [
    [" [o_o] ", " /|_|\\ ", "  / \\  "],
    [" [o_o] ", " /|_|\\ ", "  | |  "],
]
BOT_JUMP = [" [^_^] ", " \\|_|/ ", "  / \\  "]
BOT_DUCK = ["  [o_o]_", "  //  \\\\"]
BOT_DEAD = [" [x_x] ", " /|_|\\ ", "  / \\  "]
SEGFAULT = ["<*>", "-*-"]  # wings flapping


class Dash:
    # Peak ≈ v²/2g = 4.8 rows; ~0.5 s above a 3-high crate, enough to clear
    # the widest crate + the bot even at the slowest speed.
    GRAVITY = 60.0   # rows/s²
    JUMP_V = 24.0    # rows/s

    def __init__(self, best=0):
        self.best = best
        self.reset()

    def reset(self):
        self.y = 0.0          # height above ground
        self.vy = 0.0
        self.duck_until = 0.0
        self.speed = 32.0     # columns/s
        self.dist = 0.0
        self.obstacles = []   # [x, kind, height(rows), width, alt]
        self.next_gap = 40.0
        self.dead = False
        self.clock = 0.0
        self.ground_offset = 0.0

    @property
    def score(self):
        return int(self.dist / 3)

    def jump(self):
        if self.dead:
            self.reset()
        elif self.y == 0.0:
            self.vy = self.JUMP_V
            self.duck_until = 0.0

    def duck(self):
        if self.dead:
            return
        if self.y > 0:
            self.vy = min(self.vy, -self.JUMP_V)  # dive back down
        self.duck_until = self.clock + 0.45

    def ducking(self):
        return self.y == 0.0 and self.clock < self.duck_until

    def step(self, dt, width):
        if self.dead:
            return
        self.clock += dt
        self.speed = min(80.0, 32.0 + self.dist / 120)
        move = self.speed * dt
        self.dist += move
        self.ground_offset += move
        # physics
        if self.y > 0 or self.vy > 0:
            self.vy -= self.GRAVITY * dt
            self.y = max(0.0, self.y + self.vy * dt)
            if self.y == 0.0:
                self.vy = 0.0
        # obstacles
        for o in self.obstacles:
            o[0] -= move
        self.obstacles = [o for o in self.obstacles if o[0] > -6]
        self.next_gap -= move
        if self.next_gap <= 0:
            if self.score > 60 and random.random() < 0.3:
                alt = random.choice([2, 4])  # 2: duck under it, 4: just keep running
                self.obstacles.append([float(width), "fly", 1, 3, alt])
            else:
                hgt = random.choice([1, 1, 2, 2, 3])
                wid = random.choice([2, 3, 3, 4])
                self.obstacles.append([float(width), "crate", hgt, wid, 0])
            self.next_gap = random.uniform(22, 48) + self.speed * 0.6
        # collisions (bot occupies x 9..13, rows 0..2 above ground, 0..1 ducking)
        bx0, bx1 = 9, 13
        by0 = self.y
        by1 = self.y + (1.6 if self.ducking() else 2.8)
        for x, kind, hgt, wid, alt in self.obstacles:
            if x + wid <= bx0 or x >= bx1:
                continue
            oy0, oy1 = (alt, alt + 0.8) if kind == "fly" else (0.0, hgt - 0.2)
            if by0 < oy1 and by1 > oy0:
                self.dead = True
                self.best = max(self.best, self.score)

    def draw(self, scr, top, height, width):
        ground = top + height - 2
        # ground line, scrolling
        off = int(self.ground_offset)
        line = "".join("_" if (i + off) % 9 else "." for i in range(width - 2))
        put(scr, ground + 1, 1, line, col("dim"))
        # score
        put(scr, top, width - 30, f"HI {self.best:05d}   SCORE {self.score:05d}", col("text", True))
        put(scr, top, 2, "Dependency Dash", col("mauve", True))
        put(scr, top + 1, 2, "space/↑ jump   ↓ duck   L back to log", col("dim"))
        # obstacles
        for x, kind, hgt, wid, alt in self.obstacles:
            if kind == "crate":
                for r in range(hgt):
                    put(scr, ground - r, int(x), "▓" * wid, col("red" if r == hgt - 1 else "yellow", True))
            else:
                frame = SEGFAULT[int(self.clock * 6) % 2]
                put(scr, ground - alt, int(x), frame, col("pink", True))
        # bot
        if self.dead:
            sprite = BOT_DEAD
        elif self.ducking():
            sprite = BOT_DUCK
        elif self.y > 0:
            sprite = BOT_JUMP
        else:
            sprite = BOT_RUN[int(self.clock * 10) % 2]
        base = ground - int(round(self.y))
        for i, row in enumerate(reversed(sprite)):
            put(scr, base - i, 8, row, col("red" if self.dead else "blue", True))
        if self.dead:
            msg = "  build failed! press space to try again  "
            put(scr, top + height // 2 - 2, (width - len(msg)) // 2, msg, col("red", True) | curses.A_REVERSE)


# ── watch screen ─────────────────────────────────────────────────────────────
def celebrate(scr, inst, title):
    h, w = scr.getmaxyx()
    snow = Snow(h, w, 0.06)
    scr.nodelay(True)
    start = last = time.time()
    while True:
        now = time.time()
        snow.step(now - last)
        last = now
        scr.erase()
        snow.draw(scr)
        y0 = h // 2 - 5
        for i, line in enumerate(LOGO):
            put(scr, y0 + i, (w - len(line)) // 2, line, col("green" if (i + int((now - start) * 4)) % 2 else "teal", True))
        msg = f"✔  {title} — done in {inst.elapsed()}"
        put(scr, y0 + 6, (w - len(msg)) // 2, msg, col("green", True))
        hint = "press Enter to continue"
        put(scr, y0 + 8, (w - len(hint)) // 2, hint, col("dim"))
        scr.refresh()
        if scr.getch() in (10, 13, curses.KEY_ENTER, ord("q")):
            return
        time.sleep(1 / 30)


def watch(scr, args):
    curses.curs_set(0)
    scr.nodelay(True)
    scr.keypad(True)
    init_colors()
    inst = Install(args.log, args.done, args.total)
    best = 0
    hs_file = "/tmp/nexo-dash.best"
    try:
        best = int(open(hs_file).read())
    except (OSError, ValueError):
        pass
    game = Dash(best)
    mode = "log"
    last = time.time()
    h, w = scr.getmaxyx()
    snow = Snow(3, w, 0.05)
    while True:
        now = time.time()
        dt = min(0.05, now - last)
        last = now
        inst.poll()
        key = scr.getch()
        while key != -1:
            if key == curses.KEY_RESIZE:
                h, w = scr.getmaxyx()
                snow = Snow(3, w, 0.05)
            elif key in (ord("g"), ord("G")) and mode == "log":
                mode = "game"
            elif key in (ord("l"), ord("L"), 27) and mode == "game":
                mode = "log"
            elif mode == "game" and key in (ord(" "), curses.KEY_UP, ord("w"), ord("k")):
                game.jump()
            elif mode == "game" and key in (curses.KEY_DOWN, ord("s"), ord("j")):
                game.duck()
            elif key in (10, 13, curses.KEY_ENTER) and inst.rc is not None:
                if inst.rc == 0:
                    celebrate(scr, inst, args.title)
                return inst.rc
            key = scr.getch()

        scr.erase()
        if h < 20 or w < 70:
            put(scr, 0, 0, f"Make the terminal bigger (70x20). {int(inst.fraction * 100)}% — {inst.phase}", col("yellow"))
            scr.refresh()
            time.sleep(0.2)
            continue
        header(scr, w, args.title, inst)
        snow.step(dt)
        snow.draw(scr, top=1)
        draw_progress(scr, 3, w, inst, now)

        top = 6
        area_h = h - top - 2
        if mode == "game":
            game.step(dt, w)
            game.draw(scr, top, area_h, w)
            if game.best > best:
                best = game.best
                try:
                    open(hs_file, "w").write(str(best))
                except OSError:
                    pass
            if inst.rc is not None:
                msg = " install finished — press Enter " if inst.rc == 0 else " install FAILED — press L for the log "
                put(scr, top + 2, (w - len(msg)) // 2, msg, col("green" if inst.rc == 0 else "red", True) | curses.A_REVERSE)
        else:
            put(scr, top, 2, "── log " + "─" * (w - 10), col("dim"))
            visible = inst.lines[-(area_h - 1):]
            for i, line in enumerate(visible):
                c = "red" if re.search(r"\berror\b", line, re.I) else "dim"
                put(scr, top + 1 + i, 2, line[: w - 4], col(c))

        # footer
        if inst.rc is None:
            foot = "  G play Dependency Dash while you wait   L log  " if mode == "log" else "  L back to the log  "
            put(scr, h - 1, 0, foot.ljust(w), col("mauve") | curses.A_REVERSE)
        elif inst.rc == 0:
            put(scr, h - 1, 0, "  ✔ Installed — press Enter to continue".ljust(w), col("green", True) | curses.A_REVERSE)
        else:
            put(scr, h - 1, 0, f"  ✘ Failed (exit {inst.rc}) — press Enter".ljust(w), col("red", True) | curses.A_REVERSE)
        scr.refresh()
        time.sleep(1 / 30)


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("intro")
    wa = sub.add_parser("watch")
    wa.add_argument("--log", required=True)
    wa.add_argument("--done", required=True)
    wa.add_argument("--total", type=int, default=0)
    wa.add_argument("--title", default="Installing")
    args = ap.parse_args()
    os.environ.setdefault("ESCDELAY", "25")
    if args.cmd == "intro":
        return curses.wrapper(intro)
    return curses.wrapper(watch, args)


if __name__ == "__main__":
    sys.exit(main() or 0)
