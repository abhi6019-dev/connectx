#!/usr/bin/env python3
"""
ConnectX — Virtual Gamepad Server
====================================
Production-grade, kernel-level virtual input server for Linux.

Receives fixed-length binary UDP datagrams from the ConnectX Flutter
client and injects them as native keyboard / mouse events directly into
the Linux kernel via ``/dev/uinput`` (python-evdev).

Binary Packet Layout (19 bytes, big-endian)
-------------------------------------------
Offset  Size  Type     Field
------  ----  -------  ---------------------------------------------------
  0       1   uint8    seq       — wrapping 0-255 monotonic sequence counter
  1       1   uint8    type_mask — OR-combined flags:
                                     0x01  joystick payload present
                                     0x02  mouse delta payload present
                                     0x04  button bitmask payload present
  2       4   float32  jx        — joystick X  (-1.0 … +1.0)
  6       4   float32  jy        — joystick Y  (-1.0 … +1.0)
 10       4   float32  mdx       — mouse delta X  (pixels, logical units)
 14       4   float32  mdy       — mouse delta Y  (pixels, logical units)
 18       1   uint8    btn_mask  — button state bitmask:
                                     bit 0 (0x01)  A — Jump    (KEY_SPACE)
                                     bit 1 (0x02)  B — Crouch  (KEY_LEFTSHIFT)
                                     bit 2 (0x04)  X — Inventory (KEY_E)
                                     bit 3 (0x08)  Y — Left-click (BTN_LEFT)

Total: exactly 19 bytes per datagram.

Architecture
------------
A dedicated ``UdpReceiverThread`` owns the OS socket and enqueues raw
bytes into a bounded lock-free ``collections.deque``.  The main thread
owns the UInput device and drains the queue in a tight spin-loop,
keeping network I/O fully decoupled from kernel input injection.

SIGINT / SIGTERM handlers release all held virtual keys before
destroying the UInput device, preventing ghost key-holds on the host.

Usage
-----
    python3 server.py                    # default config.json next to script
    python3 server.py /path/to/cfg.json  # explicit config path
"""

import json
import logging
import os
import signal
import socket
import struct
import sys
import threading
import time
from collections import deque
from pathlib import Path

from evdev import UInput, ecodes

# ---------------------------------------------------------------------------
# Logging configuration
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%H:%M:%S",
)
log = logging.getLogger("connectx")

# ---------------------------------------------------------------------------
# Binary packet constants
# ---------------------------------------------------------------------------

# Struct format: big-endian, 1×uint8 seq, 1×uint8 type_mask,
#                3×float32 (jx, jy, mdx, mdy) [wrong — see below],
#                then 1×uint8 btn_mask.
# Breakdown: B=seq, B=type_mask, f=jx, f=jy, f=mdx, f=mdy, B=btn_mask
# Prefix ">" for network (big-endian) byte order.
PACKET_FORMAT: str = ">BBffffB"
PACKET_SIZE: int = struct.calcsize(PACKET_FORMAT)   # exactly 19 bytes

# type_mask bit flags — must mirror ClientPacket in Dart client exactly
TYPE_JOYSTICK: int = 0x01
TYPE_MOUSE: int    = 0x02
TYPE_BUTTONS: int  = 0x04

# btn_mask bit flags — must mirror _BtnMask in Dart client exactly
BTN_BIT_A: int = 0x01   # Jump
BTN_BIT_B: int = 0x02   # Crouch
BTN_BIT_X: int = 0x04   # Inventory
BTN_BIT_Y: int = 0x08   # Attack / Left Mouse Click


# ---------------------------------------------------------------------------
# Configuration loader & validator
# ---------------------------------------------------------------------------

