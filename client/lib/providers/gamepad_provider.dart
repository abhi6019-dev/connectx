import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../udp_service.dart';

// ---------------------------------------------------------------------------
// Gamepad state model
// ---------------------------------------------------------------------------

/// Immutable snapshot of the entire gamepad input state.
///
/// All fields mirror the 28-byte wire protocol fields exactly.
class GamepadState {
  const GamepadState({
    this.lx = 0.0,
    this.ly = 0.0,
    this.rx = 0.0,
    this.ry = 0.0,
    this.lt = 0.0,
    this.rt = 0.0,
    this.btnMask = 0,
  });

  /// Left stick X axis (−1.0 … +1.0)
  final double lx;

  /// Left stick Y axis (−1.0 … +1.0)
  final double ly;

  /// Right stick X axis (−1.0 … +1.0)
  final double rx;

  /// Right stick Y axis (−1.0 … +1.0)
  final double ry;

  /// Left trigger (0.0 … 1.0)
  final double lt;

  /// Right trigger (0.0 … 1.0)
  final double rt;

  /// 16-bit button bitmask (see [ConnectXPacket] constants)
  final int btnMask;

  // ------------------------------------------------------------------
  // Convenience button accessors
  // ------------------------------------------------------------------

  bool get btnA      => (btnMask & ConnectXPacket.btnA)      != 0;
  bool get btnB      => (btnMask & ConnectXPacket.btnB)      != 0;
  bool get btnX      => (btnMask & ConnectXPacket.btnX)      != 0;
  bool get btnY      => (btnMask & ConnectXPacket.btnY)      != 0;
  bool get btnLB     => (btnMask & ConnectXPacket.btnLB)     != 0;
  bool get btnRB     => (btnMask & ConnectXPacket.btnRB)     != 0;
  bool get btnLT     => (btnMask & ConnectXPacket.btnLTDig)  != 0;
  bool get btnRT     => (btnMask & ConnectXPacket.btnRTDig)  != 0;
  bool get btnSelect => (btnMask & ConnectXPacket.btnSelect)  != 0;
  bool get btnStart  => (btnMask & ConnectXPacket.btnStart)   != 0;
  bool get btnL3     => (btnMask & ConnectXPacket.btnL3)      != 0;
  bool get btnR3     => (btnMask & ConnectXPacket.btnR3)      != 0;
  bool get dpadUp    => (btnMask & ConnectXPacket.dpadUp)     != 0;
  bool get dpadDown  => (btnMask & ConnectXPacket.dpadDown)   != 0;
  bool get dpadLeft  => (btnMask & ConnectXPacket.dpadLeft)   != 0;
  bool get dpadRight => (btnMask & ConnectXPacket.dpadRight)  != 0;

  GamepadState copyWith({
    double? lx, double? ly, double? rx, double? ry,
    double? lt, double? rt, int? btnMask,
  }) {
    return GamepadState(
      lx: lx ?? this.lx,
      ly: ly ?? this.ly,
      rx: rx ?? this.rx,
      ry: ry ?? this.ry,
      lt: lt ?? this.lt,
      rt: rt ?? this.rt,
      btnMask: btnMask ?? this.btnMask,
    );
  }
}

// ---------------------------------------------------------------------------
// GamepadNotifier
// ---------------------------------------------------------------------------

/// Manages the live gamepad input state and triggers UDP packet sends.
///
/// Every update method both mutates state (for UI re-renders) and calls
/// the appropriate [UdpService] send method.
class GamepadNotifier extends StateNotifier<GamepadState> {
  GamepadNotifier() : super(const GamepadState());

  final _udp = UdpService.instance;

  // ------------------------------------------------------------------
  // Left stick
  // ------------------------------------------------------------------

  void updateLeftStick(double x, double y) {
    state = state.copyWith(lx: x, ly: y);
    _udp.sendLeftStick(x, y);
  }

  void releaseLeftStick() {
    state = state.copyWith(lx: 0.0, ly: 0.0);
    _udp.sendLeftStick(0.0, 0.0);
  }

  // ------------------------------------------------------------------
  // Right stick
  // ------------------------------------------------------------------

  void updateRightStick(double x, double y) {
    state = state.copyWith(rx: x, ry: y);
    _udp.sendRightStick(x, y);
  }

  void releaseRightStick() {
    state = state.copyWith(rx: 0.0, ry: 0.0);
    _udp.sendRightStick(0.0, 0.0);
  }

  // ------------------------------------------------------------------
  // Triggers
  // ------------------------------------------------------------------

  void updateTriggers({double? lt, double? rt}) {
    final newLt = lt ?? state.lt;
    final newRt = rt ?? state.rt;
    state = state.copyWith(lt: newLt, rt: newRt);
    _udp.sendTriggers(lt: newLt, rt: newRt);
  }

  // ------------------------------------------------------------------
  // Buttons (generic bit-mask helpers)
  // ------------------------------------------------------------------

  void setButton(int bitFlag, {required bool pressed}) {
    final newMask = pressed
        ? (state.btnMask | bitFlag)
        : (state.btnMask & ~bitFlag);
    state = state.copyWith(btnMask: newMask);
    _udp.sendButtons(newMask);
  }

  // ------------------------------------------------------------------
  // D-pad
  // ------------------------------------------------------------------

  void updateDpad({
    required bool up,
    required bool down,
    required bool left,
    required bool right,
  }) {
    int mask = state.btnMask;
    mask = _setBit(mask, ConnectXPacket.dpadUp,    up);
    mask = _setBit(mask, ConnectXPacket.dpadDown,  down);
    mask = _setBit(mask, ConnectXPacket.dpadLeft,  left);
    mask = _setBit(mask, ConnectXPacket.dpadRight, right);
    state = state.copyWith(btnMask: mask);
    _udp.sendButtons(mask);
  }

  void releaseDpad() => updateDpad(up: false, down: false, left: false, right: false);

  // ------------------------------------------------------------------
  // Full reset (on disconnect)
  // ------------------------------------------------------------------

  void reset() {
    state = const GamepadState();
  }

  // ------------------------------------------------------------------
  // Helpers
  // ------------------------------------------------------------------

  static int _setBit(int mask, int bit, bool value) =>
      value ? (mask | bit) : (mask & ~bit);
}

// ---------------------------------------------------------------------------
// Provider
// ---------------------------------------------------------------------------

/// Riverpod provider for [GamepadNotifier].
final gamepadProvider =
    StateNotifierProvider<GamepadNotifier, GamepadState>(
  (ref) => GamepadNotifier(),
);
