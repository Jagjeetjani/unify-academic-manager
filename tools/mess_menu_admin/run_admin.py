#!/usr/bin/env python3
"""Zero-dependency local Admin Studio for Unify's weekly Hostel Mess menu.

Serves http://127.0.0.1:8787 and publishes validated `mess_menu.json` straight
to the public feed repository (`Jagjeetjani/unify-mess-menu`) so iPhone/Android
clients can pull updates live without any GitHub token.
"""

from __future__ import annotations

import datetime as dt
import json
import os
import re
import subprocess
import threading
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HOST = "127.0.0.1"
PORT = 8787

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent.parent
CONFIG_MENU_PATH = REPO_ROOT / "config" / "mess_menu.json"
ASSET_MENU_PATH = REPO_ROOT / "apps" / "mobile" / "assets" / "mess_menu.json"
INDEX_HTML_PATH = SCRIPT_DIR / "index.html"
PUBLISH_REPO_DIR = SCRIPT_DIR / ".publish_repo"
PUBLIC_REPO_URL = "https://github.com/Jagjeetjani/unify-mess-menu.git"
LIVE_RAW_URL = (
    "https://raw.githubusercontent.com/Jagjeetjani/unify-mess-menu/main/mess_menu.json"
)

WEEKDAYS = [
    "monday",
    "tuesday",
    "wednesday",
    "thursday",
    "friday",
    "saturday",
    "sunday",
]
MEALS = ["breakfast", "lunch", "snacks", "dinner"]
TIME_RE = re.compile(r"^([01]\d|2[0-3]):([0-5]\d)$")


def _default_timings(weekend: bool = False) -> dict[str, dict[str, str]]:
    return {
        "breakfast": {
            "start": "08:00" if weekend else "07:30",
            "end": "10:00" if weekend else "09:30",
        },
        "lunch": {
            "start": "12:30" if weekend else "12:00",
            "end": "14:30",
        },
        "snacks": {"start": "16:30", "end": "18:00"},
        "dinner": {"start": "19:30", "end": "21:30"},
    }


def _validate_timings_map(raw: object, fallback: dict[str, dict[str, str]]) -> dict[str, dict[str, str]]:
    out: dict[str, dict[str, str]] = {}
    if not isinstance(raw, dict):
        return fallback
    for meal in MEALS:
        entry = raw.get(meal)
        if not isinstance(entry, dict):
            out[meal] = dict(fallback[meal])
            continue
        start = str(entry.get("start", "")).strip()
        end = str(entry.get("end", "")).strip()
        if not TIME_RE.match(start) or not TIME_RE.match(end):
            raise ValueError(f"Invalid timing format for {meal}: {start} - {end} (use HH:mm)")
        sh, sm = map(int, start.split(":"))
        eh, em = map(int, end.split(":"))
        if (eh * 60 + em) <= (sh * 60 + sm):
            raise ValueError(f"End time must be after start time for {meal}: {start} - {end}")
        out[meal] = {"start": start, "end": end}
    return out


def validate_and_normalize_menu(raw: dict) -> dict:
    if not isinstance(raw, dict):
        raise ValueError("Menu payload must be a JSON object.")
    week_of = str(raw.get("weekOf", "")).strip()
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", week_of):
        raise ValueError("weekOf must be formatted as YYYY-MM-DD.")
    notice = str(raw.get("notice", "")).strip()
    days_raw = raw.get("days")
    if not isinstance(days_raw, dict):
        raise ValueError("Missing 'days' object.")

    days_out: dict[str, dict[str, object]] = {}
    has_any = False
    for day in WEEKDAYS:
        d_raw = days_raw.get(day, {})
        if not isinstance(d_raw, dict):
            d_raw = {}
        day_meals: dict[str, object] = {}
        for meal in MEALS:
            val = d_raw.get(meal, "")
            if isinstance(val, dict):
                boys = str(val.get("boys", "")).strip()
                girls = str(val.get("girls", "")).strip()
                if boys and girls:
                    if boys.lower() == girls.lower():
                        day_meals[meal] = boys
                    else:
                        day_meals[meal] = {"boys": boys, "girls": girls}
                    has_any = True
                elif boys:
                    day_meals[meal] = boys
                    has_any = True
                elif girls:
                    day_meals[meal] = girls
                    has_any = True
                else:
                    day_meals[meal] = ""
            else:
                text = str(val or "").strip()
                day_meals[meal] = text
                if text:
                    has_any = True
        days_out[day] = day_meals

    if not has_any:
        raise ValueError("Please enter at least one meal before saving.")

    now_iso = dt.datetime.now().astimezone().isoformat(timespec="seconds")
    return {
        "version": 1,
        "weekOf": week_of,
        "updatedAt": now_iso,
        "notice": notice,
        "timings": _validate_timings_map(raw.get("timings"), _default_timings(False)),
        "weekendTimings": _validate_timings_map(
            raw.get("weekendTimings"), _default_timings(True)
        ),
        "days": days_out,
    }


def save_local_files(menu: dict) -> None:
    payload = json.dumps(menu, indent=2, ensure_ascii=False) + "\n"
    CONFIG_MENU_PATH.parent.mkdir(parents=True, exist_ok=True)
    CONFIG_MENU_PATH.write_text(payload, encoding="utf-8")
    if ASSET_MENU_PATH.parent.exists():
        ASSET_MENU_PATH.write_text(payload, encoding="utf-8")


