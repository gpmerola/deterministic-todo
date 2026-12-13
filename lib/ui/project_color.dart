import 'package:flutter/material.dart';

/// The project colour, shared by Progetti, the editor and quick add
/// (build 380: the same dot wherever a project is named).
Color projectColor(String? value) => switch (value) {
  'red' || 'berry_red' => Colors.red,
  'orange' => Colors.orange,
  'yellow' => Colors.amber,
  'blue' || 'sky_blue' => Colors.blue,
  'purple' || 'violet' => Colors.purple,
  'pink' || 'magenta' => Colors.pink,
  'green' || 'lime_green' => Colors.green,
  _ => Colors.grey,
};

/// The small dot drawn before a project name.
class ProjectDot extends StatelessWidget {
  const ProjectDot(this.color, {this.size = 10, super.key});

  final String? color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.circle, size: size, color: projectColor(color));
}
