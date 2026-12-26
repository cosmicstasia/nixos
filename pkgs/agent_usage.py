"""Collect coding-agent usage, limits and spend into one JSON document.

Providers covered without needing new credentials:
  * Claude Code  - local transcripts (~/.claude/projects) and, when a local
                   OAuth sign-in exists, Anthropic's usage endpoint.
  * Codex        - local rollout sessions (~/.codex/sessions), including any
                   rate-limit windows the CLI recorded in its own events.
  * OpenCode     - the local OpenCode SQLite store (read-only) and the
                   OpenCode Go usage endpoint when a local key exists.
  * OpenRouter   - local OpenRouter sessions, plus /key and /credits when an
                   API or management key is present in the environment or a
                   supported local auth file.

Credential values are only ever held in memory and sent to their provider's
own API over HTTPS; they are never printed, logged or written anywhere.
Every provider fails soft: missing tools/config yield "not_configured" and an
empty data set rather than an error, and the command always emits valid JSON.
"""
from __future__ import annotations

import datetime as dt
import json
import math
import os
import shutil
import sqlite3
import ssl
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 1
USER_AGENT = "dotfiles-agent-usage/1.0"


# ---------------------------------------------------------------- utilities

def now_ms() -> int:
    return int(dt.datetime.now(dt.timezone.utc).timestamp() * 1000)


def iso_utc(ms: int | None = None) -> str:
    value = dt.datetime.now(dt.timezone.utc) if ms is None else dt.datetime.fromtimestamp(ms / 1000, dt.timezone.utc)
    return value.isoformat(timespec="seconds")


def today_key() -> str:
    return dt.datetime.now().astimezone().date().isoformat()


def local_day(ms: int | None) -> str:
    if ms is None or ms <= 0:
        return today_key()
    try:
        return dt.datetime.fromtimestamp(ms / 1000).astimezone().date().isoformat()
    except (OverflowError, OSError, ValueError):
        return today_key()


def parse_ms(value: Any) -> int | None:
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        n = float(value)
        if not math.isfinite(n) or n <= 0:
            return None
        return int(n if n >= 1e11 else n * 1000)
    text = str(value).strip()
    if not text:
        return None
    if text.isdigit():
        return parse_ms(int(text))
    try:
        parsed = dt.datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=dt.timezone.utc)
    return int(parsed.timestamp() * 1000)


def iso_from_epoch_seconds(value: Any) -> str:
    n = parse_number(value)
    if n is None or n <= 0:
        return ""
    try:
        return dt.datetime.fromtimestamp(n, dt.timezone.utc).isoformat(timespec="seconds")
    except (OverflowError, OSError, ValueError):
        return ""


def parse_number(value: Any) -> float | None:
    if isinstance(value, bool) or value is None:
        return None
    try:
        n = float(value)
    except (TypeError, ValueError):
        return None
    return n if math.isfinite(n) else None


def token_count(value: Any) -> int:
    n = parse_number(value)
    if n is None or n <= 0:
        return 0
    return int(n)


def money(value: Any) -> float:
    n = parse_number(value)
    if n is None or n < 0:
        return 0.0
    return n


def round_money(value: float) -> float:
    return round(max(0.0, value), 6)


def read_json(path: Path) -> Any:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as handle:
            return json.load(handle)
    except Exception:
        return {}


def config_home() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))


def data_home() -> Path:
    return Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local" / "share"))


def new_bucket() -> dict[str, Any]:
    return {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "total": 0, "costUsd": 0.0}


def add_bucket(daily: dict[str, dict[str, Any]], day: str, input_tokens: int = 0,
               output_tokens: int = 0, cache_read: int = 0, cache_write: int = 0,
               cost: float = 0.0) -> None:
    inp = max(0, int(input_tokens))
    out = max(0, int(output_tokens))
    cr = max(0, int(cache_read))
    cw = max(0, int(cache_write))
    total = inp + out + cr + cw
    if total == 0 and cost <= 0:
        return
    bucket = daily.setdefault(day or today_key(), new_bucket())
    bucket["input"] += inp
    bucket["output"] += out
    bucket["cacheRead"] += cr
    bucket["cacheWrite"] += cw
    bucket["total"] += total
    bucket["costUsd"] += max(0.0, cost)


def empty_usage_summary() -> dict[str, Any]:
    return {
        "todayTokens": 0, "weekTokens": 0, "monthTokens": 0, "totalTokens": 0,
        "today": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "total": 0},
        "week": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "total": 0},
        "month": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "total": 0},
        "total": {"input": 0, "output": 0, "cacheRead": 0, "cacheWrite": 0, "total": 0},
    }


def _tokens_only(bucket: dict[str, Any]) -> dict[str, int]:
    return {
        "input": int(bucket["input"]),
        "output": int(bucket["output"]),
        "cacheRead": int(bucket["cacheRead"]),
        "cacheWrite": int(bucket["cacheWrite"]),
        "total": int(bucket["total"]),
    }


