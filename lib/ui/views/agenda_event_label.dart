import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'agenda_word_wrap.dart';

/// Time and title of a week-view event block, drawn by one render object
/// with text layouts shared across pages (build 365).
///
/// Paints exactly what build 268 drew with a LayoutBuilder, a Column, one
/// `Text` for the time and one per title line: same thresholds, same lines
/// from [wrapWords] (measured with the bare style, drawn with the theme's,
/// as 268 does), same clips. Each `Text` laid its paragraph out again on
/// every page change; here a laid-out paragraph is reused while its text,
/// style and width are unchanged, which is most of the cost of a dense week
/// (diagnostics of 13 October and 10 December 2026). The goldens of
/// `test/agenda_week_golden_test.dart` lock the look.
class AgendaEventLabel extends StatelessWidget {
  const AgendaEventLabel({
    required this.title,
    required this.startTime,
    required this.span,
    required this.color,
    required this.cancelled,
    super.key,
  });

  /// Title as displayed (marks already applied).
  final String title;

  /// Start time, the only time a block shows since build 380; [span] is
  /// kept for the accessibility label and callers that need it.
  final String startTime;
  final String span;
  final Color color;
  final bool cancelled;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    // Spacing overrides and selection change what `Text` draws in ways this
    // label does not reproduce: draw with the widgets of build 268 there.
    if (media?.lineHeightScaleFactorOverride != null ||
        media?.letterSpacingOverride != null ||
        media?.wordSpacingOverride != null ||
        SelectionContainer.maybeOf(context) != null) {
      return _WidgetLabel(this);
    }
    final defaults = DefaultTextStyle.of(context);
    return _EventLabelLeaf(
      label: this,
      text: AgendaLabelText(
        defaultStyle: defaults.style,
        boldText: MediaQuery.boldTextOf(context),
        scaler: MediaQuery.textScalerOf(context),
        textAlign: defaults.textAlign ?? TextAlign.start,
        textDirection: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
        textWidthBasis: defaults.textWidthBasis,
        textHeightBehavior:
            defaults.textHeightBehavior ??
            DefaultTextHeightBehavior.maybeOf(context),
      ),
    );
  }
}

/// Text settings that `Text` would read from the context.
@immutable
class AgendaLabelText {
  const AgendaLabelText({
    required this.defaultStyle,
    required this.boldText,
    required this.scaler,
    required this.textAlign,
    required this.textDirection,
    required this.locale,
    required this.textWidthBasis,
    required this.textHeightBehavior,
  });

  /// What a label inside a canvas `Material` (the week blocks) reads:
  /// that Material sets the theme's bodyMedium as default text style.
  factory AgendaLabelText.forMaterial(BuildContext context) => AgendaLabelText(
    defaultStyle: Theme.of(context).textTheme.bodyMedium!,
    boldText: MediaQuery.boldTextOf(context),
    scaler: MediaQuery.textScalerOf(context),
    textAlign: TextAlign.start,
    textDirection: Directionality.of(context),
    locale: Localizations.maybeLocaleOf(context),
    textWidthBasis: TextWidthBasis.parent,
    textHeightBehavior: DefaultTextHeightBehavior.maybeOf(context),
  );

  final TextStyle defaultStyle;
  final bool boldText;
  final TextScaler scaler;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final Locale? locale;
  final TextWidthBasis textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;

  /// What `Text` does with an inheriting style.
  TextStyle effective(TextStyle style) {
    final merged = defaultStyle.merge(style);
    return boldText
        ? merged.merge(const TextStyle(fontWeight: FontWeight.bold))
        : merged;
  }

  @override
  bool operator ==(Object other) =>
      other is AgendaLabelText &&
      other.defaultStyle == defaultStyle &&
      other.boldText == boldText &&
      other.scaler == scaler &&
      other.textAlign == textAlign &&
      other.textDirection == textDirection &&
      other.locale == locale &&
      other.textWidthBasis == textWidthBasis &&
      other.textHeightBehavior == textHeightBehavior;

  @override
  int get hashCode => Object.hash(
    defaultStyle,
    boldText,
    scaler,
    textAlign,
    textDirection,
    locale,
    textWidthBasis,
    textHeightBehavior,
  );
}

/// Block geometry of build 268: wide from 90 px, title only under 30 px.
bool agendaLabelWide(double width) => width >= 90;
bool agendaLabelTitleOnly(double height) => height < 30;

