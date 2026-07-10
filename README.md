<div align="center">

# ⚡ ConnectX

### Kernel-Level Android → Linux PC Virtual Xbox Gamepad

[![License: MIT](https://img.shields.io/badge/License-MIT-6C63FF.svg)](LICENSE)
[![Python 3.10+](https://img.shields.io/badge/Python-3.10%2B-3776AB.svg)](https://python.org)
[![Flutter 3+](https://img.shields.io/badge/Flutter-3%2B-02569B.svg)](https://flutter.dev)
[![Platform](https://img.shields.io/badge/Server-Linux%20%2F%20Ubuntu-FCC624.svg)](https://ubuntu.com)
[![Protocol](https://img.shields.io/badge/Protocol-Raw%20UDP%20Binary%2028B-brightgreen.svg)](#binary-packet-protocol)
[![CI](https://img.shields.io/github/actions/workflow/status/yourusername/connectx/ci.yml?label=CI)](https://github.com/yourusername/connectx/actions)
[![Ads](https://img.shields.io/badge/Ads-Zero-red.svg)](#)

**ConnectX** is a production-grade, 100% free, open-source virtual gamepad that transforms any Android smartphone into a **full Xbox 360-compatible Linux PC game controller** over local Wi-Fi.

Input is injected **directly into the Linux kernel** at the hardware-device level via `/dev/uinput` (python-evdev) as a genuine Xbox 360 controller — making it compatible with **all PC games** on Linux: Steam, SDL2 titles, emulators, and any game framework that reads `/dev/input/js*` or `/dev/input/event*`.

Every datagram is serialised as a **fixed-length 28-byte binary packet** using Dart's `ByteData` API on the client and Python's `struct.unpack` on the server, minimising CPU cycles and wire overhead.

</div>

---

## ✨ Feature Matrix

| Capability | Detail |
|---|---|
| 🎮 **True Xbox 360 Gamepad** | Registers as genuine hardware via `/dev/uinput` with Xbox 360 VID/PID. SDL2, Steam Input, and all Linux games enumerate it as a real controller. |
| 🔩 **Kernel-Level Injection** | `EV_ABS` axes (sticks + triggers) and `BTN_GAMEPAD` family — not simulated keystrokes. |
| ⚡ **28-Byte Binary Protocol** | Fixed-length datagrams over raw UDP. No JSON, no text, no TCP handshake. |
| 🕹️ **Dual Analogue Thumbsticks** | Left stick (ABS_X/Y) + Right stick (ABS_RX/RY) — full ±32767 range. |
| 🎯 **Analogue Triggers** | LT/RT as ABS_Z/RZ (0–255) + digital threshold events (BTN_TL2/TR2). |
| ↕️ **8-Way D-Pad** | HAT switch (ABS_HAT0X/Y) supporting all 8 diagonal directions. |
| 🔘 **Full Button Set** | A/B/X/Y, LB/RB, L3/R3, View, Menu — 12 digital buttons. |
| 🔢 **Packet Sequence Ordering** | 8-bit wrapping counter with modular window. Stale/out-of-order packets discarded O(1). |
| ⚙️ **Externalised Config** | `config.json` + `.env` overrides. Change port, sensitivity, mode without editing Python. |
| 🖥️ **Keyboard Mode** | Legacy mode for Minecraft Java Edition (no native gamepad API). Toggle via `config.json`. |
| 🛡️ **Graceful Shutdown** | SIGINT/SIGTERM release all held inputs before destroying the UInput device. |
| 🔄 **asyncio Architecture** | Non-blocking UDP receiver via `asyncio.DatagramProtocol`. No threads needed. |
| 🚀 **systemd Service** | Run as a background daemon. Auto-restart on failure. |
| 🚫 **Zero Ads / Zero Tracking** | MIT licensed. No analytics, no telemetry, no monetisation. |

---

## 🏗️ Architecture — Data-Flow Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        ANDROID  (Flutter / Dart)                            │
│                                                                              │
│  ┌──────────────┐  ┌──────────────┐  ┌───────────────┐  ┌───────────────┐  │
│  │ Left Stick   │  │ Right Stick  │  │ LT / RT       │  │ D-Pad / ABXY  │  │
│  │ (ABS_X/Y)    │  │ (ABS_RX/RY)  │  │ Triggers      │  │ Bumpers / etc │  │
│  └──────┬───────┘  └──────┬───────┘  └───────┬───────┘  └───────┬───────┘  │
│         └─────────────────┴──────────────────┴──────────────────┘           │
│                                         │                                    │
│                               ┌─────────▼──────────┐                        │
│                               │   GamepadNotifier   │ ← Riverpod state      │
│                               │   (gamepad_provider)│                        │
│                               └─────────┬──────────┘                        │
│                                         │                                    │
│                               ┌─────────▼──────────┐                        │
│                               │    UdpService       │                        │
│                               │  ByteData 28-byte   │                        │
│                               │  big-endian packet  │                        │
│                               └─────────┬──────────┘                        │
└─────────────────────────────────────────┼─────────────────────────────────-─┘
                                          │
                             ╔════════════╧════════════╗
                             ║   Wi-Fi LAN — UDP :8080  ║
                             ║   Raw binary datagrams   ║
                             ╚════════════╤════════════╝
                                          │
┌─────────────────────────────────────────┼──────────────────────────────────┐
│                      LINUX PC  (Python 3 — asyncio)                         │
│                                         │                                   │
│                               ┌─────────▼──────────┐                       │
│                               │  UdpReceiverProtocol│ ← asyncio event loop │
│                               │  asyncio.Queue      │                       │
│                               └─────────┬──────────┘                       │
│                                         │                                   │
│                               ┌─────────▼──────────┐                       │
│                               │   GamepadServer     │                       │
│                               │   packet_loop()     │                       │
│                               │   seq-order guard   │                       │
│                               └─────────┬──────────┘                       │
│                                         │                                   │
│                               ┌─────────▼──────────┐                       │
│                               │  VirtualGamepad     │                       │
│                               │  evdev UInput       │                       │
│                               │  EV_ABS + EV_KEY    │                       │
│                               └─────────┬──────────┘                       │
│                    ╔════════════════════╧════════════════╗                  │
│                    ║       /dev/uinput                    ║                  │
│                    ║   Linux Kernel Input Subsystem       ║                  │
│                    ╚════════════════════╤════════════════╝                  │
│                    ╔════════════════════╧════════════════╗                  │
│                    ║  SDL2 / Steam Input / evdev API     ║                  │
│                    ╚════════════════════╤════════════════╝                  │
│                    ╔════════════════════╧════════════════╗                  │
│                    ║  Any Linux PC Game (Xbox-compatible) ║                  │
│                    ╚═════════════════════════════════════╝                  │
└────────────────────────────────────────────────────────────────────────────┘
```

---

## 📦 Binary Packet Protocol (v2 — 28 bytes)

Every datagram is exactly **28 bytes**, big-endian, with no variable-length fields.

```
Offset  Size   Type      Field        Description
------  -----  --------  -----------  ----------------------------------------
  0       1    uint8     seq          Monotonic 0-255 wrapping sequence counter
  1       1    uint8     type_mask    OR of: 0x01=left_stick 0x02=right_stick
                                            0x04=triggers   0x08=buttons
  2       4    float32   lx           Left  stick X  (−1.0 … +1.0)
  6       4    float32   ly           Left  stick Y  (−1.0 … +1.0)
 10       4    float32   rx           Right stick X  (−1.0 … +1.0)
 14       4    float32   ry           Right stick Y  (−1.0 … +1.0)
 18       4    float32   lt           Left  trigger   (0.0 … +1.0)
 22       4    float32   rt           Right trigger   (0.0 … +1.0)
 26       2    uint16    btn_mask     16-bit button + D-pad bitmask (see below)
```

**btn_mask bit layout:**

| Bit | Constant | Xbox Label | Linux Event |
|-----|----------|------------|-------------|
| 0 | `0x0001` | A | `BTN_SOUTH` |
| 1 | `0x0002` | B | `BTN_EAST` |
| 2 | `0x0004` | X | `BTN_NORTH` |
| 3 | `0x0008` | Y | `BTN_WEST` |
| 4 | `0x0010` | LB | `BTN_TL` |
| 5 | `0x0020` | RB | `BTN_TR` |
| 6 | `0x0040` | LT (digital) | `BTN_TL2` |
| 7 | `0x0080` | RT (digital) | `BTN_TR2` |
| 8 | `0x0100` | View / Back | `BTN_SELECT` |
| 9 | `0x0200` | Menu / Start | `BTN_START` |
| 10 | `0x0400` | L3 (LS click) | `BTN_THUMBL` |
| 11 | `0x0800` | R3 (RS click) | `BTN_THUMBR` |
| 12 | `0x1000` | D-pad Up | `ABS_HAT0Y = −1` |
| 13 | `0x2000` | D-pad Down | `ABS_HAT0Y = +1` |
| 14 | `0x4000` | D-pad Left | `ABS_HAT0X = −1` |
| 15 | `0x8000` | D-pad Right | `ABS_HAT0X = +1` |

---

## 📋 System Requirements

### Linux PC (server)

| Requirement | Minimum |
|---|---|
| Operating System | Ubuntu 20.04+ / any systemd-based Linux distro |
| Python | 3.10 or newer |
| Kernel | 4.15+ (uinput module — enabled by default on all Ubuntu kernels) |
| Network | Wi-Fi on the same LAN as the Android device |

### Android Phone (client)

| Requirement | Minimum |
|---|---|
| OS | Android 7.0 (API 24) or newer |
| Flutter SDK | 3.0+ (for building from source) |
| Java JDK | Java 17+ (e.g. `openjdk-17-jdk`) for building the APK |
| Network | Same Wi-Fi LAN as the Linux PC |

---

## 🚀 Quick Start (3 Steps)

### Step 1 — Download & Setup (One-time, Linux PC)

Clone the repository and run the automated setup script. This will install dependencies, create a Python virtual environment, and configure UInput permissions.

```bash
# ── Clone the repository ───────────────────────────────────────────────────
git clone https://github.com/abhi6019-dev/connectx.git
cd connectx/virtual_gamepad

# ── Run the setup script ───────────────────────────────────────────────────
chmod +x setup.sh
./setup.sh
```

> ⚠️ **Log out and back in after `setup.sh`** if it added you to the `input` group.
> Group membership is evaluated at login time — the server will fail with a permission
> error until you do this.

The script automatically:
- Installs `python3`, `python3-venv`, `libudev-dev`
- Adds your user to the `input` group
- Writes the udev rule for `/dev/uinput`
- Creates `server/venv/` and installs `evdev`

### Step 2 — Start the Server (Linux PC)

```bash
cd virtual_gamepad/server
source venv/bin/activate
python3 main.py
```

**Expected startup output:**
```
10:05:01 [INFO] ====================================================
10:05:01 [INFO]   ConnectX — Virtual Gamepad Server  v2.0
10:05:01 [INFO] ====================================================
10:05:01 [INFO]   UDP endpoint  : 0.0.0.0:8080
10:05:01 [INFO]   Device name   : ConnectX-Xbox-Gamepad
10:05:01 [INFO]   Device mode   : gamepad
10:05:01 [INFO]   Packet size   : 28 bytes (v2, big-endian)
10:05:01 [INFO]   Deadzone      : 0.10
10:05:01 [INFO] ----------------------------------------------------
10:05:01 [INFO]   Waiting for client connection… (Ctrl+C to stop)
```

**Find your IP address** (you'll need it for the phone app):
```bash
ip -4 addr show | grep inet
# Example: inet 192.168.1.42/24 ...  ← use this
```

### Step 3 — Install the Flutter App (Android)

To avoid building the app yourself from the source code and wasting time, you can install the pre-built APK located in the `/apk` folder of this repository. Simply transfer the APK to your Android phone and install it.

Alternatively, if you prefer to build it from source, building the Android APK requires Java (JDK) to be installed on your Linux PC. If you don't have it, install it first:

```bash
# Install Java Development Kit (JDK) 17
sudo apt update && sudo apt install -y openjdk-17-jdk
```

Then build and install the app:

```bash
cd virtual_gamepad/client
flutter pub get
flutter build apk --release
flutter install --release
```

Open **ConnectX** on your phone, enter the IP address from Step 2, tap **Connect**, and start playing.

---

## ⛏️ Minecraft Java Edition Setup

Minecraft Java Edition does not have native controller support built-in. ConnectX offers two ways to play Minecraft Java:

### Method 1: Gamepad Mode + Controller Mod (Recommended)
This provides the best experience, giving you real analogue stick movement, a proper controller UI, and rumble support.

1. Leave ConnectX in the default `"gamepad"` mode.
2. Install a controller mod for Minecraft Java, such as:
   - **Controlify** (Fabric/Quilt)
   - **MidnightControls** (Fabric/Quilt)
   - **Controllable** (Forge)
3. Launch Minecraft. The mod will detect ConnectX as a genuine Xbox 360 controller.

### Method 2: Legacy Keyboard Mode (No mods required)
If you are playing vanilla Minecraft and cannot install mods, ConnectX can simulate keyboard and mouse inputs.

1. Edit `server/config.json` and change the mode to `"keyboard"`:
   ```json
   { "device": { "mode": "keyboard" } }
   ```
   *(Alternatively, run the server with `CX_MODE=keyboard python3 main.py`)*
2. The left stick will now simulate `W/A/S/D` key presses.
3. The right stick will simulate mouse camera movement (adjust sensitivity via `CX_SENSITIVITY`).
4. The ABXY buttons will simulate `SPACE`, `SHIFT`, `E`, and `Left Click` (fully customizable in `config.json`).

---

## 🎮 Default Button Mapping

### Gamepad Mode (default — all PC games)

| Phone Control | Linux evdev Event | Xbox 360 Equivalent |
|---|---|---|
| **Left Stick** | ABS_X / ABS_Y | Left thumbstick |
| **Right Stick** | ABS_RX / ABS_RY | Right thumbstick |
| **LT (drag down)** | ABS_Z (0–255) + BTN_TL2 | Left trigger (analogue) |
| **RT (drag down)** | ABS_RZ (0–255) + BTN_TR2 | Right trigger (analogue) |
| **LB** | BTN_TL | Left bumper |
| **RB** | BTN_TR | Right bumper |
| **D-pad** | ABS_HAT0X / ABS_HAT0Y | D-pad hat switch |
| **A** (green) | BTN_SOUTH | A button |
| **B** (red) | BTN_EAST | B button |
| **X** (blue) | BTN_NORTH | X button |
| **Y** (yellow) | BTN_WEST | Y button |
| **View** | BTN_SELECT | View / Back |
| **Menu** | BTN_START | Menu / Start |
| **L3** (LS click) | BTN_THUMBL | Left stick click |
| **R3** (RS click) | BTN_THUMBR | Right stick click |

### Keyboard Mode (Minecraft Java Edition legacy)

Switch to keyboard mode by changing `config.json`:
```json
{ "device": { "mode": "keyboard" } }
```

| Phone Control | Minecraft Action |
|---|---|
| Left stick ↑ | Walk Forward (W) |
| Left stick ↓ | Walk Backward (S) |
| Left stick ← | Strafe Left (A) |
| Left stick → | Strafe Right (D) |
| Right stick drag | Camera Look (REL_X/Y) |
| Button A | Jump (SPACE) |
| Button B | Crouch (SHIFT) |
| Button X | Inventory (E) |
| Button Y | Attack/Mine (BTN_LEFT) |

---

## ⚙️ Configuration

### config.json

All server settings live in `server/config.json`:

```json
{
  "server": {
    "host": "0.0.0.0",
    "port": 8080
  },
  "device": {
    "name": "ConnectX-Xbox-Gamepad",
    "mode": "gamepad",
    "joystick_deadzone": 0.10,
    "mouse_sensitivity": 2.0
  },
  "bindings": {
    "joystick": { "up": "KEY_W", "down": "KEY_S", "left": "KEY_A", "right": "KEY_D" },
    "button_order": ["A", "B", "X", "Y"],
    "buttons": { "A": "KEY_SPACE", "B": "KEY_LEFTSHIFT", "X": "KEY_E", "Y": "BTN_LEFT" }
  }
}
```

> `"bindings"` is only used in `"mode": "keyboard"`.

### Environment Variables (.env)

Copy `.env.example` to `.env` and edit as needed:

```bash
cd server
cp .env.example .env
nano .env
```

| Variable | Default | Description |
|---|---|---|
| `CX_HOST` | `0.0.0.0` | UDP bind address |
| `CX_PORT` | `8080` | UDP port |
| `CX_MODE` | `gamepad` | `gamepad` or `keyboard` |
| `CX_SENSITIVITY` | `2.0` | Mouse sensitivity (keyboard mode) |
| `CX_DEADZONE` | `0.10` | Stick deadzone radius |
| `CX_LOG_LEVEL` | `INFO` | `DEBUG`, `INFO`, `WARNING`, `ERROR` |

Shell variables override both `.env` and `config.json`:
```bash
CX_PORT=9090 CX_MODE=keyboard python3 main.py
```

---

## 🔐 Permissions — Manual Setup (if not using setup.sh)

If you prefer not to use `setup.sh`, run these commands once:

```bash
# 1. Add your user to the 'input' group
sudo usermod -aG input $USER

# 2. Write the udev rule for /dev/uinput
echo 'KERNEL=="uinput", MODE="0660", GROUP="input", OPTIONS+="static_node=uinput"' \
  | sudo tee /etc/udev/rules.d/99-connectx.rules

# 3. Reload udev rules
sudo udevadm control --reload-rules
sudo udevadm trigger
sudo modprobe uinput

# 4. Log out and back in (required — group changes take effect at login)
```

**Verify:**
```bash
groups $USER        # should include 'input'
ls -la /dev/uinput  # should read: crw-rw---- 1 root input ...
```

---

## 🖥️ Running as a systemd Service

```bash
# 1. Copy the template service file
sudo cp server/minecraft-gamepad.service /etc/systemd/system/connectx@.service

# 2. Edit WorkingDirectory and ExecStart to match your actual paths
sudo nano /etc/systemd/system/connectx@.service

# 3. Enable and start (replace 'youruser' with your Linux username)
sudo systemctl daemon-reload
sudo systemctl enable --now connectx@$USER.service

# 4. Check status
sudo systemctl status connectx@$USER.service

# 5. Stream logs
journalctl -u connectx@$USER.service -f

# 6. Stop / disable
sudo systemctl stop connectx@$USER.service
```

---

## 🔍 Verifying the Virtual Controller

After starting `main.py`, confirm the device appears in Linux:

```bash
# List all input devices — look for 'ConnectX-Xbox-Gamepad'
cat /proc/bus/input/devices | grep -A5 "ConnectX"

# Or use evdev tools
python3 -c "import evdev; [print(d.path, d.name) for d in evdev.list_devices()]"

# Test with jstest (install: sudo apt install joystick)
jstest /dev/input/js0

# Or evtest (install: sudo apt install evtest)
sudo evtest /dev/input/event$(ls /dev/input/by-id/ | grep -i connectx | grep event | grep -oP '\d+')
```

---

## 🎯 Game Compatibility

| Platform | Status | Notes |
|---|---|---|
| **Steam (Proton/Linux)** | ✅ Full | Detected as Xbox 360 controller via SDL2 |
| **SDL2 native games** | ✅ Full | Standard gamepad enumeration |
| **RetroArch / emulators** | ✅ Full | Map axes in RetroArch config |
| **Lutris titles** | ✅ Full | Same as Steam |
| **Minecraft Bedrock** | ✅ Full | Native controller support |
| **Minecraft Java** | ⚠️ Keyboard mode | Use `"mode": "keyboard"` or install Controllable mod |
| **Wine games** | ✅ Full | Wine passes evdev gamepad events through |

---

## 🔧 Troubleshooting

### `Permission denied accessing /dev/uinput`
```bash
# Re-run setup or:
sudo usermod -aG input $USER
# Then log out and back in (mandatory)
groups $USER  # must show 'input'
```

### Controller not detected by game / Steam
```bash
# Verify the device exists
ls /dev/input/js*
cat /proc/bus/input/devices | grep ConnectX

# Kill and restart the server (device creation is logged at startup)
```

### App connects but no input registers
- Ensure both devices are on the **same Wi-Fi network**
- Check firewall: `sudo ufw allow 8080/udp` (if ufw is active)
- Verify the server banner shows **"Device mode: gamepad"**
- Try `jstest /dev/input/js0` while moving the stick in the app

### High latency / input lag
- Move closer to the Wi-Fi router (UDP jitter on weak signals is the #1 cause)
- Close other heavy Wi-Fi applications
- Set `CX_LOG_LEVEL=WARNING` to reduce logging overhead

### `flutter pub get` fails
```bash
flutter doctor   # check SDK setup
flutter channel stable
flutter upgrade
```

### `flutter build apk` fails with Android SDK License not accepted
If you installed the Android SDK via Ubuntu's `apt` package manager, it may be missing the `sdkmanager` tool. You can manually accept the licenses by creating the license file:
```bash
sudo mkdir -p /usr/lib/android-sdk/licenses
echo -e "\n24333f8a63b6825ea9c5514f83c2829b004d1fee\n84831b9409646a918e30573bab4c9c91346d8abd\nd56f5187479451eabf01fb78af6dfcb131a6481e" | sudo tee /usr/lib/android-sdk/licenses/android-sdk-license
```

### `flutter build apk` fails with "SDK directory is not writable"
When using the `apt` installed Android SDK, the `/usr/lib/android-sdk` directory is owned by `root`. Gradle needs write access to download components (like the NDK or build-tools). You can fix this by taking ownership of the directory:
```bash
sudo chown -R $USER:$USER /usr/lib/android-sdk
```

---

## 📁 Project Structure

```
connectx/virtual_gamepad/
├── LICENSE
├── README.md
├── setup.sh                      # One-shot Linux setup script
│
├── .github/
│   └── workflows/
│       └── ci.yml                # GitHub Actions: Python lint + Flutter analyze
│
├── server/                       # Python 3 — asyncio UDP server
│   ├── main.py                   # Thin entry point
│   ├── config.json               # Keybindings & device settings
│   ├── .env.example              # Environment variable template
│   ├── requirements.txt          # evdev>=1.6.0
│   ├── minecraft-gamepad.service # systemd unit template
│   └── connectx/                 # Python package
│       ├── __init__.py
│       ├── protocol.py           # 28-byte wire format constants & unpack
│       ├── config.py             # JSON load + .env overlay
│       ├── device.py             # VirtualGamepad (Xbox) + VirtualKeyboard
│       ├── receiver.py           # asyncio DatagramProtocol
│       └── server.py             # GamepadServer orchestration
│
└── client/                       # Flutter — Android mobile controller
    ├── pubspec.yaml
    └── lib/
        ├── main.dart                         # ProviderScope + theme
        ├── connection_screen.dart            # Glassmorphic IP/port entry
        ├── gamepad_screen.dart               # Full Xbox 360 controller UI
        ├── udp_service.dart                  # 28-byte packet serialiser
        ├── providers/
        │   ├── connection_provider.dart      # ConnectionNotifier (Riverpod)
        │   └── gamepad_provider.dart         # GamepadNotifier (Riverpod)
        └── widgets/
            ├── joystick.dart                 # Analogue thumbstick widget
            ├── action_button.dart            # Xbox face button (A/B/X/Y)
            ├── dpad_widget.dart              # 8-directional D-pad
            └── bumper_trigger.dart           # BumperButton + TriggerButton
```

---

## 🛠️ Technical Stack

| Layer | Technology | Rationale |
|---|---|---|
| Mobile client | Flutter / Dart 3 | Single AOT-compiled codebase, high-performance gesture engine |
| State management | Riverpod 2.x | Compile-safe, zero-boilerplate reactive state |
| Binary framing | `dart:typed_data` ByteData | Zero-copy big-endian IEEE-754 serialisation |
| Transport | Raw UDP socket | Lowest latency; no connection overhead or stream fragmentation |
| Server runtime | Python 3.10+ asyncio | Non-blocking I/O, single event loop |
| Input backend | `python-evdev` / UInput | Direct kernel syscall — Xbox 360 ABS axes + BTN_GAMEPAD family |
| Config | JSON + `.env` | Human-editable, env-var overridable without source changes |
| Deployment | systemd + udev | Permanent non-sudo access + daemon management |
| CI | GitHub Actions | Python black/flake8 + flutter analyze on every push |

---

## 🤝 Contributing

1. **Fork** this repository
2. **Create** a branch: `git checkout -b feat/your-feature`
3. **Commit**: `git commit -m "feat: add rumble support"`
4. **Push** and open a **Pull Request** against `main`

Please follow:
- [PEP 8](https://peps.python.org/pep-0008/) + `black` formatting for Python
- [Effective Dart](https://dart.dev/effective-dart) for Flutter/Dart
- Conventional Commits (`feat:`, `fix:`, `docs:`, `refactor:`)

---

## 📄 License

MIT License — Copyright (c) 2026 abhi (abhi6019-dev) and ConnectX Contributors

See [LICENSE](LICENSE) for full text.

---

<div align="center">

Built for the open-source Linux gaming community.  
Zero ads. Zero compromise. All games.

**ConnectX** · [Report a Bug](../../issues) · [Request a Feature](../../issues)

</div>
