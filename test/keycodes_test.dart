import 'package:flutter_test/flutter_test.dart';
import 'package:remote/core/drivers/android_tv/android_keycodes.dart';
import 'package:remote/core/enums/remote_command.dart';

void main() {
  test('MVP button set maps to distinct Android key codes', () {
    const mvp = [
      RemoteCommand.power,
      RemoteCommand.volumeUp,
      RemoteCommand.volumeDown,
      RemoteCommand.mute,
      RemoteCommand.channelUp,
      RemoteCommand.channelDown,
      RemoteCommand.up,
      RemoteCommand.down,
      RemoteCommand.left,
      RemoteCommand.right,
      RemoteCommand.ok,
      RemoteCommand.back,
      RemoteCommand.home,
    ];
    final codes = mvp.map(remoteCommandToAndroidKeyCode).toList();
    expect(codes.toSet().length, mvp.length);
    expect(remoteCommandToAndroidKeyCode(RemoteCommand.power), 26);
    expect(remoteCommandToAndroidKeyCode(RemoteCommand.ok), 23);
  });
}
