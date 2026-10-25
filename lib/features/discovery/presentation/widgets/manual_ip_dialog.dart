import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remote/core/discovery/providers/manual/manual_address.dart';

/// Asks the user for a TV IPv4 address.
///
/// Returns the normalized address, or null when cancelled.
Future<String?> showManualIpDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _ManualIpDialog(),
  );
}

final class _ManualIpDialog extends StatefulWidget {
  const _ManualIpDialog();

  @override
  State<_ManualIpDialog> createState() => _ManualIpDialogState();
}

final class _ManualIpDialogState extends State<_ManualIpDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _text => _controller.text;
  String? get _normalized => normalizeIpv4(_text);
  bool get _canSubmit => _normalized != null;

  void _submit() {
    if (_canSubmit) Navigator.of(context).pop(_normalized);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add TV by IP'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: 'IP address',
          hintText: '192.168.1.42',
          helperText: 'Find it in Android TV settings → Network.',
          errorText: _text.trim().isEmpty || _canSubmit
              ? null
              : 'Enter a valid IPv4 address',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('Connect'),
        ),
      ],
    );
  }
}
