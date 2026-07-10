<div align="center">

# ⚡ ConnectX

### Kernel-Level Smartphone → Linux PC Virtual Gamepad

[![License: MIT](https://img.shields.io/badge/License-MIT-6C63FF.svg)](LICENSE)
[![Python 3.10+](https://img.shields.io/badge/Python-3.10%2B-3776AB.svg)](https://python.org)
[![Flutter 3+](https://img.shields.io/badge/Flutter-3%2B-02569B.svg)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Server-Linux%20%2F%20Xubuntu-FCC624.svg)](https://ubuntu.com)
[![Latency](https://img.shields.io/badge/Protocol-Raw%20UDP%20Binary-brightgreen.svg)](#binary-packet-protocol)
[![Ads](https://img.shields.io/badge/Ads-Zero-red.svg)](#)

**ConnectX** is a production-grade, 100% free, open-source virtual gamepad that transforms any Android or iOS smartphone into a high-performance Linux PC game controller over local Wi-Fi.

Input is injected **directly into the Linux kernel** at the hardware-device level via `/dev/uinput` (python-evdev) — bypassing all display-server abstraction layers. This makes it effective inside fullscreen OpenGL and Vulkan 3D applications (Minecraft Java Edition, Steam games, emulators) where GUI-automation libraries such as PyAutoGUI are completely inoperative.

Every datagram is serialised as a **fixed-length 19-byte binary packet** (not JSON or text) using Dart's `ByteData` API on the client and Python's `struct.unpack` on the server — minimising serialisation CPU cycles and maximising wire throughput.

</div>

---

## ✨ Feature Matrix

| Capability | Detail |
|---|---|
| 🔩 **Kernel-Level Emulation** | Creates a genuine `/dev/uinput` virtual keyboard + mouse. The OS kernel treats it as physical hardware. |
| ⚡ **Raw UDP Binary Protocol** | 19-byte fixed-length datagrams. No JSON, no text, no TCP handshake — the smallest possible wire format. |
| 🔢 **Packet Sequence Ordering** | 8-bit wrapping counter with modular arithmetic window. Stale or out-of-order packets are discarded at O(1). |
| 🎮 **Full Gamepad Layout** | Left virtual joystick (WASD), right relative touchpad (mouse look), ABXY action diamond. |
| ⚙️ **Externalised Config** | All keybindings live in `config.json`. Remap any direction or button to any evdev code without editing Python. |
| 🛡️ **Graceful SIGINT/SIGTERM** | Ghost key-hold prevention: all held keys are released and `/dev/uinput` is closed before process exit. |
| 🔋 **CPU-Efficient Server Loop** | 0.5 ms idle sleep in the processing spin-loop; separate OS thread for socket I/O. |
| 📱 **Cross-Platform Client** | Single Flutter codebase targets Android and iOS. |
| 🚫 **Zero Ads / Zero Tracking** | No analytics, no telemetry, no monetisation layer. MIT licensed. |

---

## 🏗️ Architecture — Data-Flow Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                       SMARTPHONE  (Flutter / Dart)                         │
│                                                                             │
│   ┌───────────────────┐   ┌────────────────────┐   ┌────────────────────┐  │
│   │   Virtual         │   │   Relative         │   │   ABXY Action      │  │
│   │   Joystick        │   │   Touchpad         │   │   Buttons          │  │
│   │  (X/Y −1.0→+1.0) │   │  (Δdx, Δdy px)     │   │  (A B X Y bitmask) │  │
│   └────────┬──────────┘   └─────────┬──────────┘   └────────┬───────────┘  │
│            │                        │                        │              │
│            └────────────────────────┴────────────────────────┘              │
│                                     │                                       │
│                          ┌──────────▼──────────┐                            │
│                          │     UdpService       │                            │
│                          │  ByteData serialiser │                            │
│                          │  19-byte big-endian  │                            │
│                          │  binary datagram     │                            │
│                          └──────────┬──────────┘                            │
└─────────────────────────────────────┼──────────────────────────────────────┘
                                      │
                         ╔════════════╧═══════════╗
                         ║   Wi-Fi LAN — UDP :8080 ║
                         ║   Raw binary datagrams  ║
                         ╚════════════╤═══════════╝
                                      │
┌─────────────────────────────────────┼──────────────────────────────────────┐
│                    LINUX PC  (Python 3 — server.py)                        │
│                                     │                                       │
│                          ┌──────────▼──────────┐                            │
│                          │  UdpReceiverThread   │  ← OS thread (socket I/O) │
│                          │  socket.recvfrom()   │                            │
│                          └──────────┬──────────┘                            │
│                                     │  collections.deque (maxlen=512)       │
│                          ┌──────────▼──────────┐                            │
│                          │   GamepadServer      │  ← Main thread             │
│                          │   spin-loop          │                            │
│                          │   struct.unpack()    │                            │
│                          │   seq-order guard    │                            │
│                          └──────────┬──────────┘                            │
│                                     │                                       │
│                          ┌──────────▼──────────┐                            │
│                          │  VirtualInputDevice  │                            │
│                          │  python-evdev UInput │                            │
│                          │  EV_KEY / EV_REL     │                            │
│                          └──────────┬──────────┘                            │
│                                     │                                       │
│                    ╔════════════════╧════════════════╗                      │
│                    ║       /dev/uinput               ║                      │
│                    ║  Linux Kernel Input Subsystem   ║                      │
│                    ╚════════════════╤════════════════╝                      │
│                                     │                                       │
│                    ╔════════════════╧════════════════╗                      │
│                    ║  X11 / Wayland Display Server   ║                      │
│                    ╚════════════════╤════════════════╝                      │
│                                     │                                       │
│                    ╔════════════════╧════════════════╗                      │
│                    ║    Minecraft Java Edition /      ║                      │
│                    ║    Any Linux 3D Application     ║                      │
│                    ╚═════════════════════════════════╝                      │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## 📦 Binary Packet Protocol

Every datagram is exactly **19 bytes**, big-endian, with no variable-length fields.

```
Offset  Size   Type      Field        Description
------  -----  --------  -----------  ------------------------------------
  0       1    uint8     seq          Monotonic 0-255 wrapping counter
  1       1    uint8     type_mask    OR of: 0x01=joystick 0x02=mouse 0x04=buttons
  2       4    float32   jx           Joystick X  (-1.0 … +1.0)
  6       4    float32   jy           Joystick Y  (-1.0 … +1.0)
 10       4    float32   mdx          Mouse delta X (logical pixels)
 14       4    float32   mdy          Mouse delta Y (logical pixels)
 18       1    uint8     btn_mask     bit0=A  bit1=B  bit2=X  bit3=Y
```

The server reads `type_mask` first and only dispatches the relevant handler — unused float fields are sent as `0.0` and ignored.

---

## 🛠️ Technical Stack

| Layer | Technology | Rationale |
|---|---|---|
| Mobile client | Flutter / Dart 3 | Single codebase, AOT-compiled, high-performance gesture engine |
| Binary framing | `dart:typed_data` ByteData | Zero-copy big-endian IEEE-754 serialisation |
| Transport | Raw UDP socket | Lowest latency; no connection handshake or stream fragmentation |
| Server runtime | Python 3.10+ | `evdev` bindings are CPython-native; asyncio not needed |
| Input backend | `python-evdev` / UInput | Direct kernel syscall — works in fullscreen 3D games |
| Concurrency | `threading` + `deque` | Lock-free producer/consumer between socket thread and input thread |
| Config | JSON (`config.json`) | Human-editable key remapping without source changes |

---

## 📋 System Requirements

### Linux PC (server)

| Requirement | Minimum |
|---|---|
| Operating System | Ubuntu 20.04 / Xubuntu 22.04 or any systemd-based distro |
| Python | 3.10 or newer |
| Kernel | 4.15+ (uinput module enabled — standard on all Ubuntu kernels) |
| Network | Wi-Fi or Ethernet on the same LAN as the smartphone |

### Smartphone (client)

| Requirement | Minimum |
|---|---|
| OS | Android 7.0+ or iOS 14+ |
| Flutter SDK | 3.0 or newer (for building from source) |
| Network | Same Wi-Fi LAN as the Linux PC |

---

## 🔐 Step 1 — Grant `/dev/uinput` Permissions (One-Time Setup)

By default `/dev/uinput` is only writable by `root`.  The following sequence creates a permanent `udev` rule that grants any member of the `input` group write access — **no `sudo` is ever needed at server runtime**.

```bash
# ── 1. Add your user to the 'input' group ──────────────────────────────────
sudo usermod -aG input $USER

# ── 2. Write the udev rule ─────────────────────────────────────────────────
echo 'KERNEL=="uinput", MODE="0660", GROUP="input", OPTIONS+="static_node=uinput"' \
  | sudo tee /etc/udev/rules.d/99-connectx.rules

# ── 3. Reload the udev rule-set without rebooting ──────────────────────────
sudo udevadm control --reload-rules
sudo udevadm trigger

# ── 4. Log out and back in (or reboot) so the group change takes effect ────
#    You MUST do this — group membership is evaluated at login time.
```

### Verify the setup

```bash
# Your username should appear after 'input'
groups $USER

# Should read: crw-rw---- 1 root input ... /dev/uinput
ls -la /dev/uinput
```

---

## 🚀 Step 2 — Install & Run the Python Server

```bash
# ── Clone the repository ───────────────────────────────────────────────────
git clone https://github.com/abhi6019-dev/connectx.git
cd connectx/virtual_gamepad/server

# ── Create an isolated virtual environment (recommended) ───────────────────
python3 -m venv venv
source venv/bin/activate

# ── Install the only runtime dependency ────────────────────────────────────
pip install -r requirements.txt
# Installs: evdev>=1.6.0

# ── Find your PC's IP address (needed for the phone app) ──────────────────
ip -4 addr show | grep inet
# Example output: inet 192.168.1.42/24 brd 192.168.1.255 scope global wlan0
#                        ^^^^^^^^^^^^ ← enter this in the app

# ── Start the server ───────────────────────────────────────────────────────
python3 server.py
```

**Expected startup output:**

```
10:05:01 [INFO] ============================================================
10:05:01 [INFO]   ConnectX — Virtual Gamepad Server
10:05:01 [INFO] ============================================================
10:05:01 [INFO]   UDP endpoint : 0.0.0.0:8080
10:05:01 [INFO]   Device name  : ConnectX-Virtual-Gamepad
10:05:01 [INFO]   Packet size  : 19 bytes (binary, big-endian)
10:05:01 [INFO]   Sensitivity  : 2.0x
10:05:01 [INFO]   Deadzone     : 0.25
10:05:01 [INFO] ------------------------------------------------------------
10:05:01 [INFO]   Waiting for client connection… (Ctrl+C to stop)
```

### Custom config path

```bash
python3 server.py /path/to/my_config.json
```

---

## 📱 Step 3 — Build & Install the Flutter Client

### Prerequisites

```bash
# Install Flutter SDK — see https://docs.flutter.dev/get-started/install/linux
# Verify installation
flutter doctor

# Connect your Android phone via USB with USB Debugging enabled, or
# set up a wireless debug connection with:
adb tcpip 5555
adb connect <phone-ip>:5555
```

### Build and run

```bash
cd connectx/virtual_gamepad/client

# Resolve Dart/Flutter package dependencies
flutter pub get

# Run directly on a connected device (debug mode)
flutter run

# Build an optimised release APK for permanent installation
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk

# Install the release APK onto the connected device
flutter install --release
```

---

## 🔗 Step 4 — Pair Client & Server

1. Launch ConnectX on your smartphone.
2. On the **connection screen**, enter:
   - **Server IP** — the address shown by `ip -4 addr show` (e.g. `192.168.1.42`)
   - **Port** — `8080` (default; change in `config.json` if needed)
3. Tap **Connect**.
4. The controller screen appears — you are now live.

> 💡 **Tip:** Both devices must be on the **same Wi-Fi network** (or a direct AP connection). The server does not require internet access.

---

## 🎮 Default Button Mapping — Minecraft Java Edition

| Phone Input | Server Action | Minecraft Function |
|---|---|---|
| **Joystick ↑** | `KEY_W` (hold) | Walk Forward |
| **Joystick ↓** | `KEY_S` (hold) | Walk Backward |
| **Joystick ←** | `KEY_A` (hold) | Strafe Left |
| **Joystick →** | `KEY_D` (hold) | Strafe Right |
| **Touchpad drag** | `REL_X` / `REL_Y` | Camera / Look Around |
| **Button A** | `KEY_SPACE` | Jump |
| **Button B** | `KEY_LEFTSHIFT` | Crouch / Sneak |
| **Button X** | `KEY_E` | Open Inventory |
| **Button Y** | `BTN_LEFT` (click) | Attack / Mine |

### Minecraft sensitivity fine-tuning

Inside Minecraft: **Options → Mouse Settings**

| Setting | Recommended value |
|---|---|
| Sensitivity | 85 – 100% |
| Mouse Acceleration | Off |
| Raw Input | On |

Adjust `mouse_sensitivity` in `config.json` (server-side multiplier) and Minecraft's own sensitivity slider together until aiming feels natural.

---

## ⚙️ Remapping Keybindings

Edit `server/config.json` — the server reads this file on every start:

```json
{
  "bindings": {
    "joystick": {
      "up":    "KEY_W",
      "down":  "KEY_S",
      "left":  "KEY_A",
      "right": "KEY_D"
    },
    "button_order": ["A", "B", "X", "Y"],
    "buttons": {
      "A": "KEY_SPACE",
      "B": "KEY_LEFTSHIFT",
      "X": "KEY_E",
      "Y": "BTN_LEFT"
    }
  }
}
```

Use any constant from the [Linux input event codes header](https://github.com/torvalds/linux/blob/master/include/uapi/linux/input-event-codes.h). Examples: `KEY_F`, `KEY_LCTRL`, `BTN_RIGHT`, `KEY_1`.

> ⚠️ `button_order` defines the bitmask bit-position of each button label.
> The order `["A","B","X","Y"]` means A=bit0, B=bit1, X=bit2, Y=bit3.
> **Do not reorder this array** unless you also change the client source.

---

## 📁 Project Structure

```
connectx/virtual_gamepad/
├── LICENSE
├── README.md
│
├── server/
│   ├── server.py          # Threaded UDP → evdev input injection engine
│   ├── config.json        # Externalised keybinding map
│   └── requirements.txt   # evdev>=1.6.0
│
└── client/
    ├── pubspec.yaml
    └── lib/
        ├── main.dart                    # App entry; Material 3 dark theme; orientation lock
        ├── connection_screen.dart       # IP/Port configuration modal with validation
        ├── gamepad_screen.dart          # Main controller layout & input pipeline
        ├── udp_service.dart             # Binary packet serialiser & UDP singleton
        └── widgets/
            ├── joystick.dart            # Custom joystick: CustomPainter + animated thumb
            └── action_button.dart       # Mechanical-style action button with glow
```

---

## 🤝 Contributing

Contributions, bug reports, and feature proposals are very welcome.

1. **Fork** this repository
2. **Create** a branch: `git checkout -b feat/your-feature-name`
3. **Commit** with a clear message: `git commit -m "feat: add turbo button support"`
4. **Push** and open a **Pull Request** against `main`

Please follow:
- [PEP 8](https://peps.python.org/pep-0008/) for Python (enforced by `ruff`)
- [Effective Dart](https://dart.dev/effective-dart) for Flutter/Dart
- Conventional Commits (`feat:`, `fix:`, `docs:`, `refactor:`)

---

## 📄 License

```
MIT License

Copyright (c) 2026 ConnectX Contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

<div align="center">

Built for the open-source Linux gaming community. Zero ads. Zero compromise.

**ConnectX** · [Report a Bug](../../issues) · [Request a Feature](../../issues)

</div>
