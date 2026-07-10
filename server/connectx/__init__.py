"""
ConnectX — Virtual Gamepad Server
==================================
Kernel-level virtual Xbox 360 gamepad server for Linux.

Sub-modules
-----------
connectx.protocol   — 28-byte binary packet constants & unpacking
connectx.config     — JSON config loading with .env overlay
connectx.device     — VirtualGamepad (evdev UInput) + legacy keyboard mode
connectx.receiver   — Async UDP receiver
connectx.server     — GamepadServer orchestration
"""

__version__ = "2.0.0"
__all__ = ["protocol", "config", "device", "receiver", "server"]
