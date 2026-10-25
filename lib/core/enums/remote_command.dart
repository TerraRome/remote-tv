/// Logical buttons the app can send to a TV.
///
/// Only commands that map to a real key code in `remotemessage.proto` (or, for
/// the media/app entries, a documented message) are listed here. Anything the
/// protocol cannot express is deliberately absent — see `docs/UI_RESEARCH.md`.
enum RemoteCommand {
  // Row 1
  power,
  home,

  // Row 2 / rockers
  volumeUp,
  volumeDown,
  mute,
  channelUp,
  channelDown,

  // D-pad
  up,
  down,
  left,
  right,
  ok,
  back,
  menu,

  // "More" sheet
  info,
  search,
  settings,
  input,
  guide,
  audioDescription,

  // Numpad
  digit0,
  digit1,
  digit2,
  digit3,
  digit4,
  digit5,
  digit6,
  digit7,
  digit8,
  digit9,
  delete,

  // Media row (tab B2)
  playPause,
  next,
  previous,
  fastForward,
  rewind,

  // Legacy entries kept for the existing widgets
  play,
  pause,
  stop,
  voice,
}
