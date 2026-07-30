#!/usr/bin/env python3
"""Waybar module: local coding plan/usage status for Claude Code and Codex.

Read-only. Parses local session JSONL logs only; never emits prompts,
code contents, repo names, emails, or credential values.

Modes:
  (default)  print one Waybar JSON object
  --menu     open a rofi dropdown with detailed rows
  --plain    print a plain-text summary for debugging
  --quickshell  print structured JSON for the Quickshell popup
"""

import argparse
import glob
import json
import math
import os
import subprocess
import time
import urllib.error
import urllib.request
from datetime import datetime, timedelta
from pathlib import Path

HOME = Path.home()
CODEX_SESSIONS = HOME / ".codex" / "sessions"
CLAUDE_PROJECTS = HOME / ".claude" / "projects"
CLAUDE_CREDENTIALS = HOME / ".claude" / ".credentials.json"
CACHE_DIR = HOME / ".cache" / "waybar-coding-usage"
CACHE_FILE = CACHE_DIR / "state.json"
CACHE_TTL_SECONDS = 120
CLAUDE_USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
ICON = "\U000f06a9"  # 󰚩 nf-md-robot
MAX_NEWEST_FILES = 1


def local_midnight_epoch():
    now = datetime.now()
    return datetime(now.year, now.month, now.day).timestamp()


def ts_epoch(ts):
    if not isinstance(ts, str):
        return None
    try:
        return datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp()
    except ValueError:
        return None


def today_str():
    return datetime.now().strftime("%Y-%m-%d")


def fmt_tokens(n):
    n = num(n)
    if n is None:
        return "??"
    if n >= 1_000_000:
        return f"{n / 1_000_000:.1f}M"
    if n >= 1_000:
        return f"{n / 1_000:.1f}k"
    return str(n)


def num(value):
    """Return a finite numeric log value, or None for missing/malformed data."""
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, (int, float)) and math.isfinite(value) and 0 <= value <= 1_000_000_000_000:
        return value
    return None


def obj(value):
    """Return a dict log value, or an empty dict for malformed data."""
    return value if isinstance(value, dict) else {}


def sanitize_plan(value):
    """Allowlist short subscription labels before displaying them."""
    if not isinstance(value, str):
        return None
    cleaned = value.strip()[:24]
    if not cleaned:
        return None
    allowed = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _+-.")
    if any(ch not in allowed for ch in cleaned):
        return None
    lowered = cleaned.lower()
    known = {"free", "plus", "pro", "team", "enterprise", "max", "unknown"}
    if lowered in known:
        return lowered
    return None


def fmt_reset(epoch):
    epoch = num(epoch)
    if not epoch:
        return "unknown"
    try:
        dt = datetime.fromtimestamp(epoch)
    except (TypeError, ValueError, OSError, OverflowError):
        return "unknown"
    label = dt.strftime("%b %d %H:%M")
    if epoch < time.time():
        label += " (stale)"
    return label


def is_running(name):
    try:
        return subprocess.run(
            ["pgrep", "-x", name],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ).returncode == 0
    except OSError:
        return False


def claude_candidate_jsonl(since_mtime):
    """Return Claude project JSONL candidates without unbounded recursion.

    Claude Code project logs are normally ~/.claude/projects/<project>/*.jsonl.
    Inspect that one known depth only, and rely on the cache to avoid repeated
    scans on every Waybar tick.
    """
    if not CLAUDE_PROJECTS.is_dir():
        return [], []
    files = []
    for path in glob.iglob(str(CLAUDE_PROJECTS / "*" / "*.jsonl")):
        try:
            mtime = os.path.getmtime(path)
        except OSError:
            continue
        files.append((mtime, path))
    files.sort(reverse=True)
    recent = [(m, p) for m, p in files if m >= since_mtime]
    return recent, files[:MAX_NEWEST_FILES]