def summarize_usage(daily: dict[str, dict[str, Any]]) -> tuple[dict[str, Any], dict[str, Any]]:
    today = dt.datetime.now().astimezone().date()
    week_start = today - dt.timedelta(days=6)
    month_start = today - dt.timedelta(days=29)
    windows = {
        "today": new_bucket(),
        "week": new_bucket(),
        "month": new_bucket(),
        "total": new_bucket(),
    }
    for day_key, bucket in daily.items():
        try:
            day = dt.date.fromisoformat(day_key)
        except ValueError:
            day = today
        for name in ("total",):
            windows[name]["input"] += bucket["input"]
            windows[name]["output"] += bucket["output"]
            windows[name]["cacheRead"] += bucket["cacheRead"]
            windows[name]["cacheWrite"] += bucket["cacheWrite"]
            windows[name]["total"] += bucket["total"]
            windows[name]["costUsd"] += bucket["costUsd"]
        if month_start <= day <= today:
            for name in ("month",):
                windows[name]["input"] += bucket["input"]
                windows[name]["output"] += bucket["output"]
                windows[name]["cacheRead"] += bucket["cacheRead"]
                windows[name]["cacheWrite"] += bucket["cacheWrite"]
                windows[name]["total"] += bucket["total"]
                windows[name]["costUsd"] += bucket["costUsd"]
        if week_start <= day <= today:
            for name in ("week",):
                windows[name]["input"] += bucket["input"]
                windows[name]["output"] += bucket["output"]
                windows[name]["cacheRead"] += bucket["cacheRead"]
                windows[name]["cacheWrite"] += bucket["cacheWrite"]
                windows[name]["total"] += bucket["total"]
                windows[name]["costUsd"] += bucket["costUsd"]
        if day == today:
            for name in ("today",):
                windows[name]["input"] += bucket["input"]
                windows[name]["output"] += bucket["output"]
                windows[name]["cacheRead"] += bucket["cacheRead"]
                windows[name]["cacheWrite"] += bucket["cacheWrite"]
                windows[name]["total"] += bucket["total"]
                windows[name]["costUsd"] += bucket["costUsd"]

    usage = empty_usage_summary()
    for name in ("today", "week", "month", "total"):
        usage[name] = _tokens_only(windows[name])
        usage[name + "Tokens"] = windows[name]["total"]
    spend = {
        "todayUsd": round_money(windows["today"]["costUsd"]),
        "monthUsd": round_money(windows["month"]["costUsd"]),
        "totalUsd": round_money(windows["total"]["costUsd"]),
        "currency": "USD",
        "estimated": False,
    }
    return usage, spend


def provider_base(provider_id: str, name: str) -> dict[str, Any]:
    return {
        "id": provider_id,
        "name": name,
        "status": "not_configured",
        "installed": False,
        "configured": False,
        "plan": "",
        "message": "",
        "limits": [],
        "usage": empty_usage_summary(),
        "spend": {
            "todayUsd": 0.0, "monthUsd": 0.0, "totalUsd": 0.0,
            "currency": "USD", "estimated": False,
        },
        "balance": None,
    }


def finalize_provider(provider: dict[str, Any], daily: dict[str, dict[str, Any]],
                      not_configured_message: str, no_data_message: str,
                      estimated_spend: bool = False) -> dict[str, Any]:
    usage, spend = summarize_usage(daily)
    provider["usage"] = usage
    provider["spend"] = spend
    if estimated_spend:
        provider["spend"]["estimated"] = True
    has_data = (
        usage["totalTokens"] > 0
        or provider["spend"]["totalUsd"] > 0
        or len(provider["limits"]) > 0
        or provider.get("balance") is not None
    )
    if has_data:
        provider["status"] = "ok"
        if not provider["message"]:
            if provider["id"] in ("claude", "codex") and not provider["limits"]:
                provider["message"] = "Local usage only; rate limits unavailable"
            elif provider["id"] == "opencode" and not provider["limits"]:
                provider["message"] = "Local usage only"
    elif not provider["installed"] and not provider["configured"]:
        provider["status"] = "not_configured"
        provider["message"] = not_configured_message
    else:
        provider["status"] = "no_data"
        provider["message"] = no_data_message
    return provider


# ---------------------------------------------------------------- HTTP

class _RefuseRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):  # noqa: ANN001
        return None


def http_get_json(url: str, headers: dict[str, str], timeout: float) -> tuple[Any, str]:
    request = urllib.request.Request(url, headers={
        "Accept": "application/json",
        "User-Agent": USER_AGENT,
        **headers,
    })
    opener = urllib.request.build_opener(_RefuseRedirects())
    try:
        with opener.open(request, timeout=timeout) as response:
            body = response.read(2 * 1024 * 1024 + 1)
            if len(body) > 2 * 1024 * 1024:
                return None, "response too large"
            return json.loads(body.decode("utf-8", errors="replace")), ""
    except urllib.error.HTTPError as error:
        return None, f"HTTP {error.code}"
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        # A broken certificate setup is ours to fix, not a network problem.
        if isinstance(getattr(error, "reason", error), ssl.SSLError):
            return None, "certificate check failed"
        return None, "network unavailable"
    except Exception:
        return None, "invalid response"


