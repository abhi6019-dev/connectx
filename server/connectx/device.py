"""
ConnectX — Virtual Input Device
==================================
Implements two device personalities selectable via ``config.json``:

**Gamepad mode** (``"mode": "gamepad"``, default)
    Registers a full Xbox 360-compatible UInput device with:
    - ``EV_ABS`` axes: ABS_X/Y (left stick), ABS_RX/RY (right stick),
      ABS_Z/RZ (triggers 0-255), ABS_HAT0X/Y (D-pad hat switch)
    - ``EV_KEY`` buttons: BTN_SOUTH/EAST/NORTH/WEST (ABXY),
      BTN_TL/TR (LB/RB), BTN_TL2/TR2 (LT/RT digital),
      BTN_SELECT, BTN_START, BTN_THUMBL/R, BTN_MODE (Guide)

    SDL2, Steam Input, and any Linux game using ``/dev/input/js*`` or
    ``/dev/input/event*`` will enumerate this as a hardware Xbox gamepad.

**Keyboard mode** (``"mode": "keyboard"``)
    Preserves the original ConnectX v1 behaviour: left stick → WASD keys,
    touchpad → REL_X/Y mouse, ABXY → configurable key bindings.
    Use this for Minecraft Java Edition (which has no native gamepad API)
    without a controller mod.
"""

import logging


from evdev import UInput, ecodes, AbsInfo

from .config import resolve_ecode

log = logging.getLogger("connectx.device")

# ---------------------------------------------------------------------------
# Axis scaling constants
# ---------------------------------------------------------------------------

#: Half-range used for stick axes (matches Xbox 360 standard ±32767).
_AXIS_MAX: int = 32767

#: Full range for trigger axes (0 → 255, Xbox 360 standard).
_TRIGGER_MAX: int = 255

#: Analogue threshold above which LT/RT also fire digital BTN_TL2/TR2.
_TRIGGER_DIGITAL_THRESHOLD: float = 0.5


def _f_to_stick(value: float) -> int:
    """Map a normalised float [−1.0, +1.0] to a stick integer [−32767, +32767]."""
    return int(max(-1.0, min(1.0, value)) * _AXIS_MAX)


def _f_to_trigger(value: float) -> int:
    """Map a normalised float [0.0, +1.0] to a trigger integer [0, 255]."""
    return int(max(0.0, min(1.0, value)) * _TRIGGER_MAX)


# ---------------------------------------------------------------------------
# Gamepad device (Xbox 360-compatible)
# ---------------------------------------------------------------------------


