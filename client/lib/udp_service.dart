import 'dart:io';
import 'dart:typed_data';

// ---------------------------------------------------------------------------
// Wire-protocol constants — must stay in sync with connectx/protocol.py
// ---------------------------------------------------------------------------

/// Binary packet constants for the ConnectX v2 28-byte wire protocol.
///
/// Packet layout (28 bytes, big-endian):
/// ```
/// Offset  Size  Type      Field
/// ------  ----  --------  ---------------------------------------------------
///   0       1   uint8     seq        monotonic 0-255 wrapping counter
///   1       1   uint8     type_mask  OR of TYPE_* flags
///   2       4   float32   lx         left  stick X  (−1.0 … +1.0)
///   6       4   float32   ly         left  stick Y  (−1.0 … +1.0)
///  10       4   float32   rx         right stick X  (−1.0 … +1.0)
///  14       4   float32   ry         right stick Y  (−1.0 … +1.0)
///  18       4   float32   lt         left  trigger   (0.0 … +1.0)
///  22       4   float32   rt         right trigger   (0.0 … +1.0)
///  26       2   uint16    btn_mask   16-bit button + D-pad bitmask
/// Total: 28 bytes
/// ```
abstract final class ConnectXPacket {
  /// Total datagram size in bytes.
  static const int size = 28;

  // ── type_mask flags ──────────────────────────────────────────────────────
  static const int typeLeftStick  = 0x01;
  static const int typeRightStick = 0x02;
  static const int typeTriggers   = 0x04;
  static const int typeButtons    = 0x08;

  // ── btn_mask bits (uint16, big-endian at offset 26) ──────────────────────
  /// A button (BTN_SOUTH)
  static const int btnA      = 0x0001;

  /// B button (BTN_EAST)
  static const int btnB      = 0x0002;

  /// X button (BTN_NORTH)
  static const int btnX      = 0x0004;

  /// Y button (BTN_WEST)
  static const int btnY      = 0x0008;

  /// Left Bumper (BTN_TL)
  static const int btnLB     = 0x0010;

  /// Right Bumper (BTN_TR)
  static const int btnRB     = 0x0020;

  /// Left Trigger digital threshold (BTN_TL2)
  static const int btnLTDig  = 0x0040;

  /// Right Trigger digital threshold (BTN_TR2)
  static const int btnRTDig  = 0x0080;

  /// View / Back / Select (BTN_SELECT)
  static const int btnSelect = 0x0100;

  /// Menu / Start (BTN_START)
  static const int btnStart  = 0x0200;

  /// L3 — Left stick click (BTN_THUMBL)
  static const int btnL3     = 0x0400;

  /// R3 — Right stick click (BTN_THUMBR)
  static const int btnR3     = 0x0800;

  /// D-pad Up    → ABS_HAT0Y = −1
  static const int dpadUp    = 0x1000;

  /// D-pad Down  → ABS_HAT0Y = +1
  static const int dpadDown  = 0x2000;

  /// D-pad Left  → ABS_HAT0X = −1
  static const int dpadLeft  = 0x4000;

  /// D-pad Right → ABS_HAT0X = +1
  static const int dpadRight = 0x8000;
}

// ---------------------------------------------------------------------------
// UdpService
// ---------------------------------------------------------------------------

/// Singleton UDP transport for the ConnectX virtual gamepad (v2).
///
/// Serialises all gamepad input into fixed-length 28-byte binary datagrams
/// using Dart's [ByteData] (big-endian IEEE-754 floats) and fires them over
/// a [RawDatagramSocket].
///
/// ### Packet strategy
/// Each `send*` method sets the appropriate `type_mask` bits and writes only
/// the relevant fields.  Unused float fields are zeroed (the server ignores
/// them based on `type_mask`).  A combined packet can carry multiple payload
/// types in a single datagram to minimise packet count.
class UdpService {
  // ── Singleton ─────────────────────────────────────────────────────────────

  UdpService._();
  static final UdpService instance = UdpService._();

  // ── Private state ─────────────────────────────────────────────────────────

  RawDatagramSocket? _socket;
  InternetAddress?  _serverAddress;
  int _serverPort = 8080;

  /// Monotonic wrapping sequence counter (0-255).
  int _seq = 0;

  /// Reusable 28-byte buffer — allocated once to avoid GC pressure on the
  /// hot send path (packets fire at 20–60 Hz during gameplay).
  final ByteData _buf = ByteData(ConnectXPacket.size);

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Whether a UDP socket is bound and a server endpoint is configured.
  bool get isConnected => _socket != null && _serverAddress != null;