# ---------------------------------------------------------------- Claude Code

def claude_plan_label(subscription: Any, tier: Any) -> str:
    sub = str(subscription or "").strip()
    plan = sub[:1].upper() + sub[1:] if sub else ""
    match = None
    import re
    match = re.search(r"max_(\d+x)", str(tier or ""), re.IGNORECASE)
    if match:
        return (plan or "Max") + " " + match.group(1)
    return plan


def claude_limits_payload(payload: Any) -> list[dict[str, Any]]:
    if not isinstance(payload, dict):
        return []
    limits: list[dict[str, Any]] = []

    def add_window(label: str, bucket: Any) -> None:
        if not isinstance(bucket, dict):
            return
        percent = parse_number(bucket.get("utilization"))
        if percent is None or percent < 0:
            return
        reset = str(bucket.get("resets_at") or "").strip()
        reset_iso = ""
        if reset:
            parsed_ms = parse_ms(reset)
            reset_iso = iso_utc(parsed_ms) if parsed_ms is not None else reset
        limits.append({
            "id": label.lower().replace(" ", "-").replace("(", "").replace(")", ""),
            "label": label,
            "percent": max(0.0, min(100.0, percent)),
            "resetsAt": reset_iso,
        })

    add_window("Session (5-hour)", payload.get("five_hour"))
    add_window("Weekly (7-day)", payload.get("seven_day"))
    scoped = payload.get("limits")
    if isinstance(scoped, list):
        seen: set[tuple[str, str]] = set()
        for entry in scoped:
            if not isinstance(entry, dict):
                continue
            scope = entry.get("scope")
            model = scope.get("model") if isinstance(scope, dict) else None
            if not isinstance(model, dict):
                continue
            name = str(model.get("display_name") or model.get("id") or "").strip()
            kind = str(entry.get("kind") or "").strip()
            if not name or (name, kind) in seen:
                continue
            percent = parse_number(entry.get("percent"))
            if percent is None or percent < 0:
                continue
            seen.add((name, kind))
            low = kind.lower()
            window = "Monthly" if "month" in low else (
                "Weekly" if ("week" in low or "day" in low) else (
                    "Session" if ("hour" in low or "session" in low) else ""))
            label = name + (" " + window if window else "")
            reset = str(entry.get("resets_at") or "").strip()
            reset_iso = ""
            if reset:
                parsed_ms = parse_ms(reset)
                reset_iso = iso_utc(parsed_ms) if parsed_ms is not None else reset
            limits.append({
                "id": label.lower().replace(" ", "-"),
                "label": label,
                "percent": max(0.0, min(100.0, percent)),
                "resetsAt": reset_iso,
            })
    return limits


def collect_claude(offline: bool, timeout: float) -> dict[str, Any]:
    provider = provider_base("claude", "Claude Code")
    config = Path(os.environ.get("CLAUDE_CONFIG_DIR") or (Path.home() / ".claude"))
    credentials_path = config / ".credentials.json"
    claude_bin = shutil.which("claude")
    provider["installed"] = config.is_dir() or bool(claude_bin)

    access_token = ""
    plan = ""
    credential_present = False
    credential_expired = False
    creds = read_json(credentials_path)
    oauth = creds.get("claudeAiOauth") if isinstance(creds, dict) else None
    if isinstance(oauth, dict):
        access_token = str(oauth.get("accessToken") or "").strip()
        credential_present = bool(access_token) or bool(oauth.get("refreshToken"))
        plan = claude_plan_label(oauth.get("subscriptionType"), oauth.get("rateLimitTier"))
        expires_ms = parse_ms(oauth.get("expiresAt"))
        if expires_ms is not None and expires_ms <= now_ms():
            credential_expired = True
    provider["configured"] = config.is_dir() or credential_present or bool(claude_bin)
    provider["plan"] = plan

    daily: dict[str, dict[str, Any]] = {}
    seen: set[str] = set()
    projects = config / "projects"
    if projects.is_dir():
        try:
            paths = sorted(projects.rglob("*.jsonl"))
        except OSError:
            paths = []
        for path in paths:
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as handle:
                    for line_number, raw in enumerate(handle, 1):
                        if '"usage"' not in raw:
                            continue
                        try:
                            entry = json.loads(raw)
                        except Exception:
                            continue
                        if not isinstance(entry, dict):
                            continue
                        message = entry.get("message") if isinstance(entry.get("message"), dict) else entry
                        if not isinstance(message, dict):
                            continue
                        role = message.get("role") or entry.get("type")
                        if role != "assistant":
                            continue
                        usage = message.get("usage") or entry.get("usage")
                        if not isinstance(usage, dict):
                            continue
                        message_id = str(message.get("id") or entry.get("messageId") or "")
                        request_id = str(entry.get("requestId") or "")
                        key = f"{message_id}:{request_id}" if message_id else f"{path}:{entry.get('uuid') or line_number}"
                        if key in seen:
                            continue
                        seen.add(key)
                        input_tokens = token_count(usage.get("input_tokens") or usage.get("inputTokens"))
                        output_tokens = token_count(usage.get("output_tokens") or usage.get("outputTokens"))
                        cache_read = token_count(usage.get("cache_read_input_tokens") or usage.get("cacheReadInputTokens"))
                        cache_write = token_count(usage.get("cache_creation_input_tokens") or usage.get("cacheCreationInputTokens"))
                        if input_tokens + output_tokens + cache_read + cache_write == 0:
                            continue
                        timestamp = entry.get("timestamp") or message.get("timestamp")
                        day = local_day(parse_ms(timestamp))
                        cost = money(entry.get("costUSD") or message.get("costUSD"))
                        add_bucket(daily, day, input_tokens, output_tokens, cache_read, cache_write, cost)
            except OSError:
                continue

    if not offline and access_token and not credential_expired:
        payload, error = http_get_json(
            "https://api.anthropic.com/api/oauth/usage",
            {
                "Authorization": "Bearer " + access_token,
                "anthropic-beta": "oauth-2025-04-20",
            },
            timeout,
        )
        if payload is not None:
            limits = claude_limits_payload(payload)
            if limits:
                provider["limits"] = limits
            else:
                provider["message"] = "Usage endpoint returned no limit windows"
        else:
            provider["message"] = "Rate limits unavailable (" + error + ")"
    elif credential_expired:
        provider["message"] = "Sign-in expired; showing local usage only"
    elif access_token:
        provider["message"] = "Offline; showing local usage only"

    return finalize_provider(
        provider, daily,
        "Not installed or not signed in",
        "Claude Code is set up but has no local usage yet",
    )