def codex_candidate_jsonl(since_mtime):
    """Return Codex candidates without recursively scanning full history.

    Codex stores sessions under ~/.codex/sessions/YYYY/MM/DD/*.jsonl. For
    today's totals, inspect recent date directories so long sessions that cross
    midnight are counted when their file is appended after local midnight. For quota
    metadata, walk date directories newest-first and stop at the first JSONL
    file found.
    """
    if not CODEX_SESSIONS.is_dir():
        return [], []
    now = datetime.now()
    recent = []
    for offset in range(8):
        day = now - timedelta(days=offset)
        day_dir = CODEX_SESSIONS / f"{day.year:04d}" / f"{day.month:02d}" / f"{day.day:02d}"
        if not day_dir.is_dir():
            continue
        for path in glob.iglob(str(day_dir / "*.jsonl")):
            try:
                mtime = os.path.getmtime(path)
            except OSError:
                continue
            if mtime >= since_mtime:
                recent.append((mtime, path))
    recent.sort(reverse=True)

    newest = []
    for year_dir in sorted(CODEX_SESSIONS.glob("[0-9][0-9][0-9][0-9]"), reverse=True):
        if not year_dir.is_dir():
            continue
        for month_dir in sorted(year_dir.glob("[0-9][0-9]"), reverse=True):
            if not month_dir.is_dir():
                continue
            for day_dir in sorted(month_dir.glob("[0-9][0-9]"), reverse=True):
                if not day_dir.is_dir():
                    continue
                day_files = []
                for path in glob.iglob(str(day_dir / "*.jsonl")):
                    try:
                        day_files.append((os.path.getmtime(path), path))
                    except OSError:
                        continue
                if day_files:
                    newest = sorted(day_files, reverse=True)[:MAX_NEWEST_FILES]
                    return recent, newest
    return recent, newest


def load_cache():
    try:
        dir_st = CACHE_DIR.stat()
        if dir_st.st_uid != os.getuid() or dir_st.st_mode & 0o077 or not CACHE_DIR.is_dir():
            return None
        st = CACHE_FILE.stat()
        if st.st_uid != os.getuid() or st.st_mode & 0o077:
            return None
        if time.time() - st.st_mtime > CACHE_TTL_SECONDS:
            return None
        with open(CACHE_FILE, "r") as fh:
            cached = json.load(fh)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError, ValueError):
        return None
    if not isinstance(cached, dict):
        return None
    if cached.get("date") != today_str():
        return None
    claude_raw = cached.get("claude")
    codex_raw = cached.get("codex")
    if not isinstance(claude_raw, dict) or not isinstance(codex_raw, dict):
        return None
    claude = {
        "tokens_today": num(claude_raw.get("tokens_today")),
        "output_today": num(claude_raw.get("output_today")),
        "plan": sanitize_plan(claude_raw.get("plan")),
        "primary": None,
        "secondary": None,
        "active": is_running("claude"),
    }
    codex = {
        "tokens_today": num(codex_raw.get("tokens_today")),
        "plan": sanitize_plan(codex_raw.get("plan")),
        "primary": None,
        "secondary": None,
        "active": is_running("codex"),
    }
    for target, source in ((claude, claude_raw), (codex, codex_raw)):
        for key in ("primary", "secondary"):
            win = obj(source.get(key))
            if win:
                target[key] = {
                    "used_percent": num(win.get("used_percent")),
                    "window_minutes": num(win.get("window_minutes")),
                    "resets_at": num(win.get("resets_at")),
                }
    return claude, codex


def save_cache(claude, codex):
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        os.chmod(CACHE_DIR, 0o700)
        tmp = CACHE_FILE.with_suffix(".tmp")
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w") as fh:
            json.dump({"date": today_str(), "claude": claude, "codex": codex}, fh, allow_nan=False)
        os.chmod(tmp, 0o600)
        os.replace(tmp, CACHE_FILE)
        os.chmod(CACHE_FILE, 0o600)
    except OSError:
        pass


def ts_is_today(ts, today):
    # Timestamps are UTC ISO strings; convert to local date.
    if not isinstance(ts, str):
        return False
    try:
        dt = datetime.fromisoformat(ts.replace("Z", "+00:00"))
    except ValueError:
        return False
    return dt.astimezone().strftime("%Y-%m-%d") == today


def collect_codex():
    data = {
        "tokens_today": None,
        "plan": None,
        "primary": None,
        "secondary": None,
        "active": is_running("codex"),
    }
    today = today_str()
    today_files, newest = codex_candidate_jsonl(local_midnight_epoch())
    total = 0
    saw_usage = False
    scan = list(today_files)
    for item in newest:
        if item not in scan:
            scan.append(item)
    latest_limits = (None, None)  # (timestamp string, rate_limits dict)
    seen_usage = {}
    for _mtime, path in scan:
        try:
            with open(path, "r", errors="replace") as fh:
                for line in fh:
                    if '"token_count"' not in line:
                        continue
                    try:
                        rec = json.loads(line)
                    except (json.JSONDecodeError, ValueError):
                        continue
                    if not isinstance(rec, dict) or rec.get("type") != "event_msg":
                        continue
                    payload = obj(rec.get("payload"))
                    if payload.get("type") != "token_count":
                        continue
                    ts = rec.get("timestamp")
                    info = obj(payload.get("info"))
                    last = obj(info.get("last_token_usage"))
                    usage_key = (
                        path,
                        num(last.get("input_tokens")),
                        num(last.get("cached_input_tokens")),
                        num(last.get("output_tokens")),
                        num(last.get("reasoning_output_tokens")),
                        num(last.get("total_tokens")),
                    )
                    event_time = ts_epoch(ts)
                    prev_time = seen_usage.get(usage_key)
                    if event_time is not None and prev_time is not None and event_time - prev_time <= 5:
                        continue
                    if event_time is not None:
                        seen_usage[usage_key] = event_time
                    if ts_is_today(ts, today):
                        total = min(total + (num(last.get("total_tokens")) or 0), 1_000_000_000_000)
                        saw_usage = True
                    limits = payload.get("rate_limits")
                    if isinstance(limits, dict) and isinstance(ts, str):
                        prev_ts = latest_limits[0]
                        if prev_ts is None or ts > prev_ts:
                            latest_limits = (ts, limits)
        except OSError:
            continue
    if saw_usage:
        data["tokens_today"] = total
    elif today_files:
        data["tokens_today"] = 0
    limits = latest_limits[1]
    if isinstance(limits, dict):
        data["plan"] = sanitize_plan(limits.get("plan_type"))
        for key in ("primary", "secondary"):
            win = limits.get(key)
            if isinstance(win, dict):
                data[key] = {
                    "used_percent": num(win.get("used_percent")),
                    "window_minutes": num(win.get("window_minutes")),
                    "resets_at": num(win.get("resets_at")),
                }
    return data


