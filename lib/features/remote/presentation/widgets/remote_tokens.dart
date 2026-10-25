import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens measured from the Figma mockup
/// (`yvuUZwWtBiriRfk1bJ1O3n`, Remote tab `4003:482`).
///
/// Sizes are the design's own pixels for a 360-wide frame, so they are used
/// as-is: the frame is 360 dp on a 3x device.
abstract final class RemoteTokens {
  // Palette
  static const Color page = Color(0xFFFFFFFF);
  static const Color card = Color(0xFFFFFFFF);
  static const Color tabStrip = Color(0xFFF6F6F6);
  static const Color button = Color(0xFFF0F0F0);
  static const Color dpadSegment = Color(0xFFE8E8E8);
  static const Color dpadHighlight = Color(0xFFD2D2D2);
  static const Color power = Color(0xFFE12D15);
  static const Color ink = Color(0xFF404040);
  static const Color inkStrong = Color(0xFF2C2C2C);
  static const Color inkMuted = Color(0xFF828282);
  static const Color accent = Color(0xFF2163F0);
  static const Color dangerSoft = Color(0xFFFFE1E1);
  static const Color danger = Color(0xFFFA4343);

  // Card
  static const double cardWidth = 327;
  static const double cardHeight = 567;
  static const double cardRadius = 13;
  static const double cardTopOffset = 78;
  static const List<BoxShadow> cardShadow = [
    BoxShadow(color: Color(0x40000000), blurRadius: 4),
  ];

  // Tab strip
  static const double tabStripHeight = 50;

  // Buttons
  static const double buttonSize = 58;
  static const double rockerHeight = 156;
  static const double dpadArmLong = 99;
  static const double dpadArmShort = 51;
  static const double dpadOk = 47;

  /// Overall D-pad box. The mockup's arms span 105–250 horizontally and
  /// 357–502 vertically, i.e. 146×146 — larger than one arm, because the arms
  /// overlap at the corners.
  static const double dpadSize = 146;

  /// Gaps derived from the mockup's centre spacing (58 px button, ~18 px gap).
  static const double gap = 18;
  static const double rowGap = 32;

  static TextTheme textTheme(TextTheme base) {
    final poppins = GoogleFonts.poppinsTextTheme(base);
    return poppins.copyWith(
      titleMedium: poppins.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: ink,
      ),
      bodyMedium: poppins.bodyMedium?.copyWith(fontSize: 16, color: ink),
      labelSmall: poppins.labelSmall?.copyWith(fontSize: 10, color: ink),
    );
  }
}