# ---------------------------------------------------------------- Codex

def codex_window_limits(rate_limits: Any) -> list[dict[str, Any]]:
    if not isinstance(rate_limits, dict):
        return []
    limits: list[dict[str, Any]] = []

    def window_entry(window: Any) -> dict[str, Any] | None:
        if not isinstance(window, dict):
            return None
        # Session files use snake_case, the app server camelCase.
        used = parse_number(window.get("used_percent", window.get("usedPercent")))
        if used is None or used < 0:
            return None
        minutes = parse_number(window.get("window_minutes", window.get("windowDurationMins"))) or 0
        if minutes >= 28 * 24 * 60:
            label = "Monthly"
        elif minutes >= 24 * 60:
            label = "Weekly (7-day)"
        elif minutes >= 60 and int(minutes) % 60 == 0:
            label = f"{int(minutes) // 60}h window"
        elif minutes > 0:
            label = f"{int(minutes)}m window"
        else:
            label = "Limit"
        resets = window.get("resets_at", window.get("resetsAt"))
        # A window that has already reset says nothing about now.
        reset_epoch = parse_number(resets)
        if reset_epoch and reset_epoch < 1e11 and reset_epoch < time.time():
            return None
        reset_iso = iso_from_epoch_seconds(resets)
        if not reset_iso:
            reset_ms = parse_ms(resets)
            if reset_ms is not None:
                reset_iso = iso_utc(reset_ms)
        return {
            "id": label.lower().replace(" ", "-").replace("(", "").replace(")", ""),
            "label": label,
            "percent": max(0.0, min(100.0, used)),
            "resetsAt": reset_iso,
        }

    def add_bucket(limit_id: str, bucket: Any) -> None:
        if not isinstance(bucket, dict):
            return
        name = str(bucket.get("limitName") or limit_id or "").strip()
        general = not name or name == "codex" or limit_id == "codex"
        for key in ("primary", "secondary"):
            entry = window_entry(bucket.get(key))
            if not entry:
                continue
            if not general and name:
                entry["label"] = name + " " + entry["label"]
                entry["id"] = entry["label"].lower().replace(" ", "-")
            limits.append(entry)

    by_id = rate_limits.get("rateLimitsByLimitId")
    if isinstance(by_id, dict) and by_id:
        for key in sorted(by_id.keys(), key=lambda k: (str(k) != "codex", str(k))):
            add_bucket(str(key), by_id.get(key))
    elif isinstance(rate_limits.get("rateLimits"), dict):
        add_bucket("codex", rate_limits.get("rateLimits"))
    elif "primary" in rate_limits or "secondary" in rate_limits:
        add_bucket("codex", rate_limits)
    return limits