def collect_claude():
    data = {
        "tokens_today": None,
        "output_today": None,
        "plan": None,
        "primary": None,
        "secondary": None,
        "active": is_running("claude"),
    }
    today = today_str()
    today_files, _ = claude_candidate_jsonl(local_midnight_epoch())
    total = 0
    output = 0
    saw_usage = False
    seen_usage = {}
    for _mtime, path in today_files:
        try:
            with open(path, "r", errors="replace") as fh:
                for line in fh:
                    if '"usage"' not in line:
                        continue
                    try:
                        rec = json.loads(line)
                    except (json.JSONDecodeError, ValueError):
                        continue
                    if not isinstance(rec, dict) or rec.get("type") != "assistant":
                        continue
                    if not ts_is_today(rec.get("timestamp"), today):
                        continue
                    usage = obj(obj(rec.get("message")).get("usage"))
                    if not usage:
                        continue
                    usage_key = (
                        path,
                        num(usage.get("input_tokens")),
                        num(usage.get("output_tokens")),
                        num(usage.get("cache_creation_input_tokens")),
                        num(usage.get("cache_read_input_tokens")),
                    )
                    event_time = ts_epoch(rec.get("timestamp"))
                    prev_time = seen_usage.get(usage_key)
                    if event_time is not None and prev_time is not None and event_time - prev_time <= 5:
                        continue
                    if event_time is not None:
                        seen_usage[usage_key] = event_time
                    total = min(total + (
                        (num(usage.get("input_tokens")) or 0)
                        + (num(usage.get("output_tokens")) or 0)
                        + (num(usage.get("cache_creation_input_tokens")) or 0)
                        + (num(usage.get("cache_read_input_tokens")) or 0)
                    ), 1_000_000_000_000)
                    output = min(output + (num(usage.get("output_tokens")) or 0), 1_000_000_000_000)
                    saw_usage = True
        except OSError:
            continue
    if saw_usage:
        data["tokens_today"] = total
        data["output_today"] = output
    elif today_files:
        data["tokens_today"] = 0
        data["output_today"] = 0

    try:
        st = CLAUDE_CREDENTIALS.stat()
        if st.st_uid != os.getuid() or st.st_mode & 0o077:
            return data
        with open(CLAUDE_CREDENTIALS, "r") as fh:
            oauth = obj(obj(json.load(fh)).get("claudeAiOauth"))
        token = oauth.get("accessToken")
        data["plan"] = sanitize_plan(oauth.get("subscriptionType"))
        if not isinstance(token, str) or not token:
            return data
        request = urllib.request.Request(
            CLAUDE_USAGE_URL,
            headers={
                "Authorization": f"Bearer {token}",
                "anthropic-beta": "oauth-2025-04-20",
                "Content-Type": "application/json",
            },
        )
        with urllib.request.urlopen(request, timeout=8) as response:
            limits = obj(json.load(response))
        for target, source, minutes in (
            ("primary", "five_hour", 300),
            ("secondary", "seven_day", 10080),
        ):
            window = obj(limits.get(source))
            if window:
                data[target] = {
                    "used_percent": num(window.get("utilization")),
                    "window_minutes": minutes,
                    "resets_at": ts_epoch(window.get("resets_at")),
                }
    except (OSError, ValueError, json.JSONDecodeError, urllib.error.URLError):
        pass
    return data