def load_config(config_path: str) -> dict:
    """Load and structurally validate ``config.json``.

    Args:
        config_path: Path (absolute or relative) to the JSON config file.

    Returns:
        Validated configuration dictionary.

    Raises:
        SystemExit: On missing file, malformed JSON, or missing sections.
    """
    path = Path(config_path).resolve()
    if not path.is_file():
        log.error("Config file not found: %s", path)
        sys.exit(1)

    try:
        with path.open("r", encoding="utf-8") as fh:
            cfg = json.load(fh)
    except json.JSONDecodeError as exc:
        log.error("Malformed JSON in %s: %s", path, exc)
        sys.exit(1)

    required_sections = ("server", "device", "bindings")
    for section in required_sections:
        if section not in cfg:
            log.error("Missing required config section: '%s'", section)
            sys.exit(1)

    return cfg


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


# ---------------------------------------------------------------------------
# Virtual Input Device
# ---------------------------------------------------------------------------

class VirtualInputDevice:
    """Manages a UInput virtual keyboard + mouse device.

    Responsibilities:
    - Instantiate a ``/dev/uinput`` virtual device at construction time.
    - Track per-key press/release state to suppress redundant kernel writes.
    - Expose typed handler methods for joystick, mouse, and button events.
    - Release all held keys and close the device gracefully on shutdown.

    Attributes:
        ui (UInput): The underlying evdev UInput instance.
        sensitivity (float): Mouse delta multiplier (from config).
        deadzone (float): Joystick magnitude threshold below which all
            directional keys are released (from config).
        joystick_map (dict[str, int]): Direction string to evdev code.
        button_codes (list[int]): Resolved evdev codes for A/B/X/Y in
            bitmask order [A, B, X, Y].
        _key_state (dict[int, int]): Current 0/1 state per evdev code.
    """

    def __init__(self, cfg: dict) -> None:
        device_cfg = cfg["device"]
        bindings   = cfg["bindings"]

        # ------------------------------------------------------------------
        # Resolve all configured key codes from string names
        # ------------------------------------------------------------------
        self.joystick_map: dict[str, int] = {
            direction: resolve_ecode(key_name)
            for direction, key_name in bindings["joystick"].items()
        }

        # Ordered [A, B, X, Y] so bitmask bit-0 == A, bit-1 == B, etc.
        btn_names: list[str] = bindings["button_order"]
        self.button_codes: list[int] = [
            resolve_ecode(bindings["buttons"][label])
            for label in btn_names
        ]

        # ------------------------------------------------------------------
        # Build UInput capabilities from the resolved code list
        # ------------------------------------------------------------------
        all_key_codes: list[int] = (
            list(self.joystick_map.values()) + self.button_codes
        )

        # Always register BTN_RIGHT / BTN_MIDDLE so X11 classifies the
        # virtual device as a proper two-button pointer.
        for extra_btn in (ecodes.BTN_RIGHT, ecodes.BTN_MIDDLE):
            if extra_btn not in all_key_codes:
                all_key_codes.append(extra_btn)

        capabilities = {
            ecodes.EV_KEY: all_key_codes,
            ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y, ecodes.REL_WHEEL],
        }

        device_name: str = device_cfg.get("name", "ConnectX-Virtual-Gamepad")

        try:
            self.ui = UInput(capabilities, name=device_name)
        except PermissionError:
            log.error(
                "Permission denied accessing /dev/uinput.\n"
                "Run these commands once, then log out and back in:\n"
                "  sudo usermod -aG input $USER\n"
                "  echo 'KERNEL==\"uinput\", MODE=\"0660\", GROUP=\"input\"'"
                " | sudo tee /etc/udev/rules.d/99-connectx.rules\n"
                "  sudo udevadm control --reload-rules\n"
                "  sudo udevadm trigger"
            )
            sys.exit(1)
        except Exception as exc:
            log.error("Failed to create UInput device: %s", exc)
            sys.exit(1)

        self.sensitivity: float = float(device_cfg.get("mouse_sensitivity", 2.0))
        self.deadzone: float    = float(device_cfg.get("joystick_deadzone", 0.25))

        # Initialise every code to the 'released' state.
        self._key_state: dict[int, int] = {code: 0 for code in all_key_codes}

    # ------------------------------------------------------------------
    # Private helpers
    # ------------------------------------------------------------------

    def _write_key(self, code: int, value: int) -> bool:
        """Emit an EV_KEY event only when the state transitions.

        Suppressing redundant writes avoids unnecessary kernel wake-ups
        and prevents the key-repeat subsystem from re-triggering actions.

        Args:
            code:  evdev key/button event code.
            value: 1 (press) or 0 (release).

        Returns:
            ``True`` if an event was written (state changed).
        """
        if self._key_state.get(code) == value:
            return False
        self.ui.write(ecodes.EV_KEY, code, value)
        self._key_state[code] = value
        return True

    # ------------------------------------------------------------------
    # Public event handlers
    # ------------------------------------------------------------------

    def handle_joystick(self, jx: float, jy: float) -> bool:
        """Translate normalised joystick axes to WASD digital key presses.

        The Flutter joystick uses screen-space coordinates where the
        Y-axis is positive downward, so ``jy > +deadzone`` → forward
        motion maps to W.  This matches Minecraft's standard WASD layout.

        Args:
            jx: Horizontal axis. Negative = left, positive = right.
            jy: Vertical axis.   Negative = up (W), positive = down (S).

        Returns:
            ``True`` if any key state changed and a sync is needed.
        """
        changed: bool = False
        dz: float     = self.deadzone

        # Forward / backward (Y-axis, inverted — up on joystick = W)
        if self._write_key(self.joystick_map["up"],   1 if jy < -dz else 0):
            changed = True
        if self._write_key(self.joystick_map["down"], 1 if jy >  dz else 0):
            changed = True

        # Strafe left / right (X-axis)
        if self._write_key(self.joystick_map["left"],  1 if jx < -dz else 0):
            changed = True
        if self._write_key(self.joystick_map["right"], 1 if jx >  dz else 0):
            changed = True

        return changed

    def handle_mouse(self, mdx: float, mdy: float) -> bool:
        """Inject relative mouse movement events.

        Scales the raw pixel deltas from the touchpad by ``self.sensitivity``
        to amplify small screen drags into decisive in-game camera rotations.

        Args:
            mdx: Horizontal touch delta (logical pixels since last event).
            mdy: Vertical touch delta   (logical pixels since last event).

        Returns:
            ``True`` if a non-zero movement was emitted.
        """
        dx: int = int(mdx * self.sensitivity)
        dy: int = int(mdy * self.sensitivity)

        if dx == 0 and dy == 0:
            return False

        if dx != 0:
            self.ui.write(ecodes.EV_REL, ecodes.REL_X, dx)
        if dy != 0:
            self.ui.write(ecodes.EV_REL, ecodes.REL_Y, dy)

        return True

    def handle_buttons(self, btn_mask: int) -> bool:
        """Update button press states from the received bitmask.

        Each bit position corresponds to one action button:
        - bit 0 (0x01): A — Jump        (KEY_SPACE)
        - bit 1 (0x02): B — Crouch      (KEY_LEFTSHIFT)
        - bit 2 (0x04): X — Inventory   (KEY_E)
        - bit 3 (0x08): Y — Attack/Mine (BTN_LEFT)

        Args:
            btn_mask: 8-bit integer bitmask from the packet payload.

        Returns:
            ``True`` if any button state changed.
        """
        changed: bool = False
        for i, code in enumerate(self.button_codes):
            desired: int = 1 if (btn_mask >> i) & 0x01 else 0
            if self._write_key(code, desired):
                changed = True
        return changed

    def sync(self) -> None:
        """Flush all buffered kernel events with an EV_SYN synchronisation."""
        self.ui.syn()

    def release_all(self) -> None:
        """Send key-release events for every currently-held key.

        Called during shutdown to prevent ghost key-holds on the host
        system when the user is mid-input on the phone.
        """
        any_held: bool = False
        for code, state in self._key_state.items():
            if state != 0:
                self.ui.write(ecodes.EV_KEY, code, 0)
                self._key_state[code] = 0
                any_held = True
        if any_held:
            self.ui.syn()

    def close(self) -> None:
        """Release all keys and destroy the virtual UInput device."""
        self.release_all()
        self.ui.close()