def collect_codex(offline: bool, timeout: float) -> dict[str, Any]:
    provider = provider_base("codex", "Codex")
    home = Path(os.environ.get("CODEX_HOME") or (Path.home() / ".codex"))
    auth_path = home / "auth.json"
    auth = read_json(auth_path)
    provider["installed"] = home.is_dir() or shutil.which("codex") is not None
    provider["configured"] = auth_path.is_file() or home.is_dir() or bool(shutil.which("codex"))

    daily: dict[str, dict[str, Any]] = {}
    seen: set[str] = set()
    best_limits: list[dict[str, Any]] = []
    best_limits_stamp = -1
    sessions = home / "sessions"
    if sessions.is_dir():
        try:
            paths = sorted(sessions.rglob("*.jsonl"))
        except OSError:
            paths = []
        for path in paths:
            previous_totals: dict[str, int] = {}
            try:
                with open(path, "r", encoding="utf-8", errors="replace") as handle:
                    for line_number, raw in enumerate(handle, 1):
                        if "token_count" not in raw and "rate_limits" not in raw and "rateLimits" not in raw:
                            continue
                        try:
                            entry = json.loads(raw)
                        except Exception:
                            continue
                        if not isinstance(entry, dict):
                            continue
                        payload = entry.get("payload") if isinstance(entry.get("payload"), dict) else entry
                        if not isinstance(payload, dict):
                            continue
                        kind = str(payload.get("type") or entry.get("type") or "")
                        stamp = parse_ms(entry.get("timestamp") or payload.get("timestamp")) or 0
                        if kind == "token_count" or "token_count" in raw:
                            info = payload.get("info") if isinstance(payload.get("info"), dict) else {}
                            usage = info.get("last_token_usage") if isinstance(info.get("last_token_usage"), dict) else None
                            if usage is None and isinstance(info.get("total_token_usage"), dict):
                                total = info.get("total_token_usage")
                                key_tot = str(total.get("total_tokens") or total.get("input_tokens") or "")
                                if key_tot:
                                    prev = previous_totals.get("total", 0)
                                    curr = token_count(total.get("total_tokens"))
                                    previous_totals["total"] = curr
                                    if curr <= prev:
                                        usage = None
                                    else:
                                        # Derive the delta bucket for a cumulative-only event.
                                        usage = {
                                            "input_tokens": max(0, token_count(total.get("input_tokens"))
                                                - token_count(previous_totals.get("input", 0))),
                                            "cached_input_tokens": max(0, token_count(total.get("cached_input_tokens"))
                                                - token_count(previous_totals.get("cached input", 0))),
                                            "output_tokens": max(0, token_count(total.get("output_tokens"))
                                                - token_count(previous_totals.get("output", 0))),
                                            "reasoning_output_tokens": max(0, token_count(total.get("reasoning_output_tokens"))
                                                - token_count(previous_totals.get("reasoning output", 0))),
                                        }
                                        previous_totals["input"] = token_count(total.get("input_tokens"))
                                        previous_totals["cached input"] = token_count(total.get("cached_input_tokens"))
                                        previous_totals["output"] = token_count(total.get("output_tokens"))
                                        previous_totals["reasoning output"] = token_count(total.get("reasoning_output_tokens"))
                            if isinstance(usage, dict):
                                dedupe = f"{path}:{entry.get('id') or payload.get('id') or line_number}"
                                if dedupe not in seen:
                                    seen.add(dedupe)
                                    raw_input = token_count(usage.get("input_tokens") or usage.get("inputTokens"))
                                    cache_read = token_count(usage.get("cached_input_tokens") or usage.get("cache_read_input_tokens"))
                                    cache_write = token_count(usage.get("cache_write_input_tokens") or usage.get("cache_write_tokens"))
                                    input_tokens = max(0, raw_input - cache_read - cache_write)
                                    # Reasoning tokens are already part of the output count.
                                    output_tokens = token_count(usage.get("output_tokens") or usage.get("outputTokens"))
                                    if input_tokens + output_tokens + cache_read + cache_write > 0:
                                        day = local_day(stamp)
                                        add_bucket(daily, day, input_tokens, output_tokens, cache_read, cache_write)
                        limits_source = None
                        for candidate in (payload.get("rate_limits"), payload.get("rateLimits"),
                                          entry.get("rate_limits"), entry.get("rateLimits")):
                            if isinstance(candidate, dict):
                                limits_source = candidate
                                break
                        if limits_source is not None and stamp >= best_limits_stamp:
                            parsed = codex_window_limits(limits_source)
                            if parsed:
                                best_limits = parsed
                                best_limits_stamp = stamp
            except OSError:
                continue
    if best_limits:
        provider["limits"] = best_limits
    if not offline and auth_path.is_file() and not auth:
        provider["message"] = "Local Codex sign-in is unreadable; showing local usage only"
    return finalize_provider(
        provider, daily,
        "Not installed or not signed in",
        "Codex is set up but has no local usage yet",
    )


# ---------------------------------------------------------------- OpenCode

def opencode_db_path() -> Path:
    return data_home() / "opencode" / "opencode.db"


def _opencode_tokens(tokens: Any) -> tuple[int, int, int, int]:
    if not isinstance(tokens, dict):
        return 0, 0, 0, 0
    cache = tokens.get("cache") if isinstance(tokens.get("cache"), dict) else {}
    return (
        token_count(tokens.get("input")),
        token_count(tokens.get("output")) + token_count(tokens.get("reasoning")),
        token_count(cache.get("read")),
        token_count(cache.get("write")),
    )