  /// Bind a local UDP socket and configure the remote server endpoint.
  ///
  /// Safe to call multiple times — subsequent calls update the remote address
  /// without rebinding the local socket.
  ///
  /// Throws [SocketException] if binding to an ephemeral local port fails.
  Future<void> connect(String ip, int port) async {
    _serverAddress = InternetAddress(ip);
    _serverPort    = port;
    _seq           = 0;
    _socket ??= await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  }

  /// Release the socket and reset all state.
  void dispose() {
    _socket?.close();
    _socket        = null;
    _serverAddress = null;
    _seq           = 0;
  }

  // ── Send helpers ───────────────────────────────────────────────────────────

  /// Transmit left-stick axes.
  void sendLeftStick(double x, double y) {
    _send(typeMask: ConnectXPacket.typeLeftStick, lx: x, ly: y);
  }

  /// Transmit right-stick axes.
  void sendRightStick(double x, double y) {
    _send(typeMask: ConnectXPacket.typeRightStick, rx: x, ry: y);
  }

  /// Transmit left and right trigger values (0.0 – 1.0).
  void sendTriggers({double lt = 0.0, double rt = 0.0}) {
    _send(typeMask: ConnectXPacket.typeTriggers, lt: lt, rt: rt);
  }

  /// Transmit the full 16-bit button bitmask.
  void sendButtons(int btnMask) {
    _send(typeMask: ConnectXPacket.typeButtons, btnMask: btnMask);
  }

  /// Transmit left stick + buttons in a single datagram (saves packet count
  /// when the user is simultaneously moving and pressing a button).
  void sendLeftStickAndButtons(double x, double y, int btnMask) {
    _send(
      typeMask: ConnectXPacket.typeLeftStick | ConnectXPacket.typeButtons,
      lx: x,
      ly: y,
      btnMask: btnMask,
    );
  }

  /// Transmit all channels in a single datagram (maximum efficiency for
  /// complex simultaneous input such as left-stick + right-stick + triggers).
  void sendAll({
    double lx = 0.0, double ly = 0.0,
    double rx = 0.0, double ry = 0.0,
    double lt = 0.0, double rt = 0.0,
    int btnMask = 0,
  }) {
    _send(
      typeMask: ConnectXPacket.typeLeftStick  |
                ConnectXPacket.typeRightStick |
                ConnectXPacket.typeTriggers   |
                ConnectXPacket.typeButtons,
      lx: lx, ly: ly, rx: rx, ry: ry, lt: lt, rt: rt, btnMask: btnMask,
    );
  }

  // ── Core serialiser ────────────────────────────────────────────────────────

  void _send({
    required int typeMask,
    double lx = 0.0, double ly = 0.0,
    double rx = 0.0, double ry = 0.0,
    double lt = 0.0, double rt = 0.0,
    int btnMask = 0,
  }) {
    if (!isConnected) return;

    // seq (uint8) — offset 0
    _buf.setUint8(0, _seq & 0xFF);
    _seq = (_seq + 1) & 0xFF;

    // type_mask (uint8) — offset 1
    _buf.setUint8(1, typeMask);

    // lx (float32 BE) — offset 2
    _buf.setFloat32(2, lx.clamp(-1.0, 1.0), Endian.big);

    // ly (float32 BE) — offset 6
    _buf.setFloat32(6, ly.clamp(-1.0, 1.0), Endian.big);

    // rx (float32 BE) — offset 10
    _buf.setFloat32(10, rx.clamp(-1.0, 1.0), Endian.big);

    // ry (float32 BE) — offset 14
    _buf.setFloat32(14, ry.clamp(-1.0, 1.0), Endian.big);

    // lt (float32 BE) — offset 18
    _buf.setFloat32(18, lt.clamp(0.0, 1.0), Endian.big);

    // rt (float32 BE) — offset 22
    _buf.setFloat32(22, rt.clamp(0.0, 1.0), Endian.big);

    // btn_mask (uint16 BE) — offset 26
    _buf.setUint16(26, btnMask & 0xFFFF, Endian.big);

    // Fire — buffer.asUint8List() returns a view, zero allocation.
    _socket!.send(
      _buf.buffer.asUint8List(),
      _serverAddress!,
      _serverPort,
    );
  }
}