# ---------------------------------------------------------------------------
# Network Receiver Thread
# ---------------------------------------------------------------------------

class UdpReceiverThread(threading.Thread):
    """Dedicated OS-thread that owns the UDP socket and populates a queue.

    Isolating the ``recvfrom`` syscall onto its own thread means that
    any kernel-level blocking never stalls the input-injection loop on
    the main thread, avoiding input latency spikes.

    The ``queue`` is a bounded ``collections.deque`` with ``maxlen=512``.
    If the main thread falls behind (CPU overload), oldest packets are
    automatically evicted — always preferring the freshest input.

    Attributes:
        sock (socket.socket): Bound, non-blocking-with-timeout UDP socket.
        queue (deque[bytes]): FIFO of raw datagram bytes.
        _running (threading.Event): Clear to request thread exit.
    """

    # Maximum number of unprocessed packets to retain in the queue.
    # Beyond this, eviction of the oldest packet starts automatically.
    _QUEUE_MAXLEN: int = 512

    def __init__(self, host: str, port: int, buf_size: int) -> None:
        super().__init__(daemon=True, name="cx-udp-recv")

        self.sock: socket.socket = socket.socket(
            socket.AF_INET, socket.SOCK_DGRAM
        )
        # SO_REUSEADDR allows fast server restart without TIME_WAIT delay
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.bind((host, port))
        # Timeout so the thread loop can check `_running` periodically
        self.sock.settimeout(0.25)

        self._buf_size: int   = buf_size
        self.queue: deque     = deque(maxlen=self._QUEUE_MAXLEN)
        self._running         = threading.Event()
        self._running.set()

    def run(self) -> None:
        """Main receive loop — runs until ``stop()`` is called."""
        while self._running.is_set():
            try:
                data, _ = self.sock.recvfrom(self._buf_size)
                self.queue.append(data)
            except socket.timeout:
                # Periodically wake up to check the running flag
                continue
            except OSError:
                # Socket was closed externally (shutdown path)
                break

    def stop(self) -> None:
        """Signal the loop to exit and close the socket."""
        self._running.clear()
        try:
            self.sock.close()
        except OSError:
            pass


