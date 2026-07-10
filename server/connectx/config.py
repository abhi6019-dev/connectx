"""
ConnectX — Configuration Loader
=================================
Loads ``config.json``, overlays environment variables from ``.env`` (if
present), validates required sections, and resolves evdev constant names
to integer event codes.

Environment variable overrides
-------------------------------
Variables from a ``.env`` file in the working directory (or set in the
shell) can override any ``config.json`` value:

    CX_HOST          Override ``server.host``          (e.g. "0.0.0.0")
    CX_PORT          Override ``server.port``           (e.g. "8080")
    CX_MODE          Override ``device.mode``           ("gamepad" or "keyboard")
    CX_SENSITIVITY   Override ``device.mouse_sensitivity``
    CX_DEADZONE      Override ``device.joystick_deadzone``
    CX_LOG_LEVEL     Override logging level             (e.g. "DEBUG")
"""

import json
import logging
import os
import sys
from pathlib import Path

from evdev import ecodes

log = logging.getLogger("connectx.config")

# ---------------------------------------------------------------------------
# .env loader (inline — avoids requiring python-dotenv in minimal installs)
# ---------------------------------------------------------------------------


def _load_dotenv(env_path: Path) -> None:
    """Parse a simple KEY=VALUE ``.env`` file and inject into ``os.environ``."""
    if not env_path.is_file():
        return
    with env_path.open("r", encoding="utf-8") as fh:
        for raw_line in fh:
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, value = line.partition("=")
            key = key.strip()
            value = value.strip().strip('"').strip("'")
            if key and key not in os.environ:
                os.environ[key] = value


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------


def load_config(config_path: str) -> dict:
    """Load, validate, and apply environment overrides to ``config.json``.

    Searches for a ``.env`` file in the same directory as the config file
    before parsing JSON, so shell variables take precedence over ``.env``
    values (standard dotenv behaviour).

    Args:
        config_path: Absolute or relative path to ``config.json``.

    Returns:
        Validated and env-merged configuration dictionary.

    Raises:
        SystemExit: On missing file, malformed JSON, or missing sections.
    """
    path = Path(config_path).resolve()
    if not path.is_file():
        log.error("Config file not found: %s", path)
        sys.exit(1)

    # Load .env from the same directory (safe to ignore if absent)
    _load_dotenv(path.parent / ".env")

    try:
        with path.open("r", encoding="utf-8") as fh:
            cfg: dict = json.load(fh)
    except json.JSONDecodeError as exc:
        log.error("Malformed JSON in %s: %s", path, exc)
        sys.exit(1)

    required_sections = ("server", "device", "bindings")
    for section in required_sections:
        if section not in cfg:
            log.error("Missing required config section: '%s'", section)
            sys.exit(1)

    # ------------------------------------------------------------------
    # Apply environment variable overrides
    # ------------------------------------------------------------------
    _apply_env_overrides(cfg)

    return cfg


def _apply_env_overrides(cfg: dict) -> None:
    """Mutate *cfg* in-place with any CX_* environment variables present."""
    srv = cfg.setdefault("server", {})
    dev = cfg.setdefault("device", {})

    if v := os.environ.get("CX_HOST"):
        srv["host"] = v

    if v := os.environ.get("CX_PORT"):
        try:
            srv["port"] = int(v)
        except ValueError:
            log.warning("CX_PORT is not a valid integer ('%s'), ignored.", v)

    if v := os.environ.get("CX_MODE"):
        if v not in ("gamepad", "keyboard"):
            log.warning(
                "CX_MODE must be 'gamepad' or 'keyboard'; got '%s', ignored.",
                v,
            )
        else:
            dev["mode"] = v

    if v := os.environ.get("CX_SENSITIVITY"):
        try:
            dev["mouse_sensitivity"] = float(v)
        except ValueError:
            log.warning(
                "CX_SENSITIVITY is not a valid float ('%s'), ignored.", v
            )

    if v := os.environ.get("CX_DEADZONE"):
        try:
            dev["joystick_deadzone"] = float(v)
        except ValueError:
            log.warning("CX_DEADZONE is not a valid float ('%s'), ignored.", v)

    if v := os.environ.get("CX_LOG_LEVEL"):
        logging.getLogger("connectx").setLevel(v.upper())


def resolve_ecode(name: str) -> int:
    """Resolve a human-readable evdev constant name to its integer code.

    Examples::

        resolve_ecode("KEY_W")    -> 17
        resolve_ecode("BTN_LEFT") -> 272

    Args:
        name: An ``evdev.ecodes`` constant name string.

    Returns:
        Integer event code.

    Raises:
        SystemExit: If the name is not found in ``evdev.ecodes``.
    """
    code = ecodes.ecodes.get(name)
    if code is None:
        log.error("Unknown evdev constant in config.json: '%s'", name)
        sys.exit(1)
    return code