TextStyle _base(Color color, bool wide) =>
    TextStyle(color: color, fontSize: wide ? 11 : 9.5, height: 1.15);

TextStyle agendaLabelTitleStyle(Color color, bool wide, bool cancelled) =>
    _base(color, wide).copyWith(
      fontWeight: FontWeight.w600,
      decoration: cancelled ? TextDecoration.lineThrough : null,
    );

TextStyle agendaLabelTimeStyle(Color color, bool wide) => _base(
  color,
  wide,
).copyWith(fontWeight: FontWeight.w800, fontSize: wide ? 10.5 : 9);

/// Lays out, ahead of time, the paragraphs a label of this [size] will
/// draw, so a page about to appear finds them ready. Pure cache warming:
/// nothing is drawn and what is drawn never depends on it.
void prepareAgendaEventLabel(
  AgendaLabelText text,
  Size size, {
  required String title,
  required String startTime,
  required String span,
  required Color color,
  required bool cancelled,
}) {
  _layoutLabel(
    text,
    size,
    title: title,
    time: startTime,
    color: color,
    cancelled: cancelled,
  );
}

class _Line {
  const _Line(this.painter, this.offset, this.size, this.clip);
  final TextPainter painter;
  final Offset offset;
  final Size size;
  final bool clip;
}

class _LabelLayout {
  const _LabelLayout(this.time, this.titleClip, this.lines);
  final _Line? time;
  final Rect titleClip;
  final List<_Line> lines;
}

/// The positions a Column of `Text` widgets gives, and the clips each
/// RenderParagraph and the ClipRect of the title apply.
_LabelLayout _layoutLabel(
  AgendaLabelText text,
  Size size, {
  required String title,
  required String time,
  required Color color,
  required bool cancelled,
}) {
  final width = size.width;
  final wide = agendaLabelWide(width);
  final titleRaw = agendaLabelTitleStyle(color, wide, cancelled);
  _Line? timeLine;
  var top = 0.0;
  if (!agendaLabelTitleOnly(size.height)) {
    // Text(maxLines: 1, softWrap: false, overflow: clip) stretched to the
    // block width: laid out unbounded, at least as wide as the block.
    final painter = agendaLabelParagraph(
      text,
      time,
      text.effective(agendaLabelTimeStyle(color, wide)),
      minWidth: width,
      maxWidth: double.infinity,
      ellipsis: false,
    );
    final box = BoxConstraints.tightFor(width: width).constrain(painter.size);
    timeLine = _Line(painter, Offset.zero, box, _overflows(painter, box));
    top = box.height;
  }
  final titleHeight = size.height - top < 0 ? 0.0 : size.height - top;
  final titleStyle = text.effective(titleRaw);
  final lines = <_Line>[];
  var y = top;
  for (final line in wrapWords(title, titleRaw, width, text.scaler)) {
    // Text(maxLines: 1, softWrap: false, overflow: ellipsis), loose width.
    final painter = agendaLabelParagraph(
      text,
      line,
      titleStyle,
      minWidth: 0,
      maxWidth: width,
      ellipsis: true,
    );
    final box = BoxConstraints(maxWidth: width).constrain(painter.size);
    lines.add(_Line(painter, Offset(0, y), box, _overflows(painter, box)));
    y += box.height;
    if (y >= size.height) break; // Further lines are clipped away.
  }
  return _LabelLayout(
    timeLine,
    Rect.fromLTWH(0, top, width, titleHeight),
    lines,
  );
}

bool _overflows(TextPainter painter, Size box) =>
    box.height < painter.height ||
    painter.didExceedMaxLines ||
    box.width < painter.width;

