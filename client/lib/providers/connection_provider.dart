import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../udp_service.dart';

// ---------------------------------------------------------------------------
// Connection state
// ---------------------------------------------------------------------------

/// Represents the possible states of the network connection lifecycle.
enum ConnectionStatus {
  /// No connection has been attempted.
  disconnected,

  /// A connection attempt is in progress.
  connecting,

  /// The UDP socket is bound and the server endpoint is configured.
  connected,

  /// An error occurred during the last connection attempt.
  error,
}

/// Immutable snapshot of the connection state.
class ConnectionState {
  const ConnectionState({
    this.status = ConnectionStatus.disconnected,
    this.serverIp = '',
    this.serverPort = 8080,
    this.errorMessage,
  });

  final ConnectionStatus status;
  final String serverIp;
  final int serverPort;
  final String? errorMessage;

  bool get isConnected => status == ConnectionStatus.connected;
  bool get isConnecting => status == ConnectionStatus.connecting;

  ConnectionState copyWith({
    ConnectionStatus? status,
    String? serverIp,
    int? serverPort,
    String? errorMessage,
  }) {
    return ConnectionState(
      status: status ?? this.status,
      serverIp: serverIp ?? this.serverIp,
      serverPort: serverPort ?? this.serverPort,
      errorMessage: errorMessage,
    );
  }
}

// ---------------------------------------------------------------------------
// ConnectionNotifier
// ---------------------------------------------------------------------------

/// Manages connection lifecycle — binds/releases the UDP socket and
/// exposes [connect] / [disconnect] actions to the UI layer.
class ConnectionNotifier extends StateNotifier<ConnectionState> {
  ConnectionNotifier() : super(const ConnectionState());

  final _udp = UdpService.instance;

  /// Attempt to connect to the given server IP and port.
  ///
  /// Transitions through [ConnectionStatus.connecting] → [ConnectionStatus.connected]
  /// on success, or [ConnectionStatus.error] on failure.
  Future<void> connect(String ip, int port) async {
    state = state.copyWith(
      status: ConnectionStatus.connecting,
      serverIp: ip,
      serverPort: port,
    );

    try {
      await _udp.connect(ip, port);
      state = state.copyWith(status: ConnectionStatus.connected);
    } on SocketException catch (e) {
      state = state.copyWith(
        status: ConnectionStatus.error,
        errorMessage: 'Network error: ${e.message}',
      );
    } catch (e) {
      state = state.copyWith(
        status: ConnectionStatus.error,
        errorMessage: 'Unexpected error: $e',
      );
    }
  }

  /// Release the UDP socket and return to the disconnected state.
  void disconnect() {
    _udp.dispose();
    state = const ConnectionState();
  }
}

// ---------------------------------------------------------------------------
// Provider
// ---------------------------------------------------------------------------

/// Riverpod provider for [ConnectionNotifier].
///
/// Use `ref.watch(connectionProvider)` to react to connection state changes,
/// and `ref.read(connectionProvider.notifier)` to call actions.
final connectionProvider =
    StateNotifierProvider<ConnectionNotifier, ConnectionState>(
  (ref) => ConnectionNotifier(),
);
