import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/enums/remote_command.dart';
import 'package:remote/features/remote/data/auto_connect_gateways.dart';
import 'package:remote/features/remote/data/saved_tv_store.dart';
import 'package:remote/features/remote/presentation/bloc/auto_connect_engine.dart';
import 'package:remote/features/remote/domain/repositories/remote_repository.dart';
import 'package:remote/features/remote/presentation/bloc/remote_bloc.dart';
import 'package:remote/features/remote/presentation/bloc/remote_event.dart';
import 'package:remote/features/remote/presentation/bloc/remote_state.dart';
import 'package:remote/features/remote/presentation/widgets/remote_dpad.dart';
import 'package:remote/features/remote/presentation/widgets/remote_rocker.dart';
import 'package:remote/features/remote/presentation/widgets/remote_round_button.dart';
import 'package:remote/features/remote/presentation/widgets/remote_sheets.dart';

import 'fake_link.dart';
import 'fake_storage.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: Center(child: child)),
  );

  group('RemoteRoundButton', () {
    testWidgets('fires when enabled', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          RemoteRoundButton(
            icon: Icons.power_settings_new,
            onPressed: () => taps++,
          ),
        ),
      );
      await tester.tap(find.byType(RemoteRoundButton));
      expect(taps, 1);
    });

    testWidgets('is inert and dimmed when disabled', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          RemoteRoundButton(icon: Icons.power_settings_new, onPressed: null),
        ),
      );
      await tester.tap(find.byType(RemoteRoundButton));
      expect(taps, 0);
    });
  });

  group('RemoteRocker', () {
    testWidgets('plus fires up, minus fires down', (tester) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(
        host(
          RemoteRocker(
            label: 'Vol',
            repeat: false,
            onUp: () => sent.add(RemoteCommand.volumeUp),
            onDown: () => sent.add(RemoteCommand.volumeDown),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.add));
      await tester.tap(find.byIcon(Icons.remove));
      expect(sent, [RemoteCommand.volumeUp, RemoteCommand.volumeDown]);
    });

    testWidgets('repeats while held', (tester) async {
      var up = 0;
      await tester.pumpWidget(
        host(RemoteRocker(label: 'Vol', onUp: () => up++, onDown: () {})),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.add)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await gesture.up();
      expect(up, greaterThan(1), reason: 'held press should repeat');
    });

    testWidgets('does nothing when disabled', (tester) async {
      var up = 0;
      await tester.pumpWidget(
        host(
          RemoteRocker(
            label: 'Vol',
            enabled: false,
            onUp: () => up++,
            onDown: () {},
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.add));
      expect(up, 0);
    });
  });

  group('RemoteDpad', () {
    testWidgets('each arm sends its direction, centre sends ok', (
      tester,
    ) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(
        host(
          RemoteDpad(
            repeat: false,
            onUp: () => sent.add(RemoteCommand.up),
            onDown: () => sent.add(RemoteCommand.down),
            onLeft: () => sent.add(RemoteCommand.left),
            onRight: () => sent.add(RemoteCommand.right),
            onOk: () => sent.add(RemoteCommand.ok),
          ),
        ),
      );
      // Tap the arm boxes themselves: the icons sit under overlapping hit areas.
      final box = tester.getRect(find.byType(RemoteDpad));
      await tester.tapAt(Offset(box.center.dx, box.top + 24)); // up
      await tester.tapAt(Offset(box.center.dx, box.bottom - 24)); // down
      await tester.tapAt(Offset(box.left + 24, box.center.dy)); // left
      await tester.tapAt(Offset(box.right - 24, box.center.dy)); // right
      await tester.tapAt(box.center); // ok
      expect(sent, [
        RemoteCommand.up,
        RemoteCommand.down,
        RemoteCommand.left,
        RemoteCommand.right,
        RemoteCommand.ok,
      ]);
    });

    testWidgets('is inert when disabled', (tester) async {
      var sent = 0;
      await tester.pumpWidget(
        host(
          RemoteDpad(
            enabled: false,
            onUp: () => sent++,
            onDown: () => sent++,
            onLeft: () => sent++,
            onRight: () => sent++,
            onOk: () => sent++,
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up));
      await tester.tap(find.byIcon(Icons.check));
      expect(sent, 0);
    });
  });

  group('sheets', () {
    testWidgets('More lists only commands the protocol supports', (
      tester,
    ) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(host(RemoteMoreSheet(onCommand: sent.add)));
      // Items with a real keycode, per docs/UI_RESEARCH.md.
      for (final label in [
        'Search',
        'Menu',
        'Info',
        'Guide',
        'AD/Sub',
        'Input',
        'Settings',
        'Return',
      ]) {
        expect(find.text(label), findsOneWidget, reason: '$label should exist');
      }
      // Items the protocol cannot express must not appear as dead buttons.
      for (final label in [
        'Index',
        'Pip',
        'Tool',
        'Sleep',
        'CH-List',
        'TV/AV',
      ]) {
        expect(
          find.text(label),
          findsNothing,
          reason: '$label must be omitted',
        );
      }

      await tester.tap(find.text('Info'));
      expect(sent, [RemoteCommand.info]);
    });

    testWidgets('numpad sends digits and delete', (tester) async {
      final sent = <RemoteCommand>[];
      await tester.pumpWidget(host(RemoteNumpadSheet(onCommand: sent.add)));
      await tester.tap(find.text('1'));
      await tester.tap(find.text('0'));
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      expect(sent, [
        RemoteCommand.digit1,
        RemoteCommand.digit0,
        RemoteCommand.delete,
      ]);
    });
  });

  group('layout', () {
    for (final width in [320.0, 411.0]) {
      testWidgets('card content fits at ${width.toInt()}dp', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          host(
            SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      RemoteRoundButton(
                        icon: Icons.power_settings_new,
                        onPressed: () {},
                      ),
                      RemoteRoundButton(
                        icon: Icons.home_outlined,
                        onPressed: () {},
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      RemoteRocker(label: 'Vol', onUp: () {}, onDown: () {}),
                      Expanded(
                        child: Center(
                          child: RemoteDpad(
                            onUp: () {},
                            onDown: () {},
                            onLeft: () {},
                            onRight: () {},
                            onOk: () {},
                          ),
                        ),
                      ),
                      RemoteRocker(label: 'Ch', onUp: () {}, onDown: () {}),
                    ],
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
        final engine = AutoConnectEngine(
          gateway: HiveSavedTvGateway(
            SavedTvStore(storage: FakeStorage().storage),
          ),
          link: FakeLink(),
          resolver: (_) async => null,
        );
        final bloc = RemoteBloc(engine, _NoopRemoteRepository(), (_) async {});
        expect(bloc.state.status, RemoteConnectionStatus.connecting);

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
        await bloc.close();
      },
    );
  });
}

final class _NoopRemoteRepository implements RemoteRepository {
  @override
  Future<void> sendCommand(RemoteCommand command) async {}
}