/// A laid-out single-line paragraph, shared while text, style and width
/// are the same. Least recently used entries are dropped past the capacity;
/// they are not disposed, since a label may still paint them, and the
/// engine frees them when no longer referenced.
@visibleForTesting
TextPainter agendaLabelParagraph(
  AgendaLabelText text,
  String value,
  TextStyle style, {
  required double minWidth,
  required double maxWidth,
  required bool ellipsis,
}) {
  final key = (value, style, minWidth, maxWidth, ellipsis, text);
  final cached = _paragraphs.remove(key);
  if (cached != null) return _paragraphs[key] = cached;
  final painter = TextPainter(
    text: TextSpan(style: style, text: value),
    textAlign: text.textAlign,
    textDirection: text.textDirection,
    textScaler: text.scaler,
    maxLines: 1,
    ellipsis: ellipsis ? '…' : null,
    locale: text.locale,
    textWidthBasis: text.textWidthBasis,
    textHeightBehavior: text.textHeightBehavior,
  )..layout(minWidth: minWidth, maxWidth: maxWidth);
  _paragraphs[key] = painter;
  if (_paragraphs.length > agendaLabelParagraphCapacity) {
    _paragraphs.remove(_paragraphs.keys.first);
  }
  if (!_fontListener) {
    _fontListener = true;
    PaintingBinding.instance.systemFonts.addListener(_paragraphs.clear);
  }
  return painter;
}

/// About three dense weeks (the visible one and its neighbours).
@visibleForTesting
const agendaLabelParagraphCapacity = 1024;

@visibleForTesting
int get agendaLabelParagraphCount => _paragraphs.length;

@visibleForTesting
void clearAgendaLabelParagraphs() => _paragraphs.clear();

final _paragraphs =
    <(String, TextStyle, double, double, bool, AgendaLabelText), TextPainter>{};
var _fontListener = false;

class _EventLabelLeaf extends LeafRenderObjectWidget {
  const _EventLabelLeaf({required this.label, required this.text});

  final AgendaEventLabel label;
  final AgendaLabelText text;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEventLabel(label, text);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderEventLabel renderObject,
  ) {
    renderObject.update(label, text);
  }
}

class _RenderEventLabel extends RenderBox {
  _RenderEventLabel(this._label, this._text);

  AgendaEventLabel _label;
  AgendaLabelText _text;
  _LabelLayout? _layout;

  void update(AgendaEventLabel label, AgendaLabelText text) {
    if (label.title == _label.title &&
        label.startTime == _label.startTime &&
        label.span == _label.span &&
        label.color == _label.color &&
        label.cancelled == _label.cancelled &&
        text == _text) {
      return;
    }
    _label = label;
    _text = text;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  /// Start time only, also in wide cells (build 380): the end is in the
  /// event sheet, and the title gains the room.
  String get _time => _label.startTime;

  String? _semantics;

  String get _semanticLabel => !hasSize || agendaLabelTitleOnly(size.height)
      ? _label.title
      : '${_label.span}\n${_label.title}';

  @override
  void performLayout() {
    size = constraints.biggest.isFinite
        ? constraints.biggest
        : constraints.smallest;
    if (_semantics != null && _semantics != _semanticLabel) {
      markNeedsSemanticsUpdate();
    }
    _layout = _layoutLabel(
      _text,
      size,
      title: _label.title,
      time: _time,
      color: _label.color,
      cancelled: _label.cancelled,
    );
  }

  @override
  bool get isRepaintBoundary => false;

  void _paintLine(Canvas canvas, Offset offset, _Line line) {
    final at = offset + line.offset;
    if (line.clip) {
      canvas
        ..save()
        ..clipRect(at & line.size);
    }
    line.painter.paint(canvas, at);
    if (line.clip) canvas.restore();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final layout = _layout;
    if (layout == null) return;
    final canvas = context.canvas;
    if (layout.time != null) _paintLine(canvas, offset, layout.time!);
    // The title's ClipRect: a hard edge, like Clip.hardEdge.
    canvas
      ..save()
      ..clipRect(layout.titleClip.shift(offset), doAntiAlias: false);
    for (final line in layout.lines) {
      _paintLine(canvas, offset, line);
    }
    canvas.restore();
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      // Before the first layout only the title is known to be shown.
      ..label = _semantics = _semanticLabel
      ..textDirection = _text.textDirection;
  }
}

/// The widgets of build 268, for the rare settings the leaf leaves to them.
class _WidgetLabel extends StatelessWidget {
  const _WidgetLabel(this.label);

  final AgendaEventLabel label;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = agendaLabelWide(constraints.maxWidth);
      final title = AgendaWordWrap(
        label.title,
        style: agendaLabelTitleStyle(label.color, wide, label.cancelled),
      );
      if (agendaLabelTitleOnly(constraints.maxHeight)) return title;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label.startTime,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: agendaLabelTimeStyle(label.color, wide),
          ),
          Expanded(child: title),
        ],
      );
    },
  );
}