def window_label(minutes):
    minutes = num(minutes)
    if not minutes:
        return "window"
    if minutes % 10080 == 0:
        return f"{minutes // 10080}w window"
    if minutes % 1440 == 0:
        return f"{minutes // 1440}d window"
    if minutes % 60 == 0:
        return f"{minutes // 60}h window"
    return f"{minutes}m window"


def pct(value):
    value = num(value)
    if value is None:
        return "??%"
    return f"{value:.0f}%"


def summarize(claude, codex):
    lines = []
    state = "active" if claude["active"] else "idle"
    parts = [
        f"Claude Code: {state}, plan {claude['plan'] or '??'}, "
        f"today {fmt_tokens(claude['tokens_today'])} tok"
    ]
    if claude["primary"]:
        parts.append(f"{pct(claude['primary']['used_percent'])} of 5h window")
    lines.append(", ".join(parts))
    state = "active" if codex["active"] else "idle"
    plan = codex["plan"] or "??"
    parts = [f"Codex: {state}, plan {plan}, today {fmt_tokens(codex['tokens_today'])} tok"]
    prim = codex["primary"]
    if prim:
        parts.append(f"{pct(prim['used_percent'])} of {window_label(prim['window_minutes'])}")
    lines.append(", ".join(parts))
    return lines


def detail_rows(claude, codex):
    rows = ["-- Claude Code --"]
    rows.append(f"status: {'active' if claude['active'] else 'idle'}")
    rows.append(f"plan: {claude['plan'] or 'unknown'}")
    rows.append(f"today tokens (incl. cache): {fmt_tokens(claude['tokens_today'])}")
    rows.append(f"today output tokens: {fmt_tokens(claude['output_today'])}")
    for name, win in (("primary", claude["primary"]), ("secondary", claude["secondary"])):
        if win:
            rows.append(
                f"{name} {window_label(win['window_minutes'])}: "
                f"{pct(win['used_percent'])} used, resets {fmt_reset(win['resets_at'])}"
            )
    rows.append("-- Codex --")
    rows.append(f"status: {'active' if codex['active'] else 'idle'}")
    rows.append(f"plan: {codex['plan'] or 'unknown'}")
    rows.append(f"today tokens: {fmt_tokens(codex['tokens_today'])}")
    for name, win in (("primary", codex["primary"]), ("secondary", codex["secondary"])):
        if win:
            rows.append(
                f"{name} {window_label(win['window_minutes'])}: "
                f"{pct(win['used_percent'])} used, resets {fmt_reset(win['resets_at'])}"
            )
        else:
            rows.append(f"{name} window: unknown")
    return rows


def waybar_output(claude, codex):
    have_data = claude["tokens_today"] is not None or codex["tokens_today"] is not None
    if claude["active"] or codex["active"]:
        cls = "active"
    elif have_data:
        cls = "idle"
    else:
        cls = "unknown"
    tooltip = "Coding usage\n" + "\n".join(summarize(claude, codex)) + "\nClick for details"
    print(json.dumps({"text": ICON, "tooltip": tooltip, "class": cls, "alt": "coding-usage"}))


def quickshell_output(claude, codex):
    """Emit only allowlisted usage fields needed by the local shell UI."""
    print(json.dumps({
        "claude": {
            "active": claude["active"],
            "plan": claude["plan"],
            "tokens_today": claude["tokens_today"],
            "output_today": claude["output_today"],
            "primary": claude["primary"],
            "secondary": claude["secondary"],
        },
        "codex": {
            "active": codex["active"],
            "plan": codex["plan"],
            "tokens_today": codex["tokens_today"],
            "primary": codex["primary"],
            "secondary": codex["secondary"],
        },
    }, allow_nan=False))


def run_menu(claude, codex):
    rows = detail_rows(claude, codex)
    try:
        subprocess.run(
            ["rofi", "-dmenu", "-i", "-p", "coding usage", "-no-custom",
             "-l", str(len(rows))],
            input="\n".join(rows),
            text=True,
            stdout=subprocess.DEVNULL,
        )
    except OSError:
        print("\n".join(rows))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--menu", action="store_true", help="open rofi dropdown")
    mode.add_argument("--plain", action="store_true", help="print plain-text summary")
    mode.add_argument("--quickshell", action="store_true", help="print structured JSON for Quickshell")
    parser.add_argument("--refresh", action="store_true", help="bypass the short-lived usage cache")
    args = parser.parse_args()

    cached = load_cache()
    if cached and not args.refresh:
        claude, codex = cached
    else:
        claude = collect_claude()
        codex = collect_codex()
        save_cache(claude, codex)

    if args.menu:
        run_menu(claude, codex)
    elif args.plain:
        print("\n".join(detail_rows(claude, codex)))
    elif args.quickshell:
        quickshell_output(claude, codex)
    else:
        waybar_output(claude, codex)


if __name__ == "__main__":
    main()
