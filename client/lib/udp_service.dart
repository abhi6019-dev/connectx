import 'dart:io';
import 'dart:typed_data';

/// Binary packet constants — must stay in sync with `server.py`.
///
/// Packet layout (19 bytes, big-endian):
/// ```
/// Offset  Size  Type      Field
/// ------  ----  --------  -----------------------------------------
///   0       1   uint8     seq        monotonic 0-255 sequence counter
///   1       1   uint8     type_mask  OR of TYPE_* flags below
///   2       4   float32   jx         joystick X  (-1.0 … +1.0)
///   6       4   float32   jy         joystick Y  (-1.0 … +1.0)
///  10       4   float32   mdx        mouse delta X (logical pixels)
///  14       4   float32   mdy        mouse delta Y (logical pixels)
///  18       1   uint8     btn_mask   button bitmask (see BTN_BIT_*)
/// ```
abstract final class ConnectXPacket {
  /// Total datagram size in bytes.
  static const int size = 19;

  // -- type_mask flags -------------------------------------------------------
  /// Joystick payload fields (jx, jy) are meaningful.
  static const int typeJoystick = 0x01;

  /// Mouse payload fields (mdx, mdy) are meaningful.
  static const int typeMouse = 0x02;

  /// Button payload field (btn_mask) is meaningful.
  static const int typeButtons = 0x04;

  // -- btn_mask bit positions ------------------------------------------------
  /// Button A — Jump (KEY_SPACE).          bit 0
  static const int btnA = 0x01;

  /// Button B — Crouch (KEY_LEFTSHIFT).    bit 1
  static const int btnB = 0x02;

  /// Button X — Inventory (KEY_E).         bit 2
  static const int btnX = 0x04;

  /// Button Y — Attack / Left-click.       bit 3
  static const int btnY = 0x08;
}

/// Singleton UDP transport service for the ConnectX virtual gamepad.
///
/// Serialises input state into a fixed-length 19-byte binary datagram
/// using Dart's [ByteData] (big-endian IEEE-754 floats + uint8 fields)
/// and sends it over a raw [RawDatagramSocket].
///
/// ### Sequence counter
/// Each call to any `send*` method increments a wrapping uint8 counter
/// (0-255) embedded at byte offset 0 of every packet.  The server uses
/// this to discard stale / duplicate datagrams caused by UDP reordering.
///
/// ### Error handling
/// [connect] throws [SocketException] on network bind failure.
/// [sendJoystick], [sendMouse], [sendButtons] silently no-op when no
/// connection has been established, preventing null-safety crashes during
/// reconnection cycles.
///
/// ### Usage
/// ```dart
/// await UdpService.instance.connect('192.168.1.10', 8080);
/// UdpService.instance.sendJoystick(0.5, -0.3);
/// UdpService.instance.sendMouse(4.2, -1.1);
/// UdpService.instance.sendButtons(isAPressed: true);
/// ```
class UdpService {
  // ── Singleton ─────────────────────────────────────────────────────────────

  UdpService._();
  static final UdpService instance = UdpService._();

  // ── Private state ─────────────────────────────────────────────────────────

  RawDatagramSocket? _socket;
  InternetAddress? _serverAddress;
  int _serverPort = 8080;

  /// Monotonic wrapping sequence counter (0-255).
  int _seq = 0;

  /// Reusable 19-byte buffer. Allocating once at connect time and reusing
  /// it avoids GC pressure on the hot path (packets fire at ~20-60 Hz).
  late final ByteData _buf = ByteData(ConnectXPacket.size);

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Whether the service has an active socket and a configured remote target.
  bool get isConnected => _socket != null && _serverAddress != null;

  /// Bind a local UDP socket and configure the remote server endpoint.
  ///
  /// Safe to call multiple times; subsequent calls update the remote
  /// address without rebinding the local socket.
  ///
  /// Throws [SocketException] if binding to an ephemeral local port fails
  /// (e.g. no network interface available).
  ///
  /// [ip]   — IPv4 address string of the Linux PC running `server.py`.
  /// [port] — UDP port number (default 8080 in `config.json`).
  Future<void> connect(String ip, int port) async {
    _serverAddress = InternetAddress(ip);
    _serverPort = port;
    _seq = 0;

    // Bind once to any available ephemeral local port.
    _socket ??= await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  }

