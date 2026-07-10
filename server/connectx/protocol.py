"""
ConnectX — Binary Packet Protocol (v2)
========================================
Defines the wire format shared between the Flutter client and Python server.

Packet Layout — 28 bytes, big-endian
--------------------------------------
Offset  Size  Type      Field        Description
------  ----  --------  -----------  ----------------------------------------
  0       1   uint8     seq          Monotonic 0-255 wrapping sequence counter
  1       1   uint8     type_mask    OR-combined payload-present flags (see TYPE_*)
  2       4   float32   lx           Left  stick X  (−1.0 … +1.0)
  6       4   float32   ly           Left  stick Y  (−1.0 … +1.0)
 10       4   float32   rx           Right stick X  (−1.0 … +1.0)
 14       4   float32   ry           Right stick Y  (−1.0 … +1.0)
 18       4   float32   lt           Left  trigger   (0.0 … +1.0)
 22       4   float32   rt           Right trigger   (0.0 … +1.0)
 26       2   uint16    btn_mask     16-bit button + D-pad bitmask (see BTN_*)

Total: exactly 28 bytes per datagram.

type_mask flags
---------------
TYPE_LEFT_STICK  = 0x01  — lx, ly fields are meaningful
TYPE_RIGHT_STICK = 0x02  — rx, ry fields are meaningful
TYPE_TRIGGERS    = 0x04  — lt, rt fields are meaningful
TYPE_BUTTONS     = 0x08  — btn_mask field is meaningful

btn_mask bits (uint16, big-endian)
-----------------------------------
Bit  Constant       Xbox Label    Linux evdev constant
---  -------------- ------------- --------------------
  0  BTN_A          A             BTN_SOUTH
  1  BTN_B          B             BTN_EAST
  2  BTN_X          X             BTN_NORTH
  3  BTN_Y          Y             BTN_WEST
  4  BTN_LB         LB            BTN_TL
  5  BTN_RB         RB            BTN_TR
  6  BTN_LT_DIGITAL LT (digital)  BTN_TL2
  7  BTN_RT_DIGITAL RT (digital)  BTN_TR2
  8  BTN_SELECT     View/Back     BTN_SELECT
  9  BTN_START      Menu/Start    BTN_START
 10  BTN_L3         L3 (LS press) BTN_THUMBL
 11  BTN_R3         R3 (RS press) BTN_THUMBR
 12  DPAD_UP        D-pad Up      ABS_HAT0Y = −1
 13  DPAD_DOWN      D-pad Down    ABS_HAT0Y = +1
 14  DPAD_LEFT      D-pad Left    ABS_HAT0X = −1
 15  DPAD_RIGHT     D-pad Right   ABS_HAT0X = +1
"""

import struct

# ---------------------------------------------------------------------------
# Wire format
# ---------------------------------------------------------------------------

#: Struct format string: big-endian, see field table above.
#: B=uint8, f=float32, H=uint16
PACKET_FORMAT: str = ">BBffffffH"

#: Total datagram size in bytes (must equal 28).
PACKET_SIZE: int = struct.calcsize(PACKET_FORMAT)
assert PACKET_SIZE == 28, f"Unexpected packet size: {PACKET_SIZE}"

# ---------------------------------------------------------------------------
# type_mask flags
# ---------------------------------------------------------------------------

TYPE_LEFT_STICK: int = 0x01
TYPE_RIGHT_STICK: int = 0x02
TYPE_TRIGGERS: int = 0x04
TYPE_BUTTONS: int = 0x08

# ---------------------------------------------------------------------------
# btn_mask bit positions (uint16)
# ---------------------------------------------------------------------------

BTN_A: int = 0x0001  # A  — BTN_SOUTH
BTN_B: int = 0x0002  # B  — BTN_EAST
BTN_X: int = 0x0004  # X  — BTN_NORTH
BTN_Y: int = 0x0008  # Y  — BTN_WEST
BTN_LB: int = 0x0010  # LB — BTN_TL
BTN_RB: int = 0x0020  # RB — BTN_TR
BTN_LT_DIGITAL: int = 0x0040  # LT (digital threshold) — BTN_TL2
BTN_RT_DIGITAL: int = 0x0080  # RT (digital threshold) — BTN_TR2
BTN_SELECT: int = 0x0100  # View / Back — BTN_SELECT
BTN_START: int = 0x0200  # Menu / Start — BTN_START
BTN_L3: int = 0x0400  # L3 / LS press — BTN_THUMBL
BTN_R3: int = 0x0800  # R3 / RS press — BTN_THUMBR
DPAD_UP: int = 0x1000  # D-pad Up    → ABS_HAT0Y = −1
DPAD_DOWN: int = 0x2000  # D-pad Down  → ABS_HAT0Y = +1
DPAD_LEFT: int = 0x4000  # D-pad Left  → ABS_HAT0X = −1
DPAD_RIGHT: int = 0x8000  # D-pad Right → ABS_HAT0X = +1


# ---------------------------------------------------------------------------
# Parsed packet dataclass (lightweight, no external deps)
# ---------------------------------------------------------------------------


class Packet:
    """Parsed representation of a single ConnectX datagram.

    Attributes correspond 1-to-1 with the wire-format fields documented
    at the top of this module.
    """

    __slots__ = (
        "seq",
        "type_mask",
        "lx",
        "ly",
        "rx",
        "ry",
        "lt",
        "rt",
        "btn_mask",
    )

    def __init__(
        self,
        seq: int,
        type_mask: int,
        lx: float,
        ly: float,
        rx: float,
        ry: float,
        lt: float,
        rt: float,
        btn_mask: int,
    ) -> None:
        self.seq = seq
        self.type_mask = type_mask
        self.lx = lx
        self.ly = ly
        self.rx = rx
        self.ry = ry
        self.lt = lt
        self.rt = rt
        self.btn_mask = btn_mask

    # ------------------------------------------------------------------
    # Convenience bit tests
    # ------------------------------------------------------------------

    @property
    def has_left_stick(self) -> bool:
        return bool(self.type_mask & TYPE_LEFT_STICK)

    @property
    def has_right_stick(self) -> bool:
        return bool(self.type_mask & TYPE_RIGHT_STICK)

    @property
    def has_triggers(self) -> bool:
        return bool(self.type_mask & TYPE_TRIGGERS)

    @property
    def has_buttons(self) -> bool:
        return bool(self.type_mask & TYPE_BUTTONS)

    def btn(self, mask: int) -> bool:
        """Return True if the given btn_mask bit(s) are set."""
        return bool(self.btn_mask & mask)

    def __repr__(self) -> str:  # pragma: no cover
        return (
            f"Packet(seq={self.seq}, type_mask=0x{self.type_mask:02X}, "
            f"lx={self.lx:.2f}, ly={self.ly:.2f}, "
            f"rx={self.rx:.2f}, ry={self.ry:.2f}, "
            f"lt={self.lt:.2f}, rt={self.rt:.2f}, "
            f"btn_mask=0x{self.btn_mask:04X})"
        )


def unpack(data: bytes) -> "Packet | None":
    """Unpack raw bytes into a :class:`Packet`, or return ``None`` on error.

    Args:
        data: Raw datagram bytes from the UDP socket.

    Returns:
        A :class:`Packet` instance, or ``None`` if the data is too short
        or structurally malformed (corrupted datagram).
    """
    if len(data) < PACKET_SIZE:
        return None
    try:
        fields = struct.unpack(PACKET_FORMAT, data[:PACKET_SIZE])
    except struct.error:
        return None
    return Packet(*fields)
