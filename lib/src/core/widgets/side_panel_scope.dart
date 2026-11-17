import 'package:flutter/widgets.dart';

/// Marks a subtree as shown in a full-height side panel (the desktop admin
/// program) instead of a bottom sheet, so a sheet built for the phone can
/// drop its drag handle and fill the panel.
class SidePanelScope extends InheritedWidget {
  const SidePanelScope({super.key, required super.child});

  /// Whether [context] is inside a side panel.
  static bool isIn(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SidePanelScope>() != null;

  @override
  bool updateShouldNotify(SidePanelScope oldWidget) => false;
}