def scan_opencode_messages() -> list[dict[str, Any]]:
    db = opencode_db_path()
    if not db.is_file():
        return []
    try:
        conn = sqlite3.connect(db.resolve().as_uri() + "?mode=ro", uri=True, timeout=2)
    except sqlite3.Error:
        return []
    records: list[dict[str, Any]] = []
    seen: set[str] = set()
    try:
        conn.execute("PRAGMA query_only = ON")
        tables = {row[0] for row in conn.execute(
            "SELECT name FROM sqlite_master WHERE type = 'table'")}
        if "session_message" in tables:
            try:
                cursor = conn.execute(
                    "SELECT id, session_id, type, data, time_created FROM session_message "
                    "WHERE type IN ('assistant', 'compaction')")
                for message_id, session_id, row_type, raw, row_time in cursor:
                    if str(message_id) in seen:
                        continue
                    try:
                        entry = json.loads(raw) if isinstance(raw, (str, bytes)) else raw
                    except Exception:
                        continue
                    if not isinstance(entry, dict):
                        continue
                    model = entry.get("model") if isinstance(entry.get("model"), dict) else {}
                    provider = str(entry.get("providerID") or model.get("providerID") or "")
                    model_id = str(entry.get("modelID") or model.get("id") or model.get("modelID") or "")
                    input_tokens, output_tokens, cache_read, cache_write = _opencode_tokens(entry.get("tokens"))
                    cost = money(entry.get("cost"))
                    if input_tokens + output_tokens + cache_read + cache_write == 0 and cost <= 0:
                        continue
                    seen.add(str(message_id))
                    created = (entry.get("time") or {}).get("created") if isinstance(entry.get("time"), dict) else None
                    stamp = parse_ms(created) or parse_ms(row_time)
                    records.append({
                        "day": local_day(stamp),
                        "provider": provider,
                        "model": model_id,
                        "input": input_tokens,
                        "output": output_tokens,
                        "cacheRead": cache_read,
                        "cacheWrite": cache_write,
                        "cost": cost,
                    })
            except sqlite3.Error:
                pass
        if "message" in tables:
            try:
                columns = [row[1] for row in conn.execute("PRAGMA table_info(message)")]
                time_col = "time_created" if "time_created" in columns else (
                    "created_at" if "created_at" in columns else None)
                select = ["id", "session_id", "data"] + ([time_col] if time_col else [])
                cursor = conn.execute("SELECT " + ", ".join(select) + " FROM message")
                for row in cursor:
                    message_id, session_id, raw = row[0], row[1], row[2]
                    row_time = row[3] if time_col else None
                    if str(message_id) in seen:
                        continue
                    try:
                        entry = json.loads(raw) if isinstance(raw, (str, bytes)) else raw
                    except Exception:
                        continue
                    if not isinstance(entry, dict) or entry.get("role") != "assistant":
                        continue
                    provider = str(entry.get("providerID") or "")
                    model_id = str(entry.get("modelID") or "")
                    tokens = entry.get("tokens") if isinstance(entry.get("tokens"), dict) else {}
                    input_tokens, output_tokens, cache_read, cache_write = _opencode_tokens(tokens)
                    cost = money(entry.get("cost"))
                    if input_tokens + output_tokens + cache_read + cache_write == 0 and cost <= 0:
                        continue
                    seen.add(str(message_id))
                    created = (entry.get("time") or {}).get("created") if isinstance(entry.get("time"), dict) else None
                    stamp = parse_ms(created) or parse_ms(row_time)
                    records.append({
                        "day": local_day(stamp),
                        "provider": provider,
                        "model": model_id,
                        "input": input_tokens,
                        "output": output_tokens,
                        "cacheRead": cache_read,
                        "cacheWrite": cache_write,
                        "cost": cost,
                    })
            except sqlite3.Error:
                pass
        if not records and "session_v2" in tables:
            try:
                cursor = conn.execute(
                    "SELECT id, cost, tokens_input, tokens_output, tokens_reasoning, "
                    "tokens_cache_read, tokens_cache_write, time_created FROM session_v2")
                for (session_id, cost, t_in, t_out, t_reason, t_cr, t_cw, row_time) in cursor:
                    input_tokens = token_count(t_in)
                    output_tokens = token_count(t_out) + token_count(t_reason)
                    cache_read = token_count(t_cr)
                    cache_write = token_count(t_cw)
                    cost_value = money(cost)
                    if input_tokens + output_tokens + cache_read + cache_write == 0 and cost_value <= 0:
                        continue
                    records.append({
                        "day": local_day(parse_ms(row_time)),
                        "provider": "",
                        "model": "",
                        "input": input_tokens,
                        "output": output_tokens,
                        "cacheRead": cache_read,
                        "cacheWrite": cache_write,
                        "cost": cost_value,
                    })
            except sqlite3.Error:
                pass
    finally:
        conn.close()
    return records


