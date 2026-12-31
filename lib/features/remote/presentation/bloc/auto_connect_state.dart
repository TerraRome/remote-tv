import 'package:freezed_annotation/freezed_annotation.dart';

import '../../domain/entities/saved_tv.dart';

part 'auto_connect_state.freezed.dart';

/// What the auto-connect machine is doing.
///
/// The UI reads only this; it never infers connection state from side effects.
@freezed
sealed class AutoConnectState with _$AutoConnectState {
  /// No current TV — show discovery/pairing.
  const factory AutoConnectState.noSavedTv() = AutoConnectNoSavedTv;

  const factory AutoConnectState.connecting(SavedTv tv) = AutoConnectConnecting;

  /// Connected; the remote is usable.
  const factory AutoConnectState.ready(SavedTv tv) = AutoConnectReady;

  /// No answer yet; retrying continues in the background.
  const factory AutoConnectState.unreachable(SavedTv tv) =
      AutoConnectUnreachable;

  /// The TV rejected our certificate; the user has to pair again.
  const factory AutoConnectState.pairingRequired(SavedTv tv) =
      AutoConnectPairingRequired;
}
