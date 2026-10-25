import '../../enums/remote_command.dart';

/// Maps [RemoteCommand] to Android `KeyEvent` key codes.
///
/// Every value is copied from `enum RemoteKeyCode` in `remotemessage.proto`
/// (androidtvremote2 v0.3.2) — not from memory. Names in the comments are the
/// enum member each number came from.
int remoteCommandToAndroidKeyCode(RemoteCommand command) {
  return switch (command) {
    RemoteCommand.power => 26, // KEYCODE_POWER
    RemoteCommand.volumeUp => 24, // KEYCODE_VOLUME_UP
    RemoteCommand.volumeDown => 25, // KEYCODE_VOLUME_DOWN
    RemoteCommand.mute => 164, // KEYCODE_VOLUME_MUTE
    RemoteCommand.home => 3, // KEYCODE_HOME
    RemoteCommand.back => 4, // KEYCODE_BACK
    RemoteCommand.menu => 82, // KEYCODE_MENU
    RemoteCommand.up => 19, // KEYCODE_DPAD_UP
    RemoteCommand.down => 20, // KEYCODE_DPAD_DOWN
    RemoteCommand.left => 21, // KEYCODE_DPAD_LEFT
    RemoteCommand.right => 22, // KEYCODE_DPAD_RIGHT
    RemoteCommand.ok => 23, // KEYCODE_DPAD_CENTER
    RemoteCommand.play => 126, // KEYCODE_MEDIA_PLAY
    RemoteCommand.pause => 127, // KEYCODE_MEDIA_PAUSE
    RemoteCommand.stop => 86, // KEYCODE_MEDIA_STOP
    RemoteCommand.next => 87, // KEYCODE_MEDIA_NEXT
    RemoteCommand.previous => 88, // KEYCODE_MEDIA_PREVIOUS
    RemoteCommand.channelUp => 166, // KEYCODE_CHANNEL_UP
    RemoteCommand.channelDown => 167, // KEYCODE_CHANNEL_DOWN
    RemoteCommand.fastForward => 90, // KEYCODE_MEDIA_FAST_FORWARD
    RemoteCommand.rewind => 89, // KEYCODE_MEDIA_REWIND
    RemoteCommand.voice => 231, // KEYCODE_VOICE_ASSIST
    RemoteCommand.info => 165, // KEYCODE_INFO
    RemoteCommand.search => 84, // KEYCODE_SEARCH
    RemoteCommand.settings => 176, // KEYCODE_SETTINGS
    RemoteCommand.input => 178, // KEYCODE_TV_INPUT
    RemoteCommand.guide => 172, // KEYCODE_GUIDE
    RemoteCommand.audioDescription => 252, // KEYCODE_TV_AUDIO_DESCRIPTION
    RemoteCommand.digit0 => 7, // KEYCODE_0
    RemoteCommand.digit1 => 8, // KEYCODE_1
    RemoteCommand.digit2 => 9, // KEYCODE_2
    RemoteCommand.digit3 => 10, // KEYCODE_3
    RemoteCommand.digit4 => 11, // KEYCODE_4
    RemoteCommand.digit5 => 12, // KEYCODE_5
    RemoteCommand.digit6 => 13, // KEYCODE_6
    RemoteCommand.digit7 => 14, // KEYCODE_7
    RemoteCommand.digit8 => 15, // KEYCODE_8
    RemoteCommand.digit9 => 16, // KEYCODE_9
    RemoteCommand.delete => 67, // KEYCODE_DEL
    RemoteCommand.playPause => 85, // KEYCODE_MEDIA_PLAY_PAUSE
  };
}

/// Maps a Unicode code point to an Android key code.
/// Returns null for unsupported characters.
int? charCodeToAndroidKeyCode(int char) {
  if (char >= 0x30 && char <= 0x39) return char - 0x30 + 7; // KEYCODE_0..9
  if (char >= 0x41 && char <= 0x5a) return char - 0x41 + 29; // KEYCODE_A..Z
  if (char >= 0x61 && char <= 0x7a) return char - 0x61 + 29; // lowercase A..Z
  return switch (char) {
    0x20 => 62, // SPACE -> KEYCODE_SPACE
    0x2e => 56, // . -> KEYCODE_PERIOD
    0x2c => 55, // , -> KEYCODE_COMMA
    0x21 => 75, // ! -> KEYCODE_PLUS (shifted 1)
    _ => null,
  };
}
