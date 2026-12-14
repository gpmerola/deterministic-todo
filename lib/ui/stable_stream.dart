import 'package:flutter/widgets.dart';

/// A [StreamBuilder] whose stream is created once per widget state, so a
/// rebuild (keyboard, rotation, an outer stream) never re-runs the SQLite
/// query behind it (build 380: also used by Cestino and Senza data).
class StableStream<T> extends StatefulWidget {
  const StableStream({required this.create, required this.builder, super.key});
  final Stream<T> Function() create;
  final AsyncWidgetBuilder<T> builder;
  @override
  State<StableStream<T>> createState() => _StableStreamState<T>();
}

class _StableStreamState<T> extends State<StableStream<T>> {
  late final stream = widget.create();
  @override
  Widget build(BuildContext context) =>
      StreamBuilder<T>(stream: stream, builder: widget.builder);
}
