import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'remote_tokens.dart';

/// Round button used throughout the remote card: 58 dp, `#F0F0F0`, soft press.
///
/// [onPressed] null renders the disabled state (dimmed, no ripple), which is what
/// the "not connected" screen shows.
final class RemoteRoundButton extends StatefulWidget {
  const RemoteRoundButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.label,
    this.background = RemoteTokens.button,
    this.foreground = RemoteTokens.ink,
    this.size = RemoteTokens.buttonSize,
    this.iconSize = 24,
  });

  final IconData icon;
  final VoidCallback? onPressed;

  /// Small caption under the icon, as the mockup does for Vol/Ch.
  final String? label;
  final Color background;
  final Color foreground;
  final double size;
  final double iconSize;

  @override
  State<RemoteRoundButton> createState() => _RemoteRoundButtonState();
}

final class _RemoteRoundButtonState extends State<RemoteRoundButton> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null;

  void _down(TapDownDetails _) {
    if (!_enabled) return;
    HapticFeedback.selectionClick();
    setState(() => _pressed = true);
  }

  void _up(TapUpDetails _) {
    if (_pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final bg = _enabled
        ? (_pressed
              ? Color.alphaBlend(Colors.black12, widget.background)
              : widget.background)
        : widget.background.withValues(alpha: 0.5);

    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: _down,
        onTapUp: _up,
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Icon(
            widget.icon,
            size: widget.iconSize,
            color: _enabled
                ? widget.foreground
                : widget.foreground.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}