class VirtualGamepad:
    """Full Xbox 360-compatible UInput gamepad device.

    Uses ``EV_ABS`` axes and ``BTN_GAMEPAD`` family buttons so that SDL2,
    Steam Input, and all Linux games enumerate it as real hardware.

    Attributes:
        ui (UInput): Underlying evdev UInput instance.
        deadzone (float): Stick magnitude below which centre is assumed.
    """

    def __init__(self, cfg: dict) -> None:
        dev_cfg = cfg["device"]
        self.deadzone: float = float(dev_cfg.get("joystick_deadzone", 0.10))

        # Absolute axis capability set — mirrors Xbox 360 HID descriptor
        abs_capabilities = [
            (
                ecodes.ABS_X,
                AbsInfo(
                    value=0,
                    min=-_AXIS_MAX,
                    max=_AXIS_MAX,
                    fuzz=16,
                    flat=128,
                    resolution=0,
                ),
            ),
            (
                ecodes.ABS_Y,
                AbsInfo(
                    value=0,
                    min=-_AXIS_MAX,
                    max=_AXIS_MAX,
                    fuzz=16,
                    flat=128,
                    resolution=0,
                ),
            ),
            (
                ecodes.ABS_RX,
                AbsInfo(
                    value=0,
                    min=-_AXIS_MAX,
                    max=_AXIS_MAX,
                    fuzz=16,
                    flat=128,
                    resolution=0,
                ),
            ),
            (
                ecodes.ABS_RY,
                AbsInfo(
                    value=0,
                    min=-_AXIS_MAX,
                    max=_AXIS_MAX,
                    fuzz=16,
                    flat=128,
                    resolution=0,
                ),
            ),
            (
                ecodes.ABS_Z,
                AbsInfo(
                    value=0,
                    min=0,
                    max=_TRIGGER_MAX,
                    fuzz=0,
                    flat=0,
                    resolution=0,
                ),
            ),
            (
                ecodes.ABS_RZ,
                AbsInfo(
                    value=0,
                    min=0,
                    max=_TRIGGER_MAX,
                    fuzz=0,
                    flat=0,
                    resolution=0,
                ),
            ),
            (
                ecodes.ABS_HAT0X,
                AbsInfo(value=0, min=-1, max=1, fuzz=0, flat=0, resolution=0),
            ),
            (
                ecodes.ABS_HAT0Y,
                AbsInfo(value=0, min=-1, max=1, fuzz=0, flat=0, resolution=0),
            ),
        ]

        btn_capabilities = [
            ecodes.BTN_SOUTH,  # A
            ecodes.BTN_EAST,  # B
            ecodes.BTN_NORTH,  # X
            ecodes.BTN_WEST,  # Y
            ecodes.BTN_TL,  # LB
            ecodes.BTN_TR,  # RB
            ecodes.BTN_TL2,  # LT (digital threshold)
            ecodes.BTN_TR2,  # RT (digital threshold)
            ecodes.BTN_SELECT,  # View / Back
            ecodes.BTN_START,  # Menu / Start
            ecodes.BTN_THUMBL,  # L3
            ecodes.BTN_THUMBR,  # R3
            ecodes.BTN_MODE,  # Guide / Xbox button
        ]

        capabilities = {
            ecodes.EV_ABS: abs_capabilities,
            ecodes.EV_KEY: btn_capabilities,
        }

        device_name: str = dev_cfg.get("name", "ConnectX-Xbox-Gamepad")

        try:
            self.ui = UInput(
                capabilities,
                name=device_name,
                vendor=0x045E,  # Microsoft
                product=0x028E,  # Xbox 360 Controller
                version=0x0114,
            )
        except PermissionError:
            _print_permission_hint()
            raise
        except Exception as exc:
            log.error("Failed to create UInput gamepad device: %s", exc)
            raise

        # Per-axis last-written state to suppress redundant kernel writes
        self._last_lx: int = 0
        self._last_ly: int = 0
        self._last_rx: int = 0
        self._last_ry: int = 0
        self._last_lt: int = 0
        self._last_rt: int = 0
        self._last_hat_x: int = 0
        self._last_hat_y: int = 0

        # Per-button state (0=released, 1=pressed)
        self._btn_state: dict[int, int] = {
            code: 0 for code in btn_capabilities
        }

        log.info("Gamepad device '%s' created (Xbox 360 profile)", device_name)

    # ------------------------------------------------------------------
    # Axis handlers
    # ------------------------------------------------------------------

    def handle_left_stick(self, lx: float, ly: float) -> bool:
        """Inject left-stick absolute axis events.

        Args:
            lx: Horizontal axis (−1.0 left … +1.0 right).
            ly: Vertical axis   (−1.0 up   … +1.0 down).

        Returns:
            ``True`` if any axis value changed.
        """
        ax = _f_to_stick(lx)
        ay = _f_to_stick(ly)
        changed = False
        if ax != self._last_lx:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_X, ax)
            self._last_lx = ax
            changed = True
        if ay != self._last_ly:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_Y, ay)
            self._last_ly = ay
            changed = True
        return changed

    def handle_right_stick(self, rx: float, ry: float) -> bool:
        """Inject right-stick absolute axis events.

        Args:
            rx: Horizontal axis (−1.0 left … +1.0 right).
            ry: Vertical axis   (−1.0 up   … +1.0 down).

        Returns:
            ``True`` if any axis value changed.
        """
        ax = _f_to_stick(rx)
        ay = _f_to_stick(ry)
        changed = False
        if ax != self._last_rx:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_RX, ax)
            self._last_rx = ax
            changed = True
        if ay != self._last_ry:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_RY, ay)
            self._last_ry = ay
            changed = True
        return changed

    def handle_triggers(self, lt: float, rt: float) -> bool:
        """Inject trigger absolute axis events and digital thresholds.

        Each trigger axis (ABS_Z for LT, ABS_RZ for RT) carries an
        analogue value 0–255.  When the trigger exceeds 50% of its range,
        the corresponding digital button (BTN_TL2 / BTN_TR2) is also fired
        — this ensures compatibility with games that only poll digital events.

        Args:
            lt: Left  trigger (0.0 … 1.0).
            rt: Right trigger (0.0 … 1.0).

        Returns:
            ``True`` if any value changed.
        """
        at_lt = _f_to_trigger(lt)
        at_rt = _f_to_trigger(rt)
        changed = False

        if at_lt != self._last_lt:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_Z, at_lt)
            self._last_lt = at_lt
            changed = True
            # Also fire digital event at threshold
            digital_lt = 1 if lt >= _TRIGGER_DIGITAL_THRESHOLD else 0
            self._write_btn(ecodes.BTN_TL2, digital_lt)

        if at_rt != self._last_rt:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_RZ, at_rt)
            self._last_rt = at_rt
            changed = True
            digital_rt = 1 if rt >= _TRIGGER_DIGITAL_THRESHOLD else 0
            self._write_btn(ecodes.BTN_TR2, digital_rt)

        return changed

    def handle_dpad(self, btn_mask: int) -> bool:
        """Inject D-pad hat-switch axis events from btn_mask bits 12–15.

        Bit 12: UP   → ABS_HAT0Y = −1
        Bit 13: DOWN → ABS_HAT0Y = +1
        Bit 14: LEFT → ABS_HAT0X = −1
        Bit 15: RIGHT→ ABS_HAT0X = +1
        Diagonal combinations are supported.

        Args:
            btn_mask: Full 16-bit button bitmask from the packet.

        Returns:
            ``True`` if hat values changed.
        """
        from .protocol import DPAD_UP, DPAD_DOWN, DPAD_LEFT, DPAD_RIGHT

        up = bool(btn_mask & DPAD_UP)
        down = bool(btn_mask & DPAD_DOWN)
        left = bool(btn_mask & DPAD_LEFT)
        right = bool(btn_mask & DPAD_RIGHT)

        hat_x = (1 if right else 0) - (1 if left else 0)
        hat_y = (1 if down else 0) - (1 if up else 0)

        changed = False
        if hat_x != self._last_hat_x:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_HAT0X, hat_x)
            self._last_hat_x = hat_x
            changed = True
        if hat_y != self._last_hat_y:
            self.ui.write(ecodes.EV_ABS, ecodes.ABS_HAT0Y, hat_y)
            self._last_hat_y = hat_y
            changed = True
        return changed

    def handle_buttons(self, btn_mask: int) -> bool:
        """Inject digital button events from the 16-bit bitmask.

        Only bits 0–11 (A/B/X/Y/LB/RB/Select/Start/L3/R3) are handled here;
        D-pad (bits 12–15) is handled by :meth:`handle_dpad`.
        LT/RT digital (bits 6–7) are managed by :meth:`handle_triggers`.

        Args:
            btn_mask: Full 16-bit button bitmask from the packet.

        Returns:
            ``True`` if any button state changed.
        """
        from .protocol import (
            BTN_A,
            BTN_B,
            BTN_X,
            BTN_Y,
            BTN_LB,
            BTN_RB,
            BTN_SELECT,
            BTN_START,
            BTN_L3,
            BTN_R3,
        )

        mapping = [
            (BTN_A, ecodes.BTN_SOUTH),
            (BTN_B, ecodes.BTN_EAST),
            (BTN_X, ecodes.BTN_NORTH),
            (BTN_Y, ecodes.BTN_WEST),
            (BTN_LB, ecodes.BTN_TL),
            (BTN_RB, ecodes.BTN_TR),
            (BTN_SELECT, ecodes.BTN_SELECT),
            (BTN_START, ecodes.BTN_START),
            (BTN_L3, ecodes.BTN_THUMBL),
            (BTN_R3, ecodes.BTN_THUMBR),
        ]

        changed = False
        for proto_bit, evdev_code in mapping:
            desired = 1 if (btn_mask & proto_bit) else 0
            if self._write_btn(evdev_code, desired):
                changed = True
        return changed

    # ------------------------------------------------------------------
    # Helpers
    # ------------------------------------------------------------------

    def _write_btn(self, code: int, value: int) -> bool:
        """Emit EV_KEY only on state transitions."""
        if self._btn_state.get(code) == value:
            return False
        self.ui.write(ecodes.EV_KEY, code, value)
        self._btn_state[code] = value
        return True

    def sync(self) -> None:
        """Flush buffered kernel events with an EV_SYN synchronisation."""
        self.ui.syn()

    def release_all(self) -> None:
        """Release all held inputs — called on shutdown to prevent ghost state."""
        # Release all buttons
        any_change = False
        for code, state in self._btn_state.items():
            if state != 0:
                self.ui.write(ecodes.EV_KEY, code, 0)
                self._btn_state[code] = 0
                any_change = True

        # Centre all axes
        for abs_code, cur_val in [
            (ecodes.ABS_X, self._last_lx),
            (ecodes.ABS_Y, self._last_ly),
            (ecodes.ABS_RX, self._last_rx),
            (ecodes.ABS_RY, self._last_ry),
            (ecodes.ABS_Z, self._last_lt),
            (ecodes.ABS_RZ, self._last_rt),
            (ecodes.ABS_HAT0X, self._last_hat_x),
            (ecodes.ABS_HAT0Y, self._last_hat_y),
        ]:
            if cur_val != 0:
                self.ui.write(ecodes.EV_ABS, abs_code, 0)
                any_change = True

        if any_change:
            self.ui.syn()

    def close(self) -> None:
        """Release all inputs and destroy the virtual device."""
        self.release_all()
        self.ui.close()


