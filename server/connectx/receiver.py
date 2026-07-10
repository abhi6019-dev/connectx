"""
ConnectX — Async UDP Receiver
================================
Implements the asyncio ``DatagramProtocol`` that receives incoming
datagrams on the server's UDP endpoint and feeds them into an
``asyncio.Queue`` for consumption by the main processing loop.

Design
------
``asyncio.DatagramProtocol.datagram_received`` is invoked by the event
loop's I/O selector with zero blocking — no OS thread is required.
The bounded ``asyncio.Queue(maxsize=512)`` is used as the producer/
consumer channel; if the queue is full, ``put_nowait`` silently discards
the oldest *attempted* put (``QueueFull`` is caught) to always prefer
the most recent input over stale buffered packets.
"""

import asyncio
import logging

log = logging.getLogger("connectx.receiver")


class UdpReceiverProtocol(asyncio.DatagramProtocol):
    """asyncio ``DatagramProtocol`` that enqueues received datagrams.

    Attributes:
        queue (asyncio.Queue[bytes]): Bounded FIFO shared with the server loop.
    """

    def __init__(self, queue: "asyncio.Queue[bytes]") -> None:
        self.queue = queue
        self._transport: asyncio.BaseTransport | None = None

    # ------------------------------------------------------------------
    # Protocol callbacks (called by the event loop)
    # ------------------------------------------------------------------

    def connection_made(self, transport: asyncio.BaseTransport) -> None:
        self._transport = transport
        addr = transport.get_extra_info("sockname")
        log.info("UDP socket bound to %s:%d", addr[0], addr[1])

    def datagram_received(self, data: bytes, addr: tuple) -> None:
        """Enqueue the datagram; silently drop if queue is full."""
        try:
            self.queue.put_nowait(data)
        except asyncio.QueueFull:
            # Discard oldest packet — keep freshest input
            try:
                self.queue.get_nowait()
            except asyncio.QueueEmpty:
                pass
            self.queue.put_nowait(data)

    def error_received(self, exc: Exception) -> None:
        """Log, but do not crash on UDP-layer errors (e.g. ICMP unreachable)."""
        log.warning("UDP protocol error: %s", exc)

    def connection_lost(self, exc: Exception | None) -> None:
        if exc:
            log.warning("UDP connection lost: %s", exc)
