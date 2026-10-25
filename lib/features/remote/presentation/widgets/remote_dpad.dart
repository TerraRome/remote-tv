import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'remote_tokens.dart';

/// Circular D-pad built from four rounded arms around a 47 dp OK button.
///
/// Geometry follows the mockup: the up/down arms are 99×51, the left/right arms
/// 51×99, and OK is a 47 dp circle in the middle. Holding an arm repeats.
final class RemoteDpad extends StatefulWidget {
  const RemoteDpad({
    super.key,
    required this.onUp,
    required this.onDown,
    required this.onLeft,
    required this.onRight,
    required this.onOk,
    this.enabled = true,
    this.repeat = true,
  });

  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onLeft;
  final VoidCallback onRight;
  final VoidCallback onOk;
  final bool enabled;
  final bool repeat;

  @override
  State<RemoteDpad> createState() => _RemoteDpadState();
}

enum _Arm { up, down, left, right }

final class _RemoteDpadState extends State<RemoteDpad> {
  _Arm? _pressed;
  bool _holding = false;
  Timer? _holdTimer;
  Timer? _repeatTimer;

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

  void _start(_Arm arm) {
    if (!widget.enabled) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pressed = arm;
      _holding = true;
    });
    _fire(arm);
    if (!widget.repeat) return;
    _cancelTimers();
    _holdTimer = Timer(_holdDelay, () {
      if (!mounted || !_holding || _pressed != arm) return;
      _loop(arm);
    });
  }

  void _loop(_Arm arm) {
    _repeatTimer = Timer(_repeatEvery, () {
      if (!mounted || !_holding || _pressed != arm) return;
      _fire(arm);
      _loop(arm);
    });
  }

  void _fire(_Arm arm) {
    switch (arm) {
      case _Arm.up:
        widget.onUp();
      case _Arm.down:
        widget.onDown();
      case _Arm.left:
        widget.onLeft();
      case _Arm.right:
        widget.onRight();
    }
  }

  void _stop() {
    _cancelTimers();
    if (!_holding) return;
    setState(() {
      _holding = false;
      _pressed = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The mockup's D-pad is a circle of diameter 146 centred at (178, 429), not
    // four rectangles: at the vertical centre it is 146 wide, at the top edge
    // only 47. Each arrow gets a 47 dp tap target on the ring, and OK sits in
    // the middle — no overlapping hit areas.
    const size = RemoteTokens.dpadSize;
    const tap = RemoteTokens.dpadOk;
    const ring = (size - tap) / 2; // 49.5

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: widget.enabled
                    ? RemoteTokens.dpadSegment
                    : RemoteTokens.dpadSegment.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            left: ring,
            top: 0,
            child: _arm(_Arm.up, Icons.keyboard_arrow_up, tap),
          ),
          Positioned(
            left: ring,
            bottom: 0,
            child: _arm(_Arm.down, Icons.keyboard_arrow_down, tap),
          ),
          Positioned(
            left: 0,
            top: ring,
            child: _arm(_Arm.left, Icons.keyboard_arrow_left, tap),
          ),
          Positioned(
            right: 0,
            top: ring,
            child: _arm(_Arm.right, Icons.keyboard_arrow_right, tap),
          ),
          Positioned(left: ring, top: ring, child: _okButton(tap)),
        ],
      ),
    );
  }

  Widget _arm(_Arm arm, IconData icon, double size) {
    final pressed = _pressed == arm;
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: 'D-pad ${arm.name}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _start(arm),
        onTapUp: (_) => _stop(),
        onTapCancel: _stop,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 90),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: pressed ? RemoteTokens.dpadHighlight : Colors.transparent,
            shape: BoxShape.circle,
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

  Widget _okButton(double size) {
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: 'OK',
      child: GestureDetector(
        onTap: widget.enabled
            ? () {
                HapticFeedback.selectionClick();
                widget.onOk();
              }
            : null,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: widget.enabled
                ? RemoteTokens.dpadHighlight
                : RemoteTokens.dpadHighlight.withValues(alpha: 0.5),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.check,
            size: 22,
            color: widget.enabled
                ? RemoteTokens.ink
                : RemoteTokens.ink.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}
