import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'remote_tokens.dart';

/// Vertical pill rocker for Volume and Channel.
///
/// The mockup draws one 58×156 pill with a `+` at the top, a caption in the
/// middle and a `−` at the bottom. Each half is a separate hit target, and
/// holding either half repeats.
final class RemoteRocker extends StatefulWidget {
  const RemoteRocker({
    super.key,
    required this.label,
    required this.onUp,
    required this.onDown,
    this.enabled = true,
    this.repeat = true,
  });

  /// Caption in the middle, e.g. "Vol" or "Ch".
  final String label;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final bool enabled;
  final bool repeat;

  @override
  State<RemoteRocker> createState() => _RemoteRockerState();
}

final class _RemoteRockerState extends State<RemoteRocker> {
  bool? _pressedUp;
  bool _holding = false;
  Timer? _holdTimer;
  Timer? _repeatTimer;

  /// Same cadence as the D-pad repeat: 500 ms before the first repeat, then
  /// every 180 ms. Deliberately client-side — see docs/UI_RESEARCH.md.
  static const _holdDelay = Duration(milliseconds: 500);
  static const _repeatEvery = Duration(milliseconds: 180);

  @override
  void dispose() {
    _holdTimer?.cancel();
    _repeatTimer?.cancel();
    super.dispose();
  }

  void _cancelTimers() {
    _holdTimer?.cancel();
    _repeatTimer?.cancel();
    _holdTimer = null;
    _repeatTimer = null;
  }

  void _start(bool up) {
    if (!widget.enabled) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pressedUp = up;
      _holding = true;
    });
    _fire(up);
    if (!widget.repeat) return;
    _cancelTimers();
    _holdTimer = Timer(_holdDelay, () {
      if (!mounted || !_holding || _pressedUp != up) return;
      _loop(up);
    });
  }

  void _loop(bool up) {
    _repeatTimer = Timer(_repeatEvery, () {
      if (!mounted || !_holding || _pressedUp != up) return;
      _fire(up);
      _loop(up);
    });
  }

  void _fire(bool up) {
    if (up) {
      widget.onUp();
    } else {
      widget.onDown();
    }
  }

  void _stop() {
    _cancelTimers();
    if (!_holding) return;
    setState(() {
      _holding = false;
      _pressedUp = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: RemoteTokens.buttonSize,
      height: RemoteTokens.rockerHeight,
      decoration: BoxDecoration(
        color: widget.enabled
            ? RemoteTokens.button
            : RemoteTokens.button.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(RemoteTokens.buttonSize / 2),
      ),
      child: Column(
        children: [
          _half(Icons.add, true, theme),
          Expanded(
            child: Center(
              child: Text(
                widget.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: widget.enabled
                      ? RemoteTokens.inkMuted
                      : RemoteTokens.inkMuted.withValues(alpha: 0.5),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          _half(Icons.remove, false, theme),
        ],
      ),
    );
  }

  Widget _half(IconData icon, bool up, ThemeData theme) {
    final pressed = _pressedUp == up;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: '${widget.label} ${up ? 'up' : 'down'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _start(up),
        onTapUp: (_) => _stop(),
        onTapCancel: _stop,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          height: RemoteTokens.buttonSize,
          decoration: BoxDecoration(
            color: pressed ? RemoteTokens.dpadHighlight : Colors.transparent,
            borderRadius: BorderRadius.circular(RemoteTokens.buttonSize / 2),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 24,
            color: widget.enabled
                ? RemoteTokens.ink
                : RemoteTokens.ink.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}
