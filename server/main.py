#!/usr/bin/env python3
"""
ConnectX — Server Entry Point
===============================
Thin entry-point module: resolves the config path, configures logging,
and hands control to :class:`connectx.server.GamepadServer`.

Usage
-----
    python3 main.py                    # uses config.json next to this file
    python3 main.py /path/to/cfg.json  # explicit config path
    CX_PORT=9090 python3 main.py       # env-variable override
"""

import logging
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# Logging — configured before any connectx import so submodule loggers
# inherit the root handler.
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(name)s — %(message)s",
    datefmt="%H:%M:%S",
)

from connectx.config import load_config  # noqa: E402
from connectx.server import GamepadServer  # noqa: E402


def main() -> None:
    """Load configuration and launch the ConnectX gamepad server."""
    config_path = (
        sys.argv[1]
        if len(sys.argv) > 1
        else str(Path(__file__).parent / "config.json")
    )

    cfg = load_config(config_path)
    server = GamepadServer(cfg)
    server.run()


if __name__ == "__main__":
    main()
