import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/enums/remote_command.dart';
import 'package:remote/features/discovery/domain/entities/tv_device.dart';
import 'package:remote/features/remote/presentation/bloc/remote_bloc.dart';
import 'package:remote/features/remote/presentation/bloc/remote_event.dart';
import 'package:remote/features/remote/domain/repositories/remote_repository.dart';
import 'package:remote/features/remote/presentation/bloc/remote_state.dart';
import 'package:remote/features/remote/presentation/widgets/remote_channel_buttons.dart';
import 'package:remote/features/remote/presentation/widgets/remote_dpad.dart';
import 'package:remote/features/remote/presentation/widgets/remote_power_button.dart';
import 'package:remote/features/remote/presentation/widgets/remote_status_banner.dart';
import 'package:remote/features/remote/presentation/widgets/remote_volume_bar.dart';

/// Widget-level checks for the remote controls: correct command when ready,
/// inert when not, and no overflow at the two widths we support.
void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  group('enabled buttons', () {
    testWidgets('power sends power', (tester) async {
      RemoteCommand? sent;
      await tester.pumpWidget(
        host(RemotePowerButton(onPressed: () => sent = RemoteCommand.power)),
      );
      await tester.tap(find.byType(FloatingActionButton));
      expect(sent, RemoteCommand.power);
    });

    testWidgets('volume rocker sends up, down and mute', (tester) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(
        host(
          RemoteVolumeBar(
            onVolumeUp: () => sent.add(RemoteCommand.volumeUp),
            onVolumeDown: () => sent.add(RemoteCommand.volumeDown),
            onMute: () => sent.add(RemoteCommand.mute),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.volume_up));
      await tester.tap(find.byIcon(Icons.volume_down));
      await tester.tap(find.byIcon(Icons.volume_off));
      expect(sent, [
        RemoteCommand.volumeUp,
        RemoteCommand.volumeDown,
        RemoteCommand.mute,
      ]);
    });

    testWidgets('channel buttons send channel up and down', (tester) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(
        host(
          RemoteChannelButtons(
            onChannelUp: () => sent.add(RemoteCommand.channelUp),
            onChannelDown: () => sent.add(RemoteCommand.channelDown),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.add));
      await tester.tap(find.byIcon(Icons.remove));
      expect(sent, [RemoteCommand.channelUp, RemoteCommand.channelDown]);
    });

    testWidgets('dpad sends every direction plus ok, back, home', (
      tester,
    ) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(
        host(
          RemoteDpad(
            onUp: () => sent.add(RemoteCommand.up),
            onDown: () => sent.add(RemoteCommand.down),
            onLeft: () => sent.add(RemoteCommand.left),
            onRight: () => sent.add(RemoteCommand.right),
            onOk: () => sent.add(RemoteCommand.ok),
            onBack: () => sent.add(RemoteCommand.back),
            onHome: () => sent.add(RemoteCommand.home),
            onMenu: () => sent.add(RemoteCommand.menu),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_left));
      await tester.tap(find.byIcon(Icons.keyboard_arrow_right));
      await tester.tap(find.byIcon(Icons.check));
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.tap(find.byIcon(Icons.home));
      await tester.tap(find.byIcon(Icons.menu));
      expect(sent, [
        RemoteCommand.up,
        RemoteCommand.down,
        RemoteCommand.left,
        RemoteCommand.right,
        RemoteCommand.ok,
        RemoteCommand.back,
        RemoteCommand.home,
        RemoteCommand.menu,
      ]);
    });
  });

  group('disabled buttons', () {
    testWidgets('power does nothing when not ready', (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        host(
          RemotePowerButton(enabled: false, onPressed: () => pressed = true),
        ),
      );
      await tester.tap(find.byType(FloatingActionButton));
      expect(pressed, isFalse);
      final fab = tester.widget<FloatingActionButton>(
        find.byType(FloatingActionButton),
      );
      expect(fab.onPressed, isNull, reason: 'visually disabled');
    });

    testWidgets('dpad does nothing when not ready', (tester) async {
      var pressed = false;
      await tester.pumpWidget(
        host(
          RemoteDpad(
            enabled: false,
            onUp: () => pressed = true,
            onDown: () {},
            onLeft: () {},
            onRight: () {},
            onOk: () {},
            onBack: () {},
            onHome: () {},
            onMenu: () {},
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
      expect(pressed, isFalse);
    });
  });

  group('status banner', () {
    testWidgets('renders a label per status', (tester) async {
      const expected = {
        RemoteConnectionStatus.ready: 'Tersambung',
        RemoteConnectionStatus.connecting: 'Menyambungkan...',
        RemoteConnectionStatus.reconnecting: 'Menyambung ulang...',
        RemoteConnectionStatus.failed: 'Gagal',
        RemoteConnectionStatus.disconnected: 'Tidak tersambung',
        RemoteConnectionStatus.pairingRequired: 'Perlu pairing',
      };
      for (final entry in expected.entries) {
        await tester.pumpWidget(host(RemoteStatusBanner(status: entry.key)));
        expect(find.text(entry.value), findsOneWidget);
      }
    });
  });

  group('layout', () {
    for (final width in [320.0, 411.0]) {
      testWidgets('remote controls fit at ${width.toInt()}dp', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          host(
            SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  RemotePowerButton(onPressed: () {}),
                  const SizedBox(height: 16),
                  RemoteVolumeBar(
                    onVolumeUp: () {},
                    onVolumeDown: () {},
                    onMute: () {},
                  ),
                  const SizedBox(height: 16),
                  RemoteChannelButtons(
                    onChannelUp: () {},
                    onChannelDown: () {},
                  ),
                  const SizedBox(height: 16),
                  RemoteDpad(
                    onUp: () {},
                    onDown: () {},
                    onLeft: () {},
                    onRight: () {},
                    onOk: () {},
                    onBack: () {},
                    onHome: () {},
                    onMenu: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'no overflow');
      });
    }
  });

  group('RemoteBloc', () {
    test(
      'a press while not ready reports why instead of dropping it',
      () async {
        final bloc = _newBloc();
        expect(bloc.state.status, RemoteConnectionStatus.disconnected);

        final states = <RemoteState>[];
        final sub = bloc.stream.listen(states.add);
        bloc.add(const RemoteCommandIssued(RemoteCommand.home));
        await Future<void>.delayed(Duration.zero);
        await sub.cancel();

        expect(states.first, isA<RemoteCommandRejected>());
        expect(
          (states.first as RemoteCommandRejected).message,
          contains('Belum tersambung'),
        );
        expect(bloc.state.status, RemoteConnectionStatus.disconnected);
        await bloc.close();
      },
    );
  });
}

RemoteBloc _newBloc() => RemoteBloc(
  _NoopRemoteRepository(),
  // The bloc never calls forget in these tests.
  (_) async {},
);

final class _NoopRemoteRepository implements RemoteRepository {
  @override
  Future<void> connect(TvDevice device) async {}

  @override
  Future<void> sendCommand(TvDevice device, RemoteCommand command) async {}
}
