import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Idle timeout the UI assumes when the driver does not report one.
const _defaultSessionTimeout = Duration(seconds: 60);

/// Full page for entering the 6-symbol hex code shown on the TV screen.
///
/// A page rather than a dialog: the keyboard plus a live countdown do not fit
/// comfortably in an AlertDialog.
final class PairingCodeEntry extends StatefulWidget {
  final String deviceName;
  final DateTime? expiresAt;
  final ValueChanged<String> onSubmit;
  final VoidCallback onCancel;

  const PairingCodeEntry({
    super.key,
    required this.deviceName,
    required this.onSubmit,
    required this.onCancel,
    this.expiresAt,
  });

  @override
  State<PairingCodeEntry> createState() => _PairingCodeEntryState();
}

final class _PairingCodeEntryState extends State<PairingCodeEntry> {
  final _controller = TextEditingController();
  Timer? _ticker;

  static final _hexOnly = RegExp(r'^[0-9A-F]{6}$');

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _startTicker();
  }

  @override
  void didUpdateWidget(covariant PairingCodeEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) _startTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  /// Repaints once a second so the countdown ticks.
  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Duration get _remaining {
    final expiresAt = widget.expiresAt;
    if (expiresAt == null) return _defaultSessionTimeout;
    final left = expiresAt.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  bool get _expired => _remaining == Duration.zero;

  String get _code => _controller.text;

  bool get _canSubmit => !_expired && _hexOnly.hasMatch(_code);

  void _submit() {
    if (!_canSubmit) return;
    FocusScope.of(context).unfocus();
    widget.onSubmit(_code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final remaining = _remaining;
    final seconds = remaining.inSeconds;
    final expiringSoon = !_expired && seconds <= 10;
    final total = _defaultSessionTimeout.inSeconds;
    final progress = (seconds / total).clamp(0.0, 1.0);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.tv_outlined, size: 48, color: colors.primary),
                const SizedBox(height: 12),
                Text(
                  'Enter the code from your TV',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  '${widget.deviceName} is showing a 6-symbol code on its '
                  'screen. Type it exactly as shown — numbers 0-9 and '
                  'letters A-F.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                MediaQuery.withClampedTextScaling(
                  // The field must stay one line at 320dp; the labels around it
                  // still follow the full system text scale.
                  maxScaleFactor: 1.3,
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
                    enabled: !_expired,
                    textAlign: TextAlign.center,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
                      LengthLimitingTextInputFormatter(6),
                      TextInputFormatter.withFunction(
                        (oldValue, newValue) => newValue.copyWith(
                          text: newValue.text.toUpperCase(),
                        ),
                      ),
                    ],
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontFamilyFallback: const ['Menlo', 'Courier New'],
                      fontWeight: FontWeight.w600,
                      letterSpacing: 8,
                      color: _expired ? colors.onSurfaceVariant : null,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Pairing code',
                      hintText: 'A1B2C3',
                      counterText: '',
                      border: const OutlineInputBorder(),
                      errorText: _expired ? 'This code has expired' : null,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      expiringSoon || _expired
                          ? Icons.timer_off_outlined
                          : Icons.timer_outlined,
                      size: 18,
                      color: expiringSoon || _expired
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _expired
                            ? 'Session ended. Start over to get a new code.'
                            : expiringSoon
                            ? 'Expires in ${_format(remaining)} — hurry'
                            : 'Expires in ${_format(remaining)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: expiringSoon || _expired
                              ? colors.error
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    color: expiringSoon || _expired ? colors.error : null,
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _canSubmit ? _submit : null,
                  child: const Text('Pair'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: widget.onCancel,
                  child: Text(_expired ? 'Start over' : 'Cancel'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _format(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