# ---------------------------------------------------------------------------
# Gamepad Server — orchestration layer
# ---------------------------------------------------------------------------

class GamepadServer:
    """Orchestrates the UDP receiver thread and the input-injection loop.

    The main processing loop runs on the calling thread (main thread).
    It drains the receiver's queue as fast as the CPU allows, calling
    the packet parser on each datagram without blocking on I/O.

    Packet ordering is enforced via an 8-bit wrapping sequence counter.
    A packet is discarded if its ``seq`` is not strictly greater than
    the last accepted sequence number (with wrap-around handled at 255).

    Attributes:
        _device (VirtualInputDevice): Virtual UInput keyboard/mouse.
        _receiver (UdpReceiverThread): UDP listener thread.
        _last_seq (int): Sequence number of the last accepted packet.
        _shutdown (threading.Event): Set by signal handlers to stop the loop.
    """

    def __init__(self, cfg: dict) -> None:
        srv_cfg = cfg["server"]

        self._device   = VirtualInputDevice(cfg)
        self._receiver = UdpReceiverThread(
            host     = srv_cfg.get("host", "0.0.0.0"),
            port     = srv_cfg.get("port", 8080),
            buf_size = max(srv_cfg.get("buffer_size", 64), PACKET_SIZE),
        )

        # -1 means "no packet received yet"
        self._last_seq: int      = -1
        self._shutdown           = threading.Event()

        # Register OS signal handlers for graceful shutdown
        signal.signal(signal.SIGINT,  self._on_signal)
        signal.signal(signal.SIGTERM, self._on_signal)

    def _on_signal(self, signum: int, _frame) -> None:
        """Handle SIGINT (Ctrl+C) and SIGTERM — trigger graceful shutdown."""
        log.info("Signal %d received — initiating graceful shutdown...", signum)
        self._shutdown.set()

    # ------------------------------------------------------------------
    # Binary packet parsing
    # ------------------------------------------------------------------

    def _process_packet(self, data: bytes) -> None:
        """Unpack a binary datagram and dispatch events to the input device.

        Packet format (big-endian, 19 bytes):
        ::

            [seq:u8][type_mask:u8][jx:f32][jy:f32][mdx:f32][mdy:f32][btn:u8]

        Stale packets (seq ≤ last_seq, accounting for uint8 wrap) are
        silently discarded to prevent replaying buffered network jitter.

        Args:
            data: Raw bytes from the UDP socket.  Must be exactly
                  ``PACKET_SIZE`` bytes; shorter buffers are dropped.
        """
        # Drop undersized datagrams (e.g. port scans, garbage)
        if len(data) < PACKET_SIZE:
            return

        try:
            seq, type_mask, jx, jy, mdx, mdy, btn_mask = struct.unpack(
                PACKET_FORMAT, data[:PACKET_SIZE]
            )
        except struct.error:
            # Corrupted packet — ignore silently
            return

        # ------------------------------------------------------------------
        # Sequence ordering guard (8-bit wrapping counter)
        # A window of 128 handles the wrap-around: packets are "fresh" if
        # (seq - last_seq) mod 256 is in the range [1, 128].
        # ------------------------------------------------------------------
        if self._last_seq != -1:
            delta = (seq - self._last_seq) % 256
            if delta == 0 or delta > 128:
                # Duplicate or stale — discard
                return
        self._last_seq = seq

        sync_needed: bool = False

        # ------------------------------------------------------------------
        # Dispatch to per-domain handlers based on type_mask
        # ------------------------------------------------------------------
        if type_mask & TYPE_JOYSTICK:
            if self._device.handle_joystick(jx, jy):
                sync_needed = True

        if type_mask & TYPE_MOUSE:
            if self._device.handle_mouse(mdx, mdy):
                sync_needed = True

        if type_mask & TYPE_BUTTONS:
            if self._device.handle_buttons(btn_mask):
                sync_needed = True

        # Only call syn() once per packet even if multiple domains changed
        if sync_needed:
            self._device.sync()

    # ------------------------------------------------------------------
    # Main run loop
    # ------------------------------------------------------------------

    def run(self) -> None:
        """Start the receiver thread and enter the main processing loop.

        Blocks until a SIGINT/SIGTERM is received, then cleans up.
        """
        addr = self._receiver.sock.getsockname()

        log.info("=" * 62)
        log.info("  ConnectX — Virtual Gamepad Server")
        log.info("=" * 62)
        log.info("  UDP endpoint : %s:%d", addr[0], addr[1])
        log.info("  Device name  : %s", self._device.ui.name)
        log.info("  Packet size  : %d bytes (binary, big-endian)", PACKET_SIZE)
        log.info("  Sensitivity  : %.1fx", self._device.sensitivity)
        log.info("  Deadzone     : %.2f", self._device.deadzone)
        log.info("-" * 62)
        log.info("  Waiting for client connection… (Ctrl+C to stop)")

        self._receiver.start()

        try:
            while not self._shutdown.is_set():
                try:
                    raw = self._receiver.queue.popleft()
                    self._process_packet(raw)
                except IndexError:
                    # Queue is empty — yield a minimal CPU slice and retry
                    time.sleep(0.0005)  # 0.5 ms — keeps CPU usage low
        finally:
            self._teardown()

    def _teardown(self) -> None:
        """Release all resources in dependency order."""
        log.info("Stopping receiver thread…")
        self._receiver.stop()
        self._receiver.join(timeout=2.0)

        log.info("Releasing virtual input device…")
        self._device.close()

        log.info("ConnectX server shut down cleanly.")


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def main() -> None:
    """Load configuration and launch the gamepad server."""
    # Accept an optional positional argument for a custom config file path
    config_path = (
        sys.argv[1]
        if len(sys.argv) > 1
        else os.path.join(os.path.dirname(os.path.abspath(__file__)), "config.json")
    )

    cfg = load_config(config_path)
    server = GamepadServer(cfg)
    server.run()


if __name__ == "__main__":
    main()
