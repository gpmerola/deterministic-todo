import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/link_syntax.dart';
import '../domain/text_fold.dart';

/// Renders Markdown links without exposing their raw URLs.
class LinkedText extends StatefulWidget {
  const LinkedText(
    this.value, {
    this.style,
    this.onHold,
    this.maxLines,
    this.overflow = TextOverflow.clip,
    this.highlight = const [],
    super.key,
  });

  /// Search words to emphasise in the plain parts of [value].
  final List<String> highlight;

  final String value;
  final ValueChanged<int>? onHold;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow overflow;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  final recognizers = <TapGestureRecognizer>[];

  @override
  void didUpdateWidget(covariant LinkedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _disposeRecognizers();
  }

  void _disposeRecognizers() {
    for (final recognizer in recognizers) {
      recognizer.dispose();
    }
    recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  Iterable<InlineSpan> _plain(BuildContext context, String text) sync* {
    final ranges = searchHighlightRanges(text, widget.highlight);
    if (ranges.isEmpty) {
      yield TextSpan(text: text);
      return;
    }
    final scheme = Theme.of(context).colorScheme;
    var offset = 0;
    for (final (start, end) in ranges) {
      if (start > offset) yield TextSpan(text: text.substring(offset, start));
      yield TextSpan(
        text: text.substring(start, end),
        style: TextStyle(
          backgroundColor: scheme.tertiaryContainer,
          color: scheme.onTertiaryContainer,
        ),
      );
      offset = end;
    }
    if (offset < text.length) yield TextSpan(text: text.substring(offset));
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final spans = <InlineSpan>[];
    var offset = 0;
    final displayValue = linkifyPlainUrls(widget.value);
    final matches = markdownLinkPattern.allMatches(displayValue).toList();
    final labels = displayLinkLabels([
      for (final match in matches) (match.group(1)!, match.group(2)!),
    ]);
    for (final (index, match) in matches.indexed) {
      if (match.start > offset) {
        spans.addAll(
          _plain(context, displayValue.substring(offset, match.start)),
        );
      }
      final uri = Uri.parse(match.group(2)!);
      if (widget.onHold != null) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: GestureDetector(
              onTap: () => launchUrl(uri, mode: LaunchMode.externalApplication),
              onLongPress: () => widget.onHold!(index),
              child: Text(
                labels[index],
                style: (widget.style ?? DefaultTextStyle.of(context).style)
                    .copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      decoration: TextDecoration.underline,
                    ),
              ),
            ),
          ),
        );
        offset = match.end;
        continue;
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => launchUrl(uri, mode: LaunchMode.externalApplication);
      recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: labels[index],
          recognizer: recognizer,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
            decorationColor: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
      offset = match.end;
    }
    if (offset < displayValue.length) {
      spans.addAll(_plain(context, displayValue.substring(offset)));
    }
    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}