def opencode_auth_key() -> str:
    env_key = (os.environ.get("OPENCODE_GO_API_KEY") or os.environ.get("OPENCODE_API_KEY") or "").strip()
    if env_key:
        return env_key
    for path in (data_home() / "opencode" / "auth.json",
                 config_home() / "opencode" / "auth.json",
                 Path.home() / ".local" / "share" / "opencode" / "auth.json"):
        data = read_json(path)
        if not isinstance(data, dict):
            continue
        for provider_id in ("opencode-go", "opencode"):
            entry = data.get(provider_id)
            if isinstance(entry, dict):
                key = str(entry.get("key") or entry.get("apiKey") or entry.get("token") or "").strip()
                if key and not key.startswith(("!", "$")):
                    return key
            elif isinstance(entry, str) and entry.strip():
                return entry.strip()
    db = opencode_db_path()
    if db.is_file():
        try:
            conn = sqlite3.connect(db.resolve().as_uri() + "?mode=ro", uri=True, timeout=2)
            try:
                rows = conn.execute(
                    "SELECT value FROM credential WHERE active = 1 AND integration_id IN ('opencode-go', 'opencode') "
                    "ORDER BY integration_id = 'opencode-go' DESC, time_updated DESC").fetchall()
            finally:
                conn.close()
            for (raw,) in rows:
                try:
                    value = json.loads(raw)
                except Exception:
                    continue
                if isinstance(value, dict) and value.get("type") == "key":
                    key = str(value.get("key") or "").strip()
                    if key:
                        return key
        except sqlite3.Error:
            pass
    return ""


def opencode_limits_payload(payload: Any) -> list[dict[str, Any]]:
    if not isinstance(payload, dict):
        return []
    usage = payload.get("usage") if isinstance(payload.get("usage"), dict) else payload
    limits: list[dict[str, Any]] = []
    for name, label in (("rolling", "Rolling (5-hour)"), ("weekly", "Weekly (7-day)"), ("monthly", "Monthly")):
        window = usage.get(name) if isinstance(usage, dict) else None
        if not isinstance(window, dict):
            window = payload.get(name + "Usage")
        if not isinstance(window, dict):
            continue
        percent = parse_number(window.get("percent", window.get("usagePercent")))
        if percent is None or percent < 0:
            continue
        if str(window.get("status") or "") == "rate-limited":
            percent = 100.0
        reset = str(window.get("resetsAt") or "").strip()
        reset_iso = ""
        if reset:
            parsed_ms = parse_ms(reset)
            reset_iso = iso_utc(parsed_ms) if parsed_ms is not None else reset
        if not reset_iso:
            reset_seconds = parse_number(window.get("resetInSec"))
            if reset_seconds is not None and reset_seconds > 0:
                reset_iso = iso_utc(now_ms() + int(reset_seconds * 1000))
        limits.append({
            "id": name,
            "label": label,
            "percent": max(0.0, min(100.0, percent)),
            "resetsAt": reset_iso,
        })
    return limits


def collect_opencode(records: list[dict[str, Any]], offline: bool, timeout: float) -> dict[str, Any]:
    provider = provider_base("opencode", "OpenCode")
    db = opencode_db_path()
    auth_exists = (data_home() / "opencode" / "auth.json").is_file()
    config_exists = (config_home() / "opencode" / "opencode.json").is_file()
    provider["installed"] = db.is_file() or bool(shutil.which("opencode"))
    provider["configured"] = db.is_file() or auth_exists or config_exists or bool(shutil.which("opencode"))

    daily: dict[str, dict[str, Any]] = {}
    for record in records:
        add_bucket(daily, record["day"], record["input"], record["output"],
                   record["cacheRead"], record["cacheWrite"], record["cost"])

    key = opencode_auth_key()
    if key:
        if not offline:
            payload, error = http_get_json(
                "https://opencode.ai/zen/go/v1/usage",
                {"Authorization": "Bearer " + key},
                timeout,
            )
            if payload is not None:
                limits = opencode_limits_payload(payload)
                if limits:
                    provider["limits"] = limits
                    provider["plan"] = "Go"
            else:
                provider["message"] = "Go plan limits unavailable (" + error + ")"
        else:
            provider["message"] = "Offline; showing local usage only"

    return finalize_provider(
        provider, daily,
        "OpenCode is not configured",
        "OpenCode is set up but has no local usage yet",
        estimated_spend=False,
    )


# ---------------------------------------------------------------- OpenRouter

def _json_string_field(value: Any, names: tuple[str, ...]) -> str:
    if isinstance(value, str):
        return value.strip()
    if isinstance(value, dict):
        for name in names:
            candidate = value.get(name)
            if isinstance(candidate, str) and candidate.strip():
                return candidate.strip()
    return ""