# ---------------------------------------------------------------------------
# Legacy keyboard + mouse device (v1 compatibility)
# ---------------------------------------------------------------------------


class VirtualKeyboard:
    """Legacy keyboard + mouse virtual device (ConnectX v1 mode).

    Preserves the original keyboard-WASD + relative-mouse behaviour for
    Minecraft Java Edition and other keyboard-driven applications.

    Left stick → WASD digital key hold
    Right stick → REL_X / REL_Y relative mouse movement
    Buttons     → Configurable key/button codes from ``config.json``
    """

    def __init__(self, cfg: dict) -> None:
        dev_cfg = cfg["device"]
        bindings = cfg["bindings"]

        self.sensitivity: float = float(dev_cfg.get("mouse_sensitivity", 2.0))
        self.deadzone: float = float(dev_cfg.get("joystick_deadzone", 0.25))

        # Resolve joystick direction keys
        self.joystick_map: dict[str, int] = {
            direction: resolve_ecode(key_name)
            for direction, key_name in bindings["joystick"].items()
        }

        # Ordered [A, B, X, Y] button codes
        btn_names: list[str] = bindings.get(
            "button_order", ["A", "B", "X", "Y"]
        )
        self.button_codes: list[int] = [
            resolve_ecode(bindings["buttons"][label]) for label in btn_names
        ]

        all_key_codes = list(self.joystick_map.values()) + self.button_codes
        for extra in (ecodes.BTN_RIGHT, ecodes.BTN_MIDDLE):
            if extra not in all_key_codes:
                all_key_codes.append(extra)

        capabilities = {
            ecodes.EV_KEY: all_key_codes,
            ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y, ecodes.REL_WHEEL],
        }

        device_name: str = dev_cfg.get("name", "ConnectX-Keyboard-Mouse")

        try:
            self.ui = UInput(capabilities, name=device_name)
        except PermissionError:
            _print_permission_hint()
            raise

        self._key_state: dict[int, int] = {code: 0 for code in all_key_codes}
        log.info("Keyboard device '%s' created (legacy mode)", device_name)

    def handle_left_stick(self, lx: float, ly: float) -> bool:
        dz = self.deadzone
        changed = False
        if self._write_key(self.joystick_map["up"], 1 if ly < -dz else 0):
            changed = True
        if self._write_key(self.joystick_map["down"], 1 if ly > dz else 0):
            changed = True
        if self._write_key(self.joystick_map["left"], 1 if lx < -dz else 0):
            changed = True
        if self._write_key(self.joystick_map["right"], 1 if lx > dz else 0):
            changed = True
        return changed

    def handle_right_stick(self, rx: float, ry: float) -> bool:
        """Right stick → relative mouse movement (camera look)."""
        dx = int(rx * self.sensitivity * 8)
        dy = int(ry * self.sensitivity * 8)
        if dx == 0 and dy == 0:
            return False
        if dx != 0:
            self.ui.write(ecodes.EV_REL, ecodes.REL_X, dx)
        if dy != 0:
            self.ui.write(ecodes.EV_REL, ecodes.REL_Y, dy)
        return True

    def handle_triggers(self, lt: float, rt: float) -> bool:
        """Triggers not mapped in keyboard mode (no-op)."""
        return False

    def handle_dpad(self, btn_mask: int) -> bool:
        """D-pad not mapped in keyboard mode (no-op — extend config to add)."""
        return False

    def handle_buttons(self, btn_mask: int) -> bool:
        changed = False
        for i, code in enumerate(self.button_codes):
            desired = 1 if (btn_mask >> i) & 0x01 else 0
            if self._write_key(code, desired):
                changed = True
        return changed

    def _write_key(self, code: int, value: int) -> bool:
        if self._key_state.get(code) == value:
            return False
        self.ui.write(ecodes.EV_KEY, code, value)
        self._key_state[code] = value
        return True

    def sync(self) -> None:
        self.ui.syn()

    def release_all(self) -> None:
        any_held = False
        for code, state in self._key_state.items():
            if state != 0:
                self.ui.write(ecodes.EV_KEY, code, 0)
                self._key_state[code] = 0
                any_held = True
        if any_held:
            self.ui.syn()

    def close(self) -> None:
        self.release_all()
        self.ui.close()