  /// Release the socket and reset all state.
  ///
  /// Call this when navigating away from the gamepad screen or when
  /// reconnecting to a different server.
  void dispose() {
    _socket?.close();
    _socket = null;
    _serverAddress = null;
    _seq = 0;
  }

  // ── Send helpers ───────────────────────────────────────────────────────────

  /// Transmit a joystick-only packet.
  ///
  /// [x] and [y] must be normalised to [-1.0, 1.0] (clamped internally).
  void sendJoystick(double x, double y) {
    _send(
      typeMask: ConnectXPacket.typeJoystick,
      jx: x.clamp(-1.0, 1.0),
      jy: y.clamp(-1.0, 1.0),
    );
  }

  /// Transmit a touchpad-delta packet.
  ///
  /// [dx] and [dy] are raw logical-pixel deltas from [DragUpdateDetails].
  void sendMouse(double dx, double dy) {
    _send(
      typeMask: ConnectXPacket.typeMouse,
      mdx: dx,
      mdy: dy,
    );
  }

  /// Transmit the current state of all four action buttons.
  ///
  /// Only the buttons that are non-null are encoded; pass `null` for
  /// buttons whose state has not changed (they will default to 0 / released
  /// in this packet — always send all four together for simplicity).
  void sendButtons({
    required bool isAPressed,
    required bool isBPressed,
    required bool isXPressed,
    required bool isYPressed,
  }) {
    int mask = 0;
    if (isAPressed) mask |= ConnectXPacket.btnA;
    if (isBPressed) mask |= ConnectXPacket.btnB;
    if (isXPressed) mask |= ConnectXPacket.btnX;
    if (isYPressed) mask |= ConnectXPacket.btnY;

    _send(
      typeMask: ConnectXPacket.typeButtons,
      btnMask: mask,
    );
  }

  /// Transmit a combined joystick + button packet in a single datagram.
  ///
  /// Using a single datagram for both reduces packet count when the user
  /// is simultaneously moving and pressing a button.
  void sendJoystickAndButtons({
    required double jx,
    required double jy,
    required int btnMask,
  }) {
    _send(
      typeMask: ConnectXPacket.typeJoystick | ConnectXPacket.typeButtons,
      jx: jx.clamp(-1.0, 1.0),
      jy: jy.clamp(-1.0, 1.0),
      btnMask: btnMask,
    );
  }

  // ── Core serialiser ────────────────────────────────────────────────────────

  /// Pack fields into the 19-byte [_buf] and fire the UDP datagram.
  ///
  /// Unused fields (e.g. [jx] when [typeMask] has no joystick bit) are
  /// written as 0.0 / 0 — the server ignores them based on [typeMask].
  void _send({
    required int typeMask,
    double jx = 0.0,
    double jy = 0.0,
    double mdx = 0.0,
    double mdy = 0.0,
    int btnMask = 0,
  }) {
    if (!isConnected) return;

    // ── Serialise into the reusable buffer ──────────────────────────────
    // Offset 0: seq (uint8, wraps at 255)
    _buf.setUint8(0, _seq & 0xFF);
    _seq = (_seq + 1) & 0xFF;

    // Offset 1: type_mask (uint8)
    _buf.setUint8(1, typeMask);

    // Offset 2-5: jx (big-endian float32)
    _buf.setFloat32(2, jx, Endian.big);

    // Offset 6-9: jy (big-endian float32)
    _buf.setFloat32(6, jy, Endian.big);

    // Offset 10-13: mdx (big-endian float32)
    _buf.setFloat32(10, mdx, Endian.big);

    // Offset 14-17: mdy (big-endian float32)
    _buf.setFloat32(14, mdy, Endian.big);

    // Offset 18: btn_mask (uint8)
    _buf.setUint8(18, btnMask);

    // ── Fire the datagram ────────────────────────────────────────────────
    // buffer.asUint8List() returns a view — no copy, zero allocation.
    _socket!.send(
      _buf.buffer.asUint8List(),
      _serverAddress!,
      _serverPort,
    );
  }
}