def openrouter_keys() -> tuple[str, str]:
    management = (os.environ.get("OPENROUTER_MANAGEMENT_KEY") or "").strip()
    api = (os.environ.get("OPENROUTER_API_KEY") or "").strip()
    paths = [
        data_home() / "opencode" / "auth.json",
        config_home() / "opencode" / "auth.json",
        Path.home() / ".pi" / "agent" / "auth.json",
        Path.home() / ".omp" / "agent" / "auth.json",
        config_home() / "openrouter" / "config.json",
    ]
    for path in paths:
        data = read_json(path)
        if not isinstance(data, dict):
            continue
        entry = data.get("openrouter")
        if not api:
            key = _json_string_field(entry, ("key", "apiKey", "api_key", "token"))
            if key and not key.startswith(("!", "$")):
                api = key
        if not management:
            key = _json_string_field(entry, ("managementKey", "management_key"))
            if key and not key.startswith(("!", "$")):
                management = key
        if not api and isinstance(data.get("apiKey"), str) and path.parent.name == "openrouter":
            api = data["apiKey"].strip()
    return api, management


def collect_openrouter(records: list[dict[str, Any]], offline: bool, timeout: float) -> dict[str, Any]:
    provider = provider_base("openrouter", "OpenRouter")
    api_key, management_key = openrouter_keys()
    local_records = [r for r in records if "openrouter" in str(r.get("provider") or "").lower()]
    provider["installed"] = bool(local_records)
    provider["configured"] = bool(api_key or management_key or local_records)

    daily: dict[str, dict[str, Any]] = {}
    for record in local_records:
        add_bucket(daily, record["day"], record["input"], record["output"],
                   record["cacheRead"], record["cacheWrite"], record["cost"])

    if api_key and not offline:
        payload, error = http_get_json(
            "https://openrouter.ai/api/v1/key",
            {"Authorization": "Bearer " + api_key},
            timeout,
        )
        if isinstance(payload, dict) and isinstance(payload.get("data"), dict):
            info = payload["data"]
            limit = parse_number(info.get("limit"))
            remaining = parse_number(info.get("limit_remaining"))
            usage = parse_number(info.get("usage"))
            if limit is not None and limit > 0:
                used = (limit - remaining) if remaining is not None else (usage or 0.0)
                percent = max(0.0, min(100.0, used / limit * 100.0))
                period = str(info.get("limit_reset") or "").strip().lower()
                label = (period + " key limit") if period else "Key limit"
                provider["limits"].append({
                    "id": "key-limit",
                    "label": label,
                    "percent": percent,
                    "resetsAt": "",
                })
            label = str(info.get("label") or "").strip()
            if label:
                provider["plan"] = label
        elif error:
            provider["message"] = "OpenRouter key check failed (" + error + ")"
    elif api_key:
        provider["message"] = "Offline; showing local usage only"

    credit_key = management_key or api_key
    if credit_key and not offline:
        payload, error = http_get_json(
            "https://openrouter.ai/api/v1/credits",
            {"Authorization": "Bearer " + credit_key},
            timeout,
        )
        if isinstance(payload, dict) and isinstance(payload.get("data"), dict):
            data = payload["data"]
            total = parse_number(data.get("total_credits"))
            used = parse_number(data.get("total_usage"))
            if total is not None and used is not None:
                provider["balance"] = {
                    "amount": round_money(max(0.0, total - used)),
                    "currency": "USD",
                    "label": "Credits",
                }

    return finalize_provider(
        provider, daily,
        "Set OPENROUTER_API_KEY or sign in to OpenCode for OpenRouter",
        "OpenRouter is configured but has no usage data yet",
    )


# ---------------------------------------------------------------- main

def main(argv: list[str]) -> int:
    offline = "--offline" in argv or os.environ.get("AGENT_USAGE_OFFLINE", "").strip() in ("1", "true", "yes")
    timeout = parse_number(os.environ.get("AGENT_USAGE_HTTP_TIMEOUT")) or 4.0
    timeout = max(0.5, min(10.0, timeout))

    try:
        records = scan_opencode_messages()
    except Exception:
        records = []

    collectors = (
        ("claude", "Claude Code", lambda: collect_claude(offline, timeout)),
        ("codex", "Codex", lambda: collect_codex(offline, timeout)),
        ("opencode", "OpenCode", lambda: collect_opencode(records, offline, timeout)),
        ("openrouter", "OpenRouter", lambda: collect_openrouter(records, offline, timeout)),
    )
    providers: list[dict[str, Any]] = []
    for provider_id, name, collector in collectors:
        try:
            providers.append(collector())
        except Exception:
            # A malformed local file must never take the whole report down.
            provider = provider_base(provider_id, name)
            provider["status"] = "no_data"
            provider["message"] = "Could not read local data"
            providers.append(provider)

    report = {
        "schemaVersion": SCHEMA_VERSION,
        "generatedAt": iso_utc(),
        "generatedAtMs": now_ms(),
        "providers": providers,
    }
    print(json.dumps(report, ensure_ascii=False, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