# ---------------------------------------------------------------------------
# Factory
# ---------------------------------------------------------------------------


def create_device(cfg: dict) -> "VirtualGamepad | VirtualKeyboard":
    """Instantiate the correct device based on ``config.json`` ``mode``.

    Args:
        cfg: Validated configuration dictionary.

    Returns:
        A :class:`VirtualGamepad` (default) or :class:`VirtualKeyboard`
        instance depending on ``cfg["device"]["mode"]``.
    """
    mode = cfg["device"].get("mode", "gamepad").lower()
    if mode == "keyboard":
        log.info("Device mode: keyboard (legacy v1)")
        return VirtualKeyboard(cfg)
    log.info("Device mode: gamepad (Xbox 360 — all PC games compatible)")
    return VirtualGamepad(cfg)


# ---------------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------------


def _print_permission_hint() -> None:
    log.error(
        "Permission denied accessing /dev/uinput.\n"
        "Run setup.sh once (or these commands manually):\n"
        "  sudo usermod -aG input $USER\n"
        '  echo \'KERNEL=="uinput", MODE="0660", GROUP="input"\''
        " | sudo tee /etc/udev/rules.d/99-connectx.rules\n"
        "  sudo udevadm control --reload-rules && sudo udevadm trigger\n"
        "  # Then log out and back in."
    )