def _run_cmd(cmd: list[str], cwd: Path) -> str:
    proc = subprocess.run(
        cmd,
        cwd=str(cwd),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        timeout=60,
    )
    combined = (proc.stdout or "") + (proc.stderr or "")
    if proc.returncode != 0:
        raise RuntimeError(f"Command {' '.join(cmd)} failed:\n{combined.strip()}")
    return combined.strip()


def publish_to_github(menu: dict) -> str:
    logs: list[str] = []
    save_local_files(menu)
    logs.append(f"Saved local {CONFIG_MENU_PATH.relative_to(REPO_ROOT)} & asset fallback.")

    if not (PUBLISH_REPO_DIR / ".git").exists():
        PUBLISH_REPO_DIR.parent.mkdir(parents=True, exist_ok=True)
        logs.append(_run_cmd(["git", "clone", PUBLIC_REPO_URL, str(PUBLISH_REPO_DIR)], SCRIPT_DIR))
    else:
        logs.append(_run_cmd(["git", "pull", "--ff-only", "origin", "main"], PUBLISH_REPO_DIR))

    # Ensure repo-local commit identity exists even on machines without global git user config.
    for key, fallback in (("user.name", "Unify Menu Studio"), ("user.email", "menu@unify.local")):
        try:
            existing = _run_cmd(["git", "config", "--local", key], PUBLISH_REPO_DIR)
        except RuntimeError:
            existing = ""
        if not existing:
            try:
                inherited = _run_cmd(["git", "config", "--local", key], REPO_ROOT)
            except RuntimeError:
                inherited = ""
            _run_cmd(["git", "config", "--local", key, inherited or fallback], PUBLISH_REPO_DIR)

    target = PUBLISH_REPO_DIR / "mess_menu.json"
    target.write_text(json.dumps(menu, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    _run_cmd(["git", "add", "mess_menu.json"], PUBLISH_REPO_DIR)
    status = _run_cmd(["git", "status", "--porcelain"], PUBLISH_REPO_DIR)
    if not status.strip():
        logs.append("No changes detected — remote feed already matches.")
        return "\n".join(line for line in logs if line)

    msg = f"chore(mess): update weekly menu for {menu['weekOf']}"
    logs.append(_run_cmd(["git", "commit", "-m", msg], PUBLISH_REPO_DIR))
    logs.append(_run_cmd(["git", "push", "origin", "main"], PUBLISH_REPO_DIR))
    logs.append(f"Published live! Feed URL: {LIVE_RAW_URL}")
    return "\n".join(line for line in logs if line)


class AdminHandler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args) -> None:  # noqa: A002
        return

    def _send_json(self, status: int, body: dict) -> None:
        raw = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _read_json_body(self) -> dict:
        length = int(self.headers.get("Content-Length", "0") or "0")
        raw = self.rfile.read(length).decode("utf-8") if length > 0 else "{}"
        return json.loads(raw)

    def do_GET(self) -> None:  # noqa: N802
        if self.path == "/" or self.path.startswith("/?"):
            html = INDEX_HTML_PATH.read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(html)))
            self.end_headers()
            self.wfile.write(html)
            return

        if self.path == "/api/menu":
            src = CONFIG_MENU_PATH if CONFIG_MENU_PATH.exists() else ASSET_MENU_PATH
            if src.exists():
                data = json.loads(src.read_text(encoding="utf-8"))
                self._send_json(200, {"ok": True, "menu": data, "liveUrl": LIVE_RAW_URL})
                return
            self._send_json(404, {"ok": False, "error": "mess_menu.json not found"})
            return

        self._send_json(404, {"ok": False, "error": "Not found"})

    def do_POST(self) -> None:  # noqa: N802
        try:
            if self.path == "/api/load-live":
                bust = int(dt.datetime.now().timestamp() * 1000)
                req = urllib.request.Request(
                    f"{LIVE_RAW_URL}?t={bust}",
                    headers={"Accept": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=10) as res:
                    data = json.loads(res.read().decode("utf-8"))
                self._send_json(200, {"ok": True, "menu": data})
                return

            if self.path == "/api/save":
                payload = self._read_json_body()
                normalized = validate_and_normalize_menu(payload)
                save_local_files(normalized)
                self._send_json(
                    200,
                    {
                        "ok": True,
                        "menu": normalized,
                        "log": f"Saved locally to {CONFIG_MENU_PATH} and {ASSET_MENU_PATH}.",
                    },
                )
                return

            if self.path == "/api/publish":
                payload = self._read_json_body()
                normalized = validate_and_normalize_menu(payload)
                log = publish_to_github(normalized)
                self._send_json(
                    200,
                    {"ok": True, "menu": normalized, "log": log, "liveUrl": LIVE_RAW_URL},
                )
                return

            self._send_json(404, {"ok": False, "error": "Not found"})
        except Exception as exc:
            self._send_json(400, {"ok": False, "error": str(exc)})


def main() -> None:
    server = ThreadingHTTPServer((HOST, PORT), AdminHandler)
    url = f"http://{HOST}:{PORT}"
    print(f"Unify Admin Mess Menu Studio running at {url}")
    print("Press Ctrl+C to stop.")
    if os.environ.get("UNIFY_NO_BROWSER") != "1":
        threading.Timer(0.6, lambda: webbrowser.open(url)).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopping studio.")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
