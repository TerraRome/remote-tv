import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../../core/drivers/driver_exception.dart';

part 'auto_connect_state.freezed.dart';

/// What the auto-connect machine is doing.
///
/// The UI reads only this; it never infers connection state from side effects.
@freezed
sealed class AutoConnectState with _$AutoConnectState {
  /// No TV is remembered — show discovery/pairing.
  const factory AutoConnectState.noSavedTv() = AutoConnectNoSavedTv;

  /// Trying the stored address.
  const factory AutoConnectState.connecting({required String tvName}) =
      AutoConnectConnecting;

  /// Connected; the remote is usable.
  const factory AutoConnectState.ready({
    required String tvId,
    required String tvName,

    /// Address the connection was actually established on. The remote screen
    /// needs it: without a host it would try to connect to an empty string.
    required String host,
    required int port,
  }) = AutoConnectReady;

  /// The stored address failed; scanning mDNS for the same identity.
  const factory AutoConnectState.rediscovering({required String tvName}) =
      AutoConnectRediscovering;

  /// Retrying after a drop, with a bounded number of attempts.
  const factory AutoConnectState.reconnecting({
    required String tvName,
    required int attempt,
    required int maxAttempts,
  }) = AutoConnectReconnecting;

  /// The TV rejected our certificate; the user has to pair again.
  const factory AutoConnectState.pairingRequired({
    required String tvId,
    required String tvName,
    required String reason,
  }) = AutoConnectPairingRequired;

  /// Terminal failure for this attempt.
  const factory AutoConnectState.failed({
    required String reason,
    required bool tvNotFound,
  }) = AutoConnectFailed;
}

/// Thrown internally when the TV cannot be found at the stored or rescanned
/// address, so the machine can distinguish "gone" from "rejected us".
class TvNotFoundException extends DriverException {
  const TvNotFoundException(super.message) : super(code: 'TV_NOT_FOUND');
}
