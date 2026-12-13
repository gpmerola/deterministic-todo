import 'package:flutter/material.dart';

import '../domain/link_syntax.dart';

class TaskLinkDialog extends StatefulWidget {
  const TaskLinkDialog({
    this.selectedText,
    this.initialUrl,
    this.progress,
    this.details,
    this.onSkip,
    super.key,
  });
  final String? selectedText, initialUrl, progress;
  final Widget? details;
  final VoidCallback? onSkip;
  @override
  State<TaskLinkDialog> createState() => _TaskLinkDialogState();
}

class _TaskLinkDialogState extends State<TaskLinkDialog> {
  late final url = TextEditingController(text: widget.initialUrl);
  late final label = TextEditingController(text: widget.selectedText);
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null) {
      url.selection = TextSelection(
        baseOffset: 0,
        extentOffset: url.text.length,
      );
    }
  }

  @override
  void dispose() {
    url.dispose();
    label.dispose();
    super.dispose();
  }

  void _submit() {
    final uri = Uri.tryParse(normalizeWebUrl(url.text));
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        uri.toString().contains(')') ||
        RegExp(r'[\[\]]').hasMatch(label.text)) {
      setState(() => error = 'Inserisci un indirizzo Web valido.');
      return;
    }
    Navigator.pop(context, (url: uri.toString(), label: label.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      widget.progress ??
          (widget.initialUrl == null ? 'Aggiungi link' : 'Sostituisci link'),
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?widget.details,
        TextField(
          key: const ValueKey('link-url'),
          controller: url,
          autofocus: true,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'Indirizzo',
            hintText: 'https://…',
            errorText: error,
          ),
          onSubmitted: (_) => _submit(),
        ),
        TextField(
          key: const ValueKey('link-label'),
          controller: label,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Nome (facoltativo)'),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.onSkip == null ? 'Annulla' : 'Esci'),
      ),
      if (widget.onSkip != null)
        TextButton(onPressed: widget.onSkip, child: const Text('Salta')),
      FilledButton(
        onPressed: _submit,
        child: Text(
          widget.initialUrl == null
              ? 'Collega'
              : widget.progress == null
              ? 'Sostituisci'
              : 'Sostituisci e continua',
        ),
      ),
    ],
  );
}
