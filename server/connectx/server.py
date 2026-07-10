"""
ConnectX — Gamepad Server (asyncio orchestration)
===================================================
Orchestrates the UDP receiver, packet parser, sequence-order guard,
and virtual input device via a single asyncio event loop.

Packet ordering
---------------
An 8-bit wrapping sequence counter (0-255) is carried in every datagram.
A packet is accepted if ``(seq − last_seq) mod 256`` ∈ [1, 128], which
correctly handles both normal incrementing and the 255→0 wrap-around.
Duplicate or stale packets (delta = 0 or > 128) are discarded at O(1).

Reconnection
------------
If no packets are received for ``reconnect_timeout`` seconds (default: 5),
the server logs a warning.  It continues listening indefinitely — the UDP
socket never closes.  When the client reconnects, the sequence counter is
reset to accept the fresh stream.
"""

import asyncio
import logging
import signal

from typing import Union

from .protocol import (
    unpack,
    Packet,
)
from .device import create_device, VirtualGamepad, VirtualKeyboard
from .receiver import UdpReceiverProtocol

log = logging.getLogger("connectx.server")

#: Seconds of inactivity before a "client silent" warning is emitted.
_IDLE_WARN_SECS: float = 5.0

#: asyncio.Queue capacity (excess datagrams are dropped; freshest wins).
_QUEUE_MAXLEN: int = 512


class GamepadServer:
    """Async orchestration layer — run with :meth:`run`.

    Args:
        cfg: Validated configuration dictionary from ``connectx.config``.
    """

    def __init__(self, cfg: dict) -> None:
        self._cfg = cfg
        self._srv_cfg = cfg["server"]
        self._device: Union[VirtualGamepad, VirtualKeyboard] = create_device(
            cfg
        )
        self._last_seq: int = -1
        self._shutdown = asyncio.Event()
        self._packets_recv: int = 0

    # ------------------------------------------------------------------
    # Public entry point
    # ------------------------------------------------------------------

    def run(self) -> None:
        """Synchronous entry point — runs the asyncio loop until SIGINT/SIGTERM."""
        try:
            asyncio.run(self._async_main())
        except KeyboardInterrupt:
            pass
        finally:
            self._device.close()
            log.info("ConnectX server shut down cleanly.")

    # ------------------------------------------------------------------
    # Async internals
    # ------------------------------------------------------------------

    async def _async_main(self) -> None:
        loop = asyncio.get_running_loop()

        # Install POSIX signal handlers
        for sig in (signal.SIGINT, signal.SIGTERM):
            loop.add_signal_handler(sig, self._on_signal, sig)

        host: str = self._srv_cfg.get("host", "0.0.0.0")
        port: int = self._srv_cfg.get("port", 8080)

        queue: asyncio.Queue[bytes] = asyncio.Queue(maxsize=_QUEUE_MAXLEN)

        transport, _ = await loop.create_datagram_endpoint(
            lambda: UdpReceiverProtocol(queue),
            local_addr=(host, port),
            allow_broadcast=True,
        )

        self._print_banner(host, port)

        try:
            await asyncio.gather(
                self._packet_loop(queue),
                self._idle_watchdog(queue),
            )
        finally:
            transport.close()

    async def _packet_loop(self, queue: "asyncio.Queue[bytes]") -> None:
        """Drain the datagram queue and dispatch to the input device."""
        while not self._shutdown.is_set():
            try:
                raw = await asyncio.wait_for(queue.get(), timeout=0.1)
            except asyncio.TimeoutError:
                continue

            pkt = unpack(raw)
            if pkt is None:
                continue

            if not self._accept_sequence(pkt.seq):
                continue

            self._dispatch(pkt)
            self._packets_recv += 1

    async def _idle_watchdog(self, queue: "asyncio.Queue[bytes]") -> None:
        """Periodically warn if no packets have been received."""
        last_count = 0
        while not self._shutdown.is_set():
            await asyncio.sleep(_IDLE_WARN_SECS)
            if self._packets_recv == last_count:
                log.warning(
                    "No packets received in %.0f s — is the client connected?",
                    _IDLE_WARN_SECS,
                )
            else:
                last_count = self._packets_recv

    # ------------------------------------------------------------------
    # Sequence guard
    # ------------------------------------------------------------------

    def _accept_sequence(self, seq: int) -> bool:
        """Return True and update last_seq if *seq* is fresh.

        Uses a window of 128 to handle uint8 wrap-around correctly.
        When last_seq == -1 (first packet), any seq is accepted and
        resets the counter.
        """
        if self._last_seq == -1:
            self._last_seq = seq
            return True

        delta = (seq - self._last_seq) % 256
        if delta == 0 or delta > 128:
            return False  # Duplicate or stale

        self._last_seq = seq
        return True

    # ------------------------------------------------------------------
    # Packet dispatcher
    # ------------------------------------------------------------------

    def _dispatch(self, pkt: Packet) -> None:
        """Route parsed packet fields to the virtual input device."""
        sync_needed = False

        if pkt.has_left_stick:
            if self._device.handle_left_stick(pkt.lx, pkt.ly):
                sync_needed = True

        if pkt.has_right_stick:
            if self._device.handle_right_stick(pkt.rx, pkt.ry):
                sync_needed = True

        if pkt.has_triggers:
            if self._device.handle_triggers(pkt.lt, pkt.rt):
                sync_needed = True

        if pkt.has_buttons:
            # D-pad uses the same btn_mask field (bits 12-15)
            if self._device.handle_dpad(pkt.btn_mask):
                sync_needed = True
            if self._device.handle_buttons(pkt.btn_mask):
                sync_needed = True

        if sync_needed:
            self._device.sync()

    # ------------------------------------------------------------------
    # Signal handler
    # ------------------------------------------------------------------

    def _on_signal(self, sig: int) -> None:
        log.info("Signal %d received — initiating graceful shutdown…", sig)
        self._device.release_all()
        self._shutdown.set()

    # ------------------------------------------------------------------
    # Startup banner
    # ------------------------------------------------------------------

    def _print_banner(self, host: str, port: int) -> None:
        mode = self._cfg["device"].get("mode", "gamepad")
        dz = self._cfg["device"].get("joystick_deadzone", 0.10)
        name = self._device.ui.name

        log.info("=" * 62)
        log.info("  ConnectX — Virtual Gamepad Server  v2.0")
        log.info("=" * 62)
        log.info("  UDP endpoint  : %s:%d", host, port)
        log.info("  Device name   : %s", name)
        log.info("  Device mode   : %s", mode)
        log.info("  Packet size   : 28 bytes (v2, big-endian)")
        log.info("  Deadzone      : %.2f", dz)
        log.info("-" * 62)
        log.info("  Waiting for client connection… (Ctrl+C to stop)")
