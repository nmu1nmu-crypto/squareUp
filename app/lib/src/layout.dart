import 'package:material_ui/material_ui.dart';

/// Screen-size rules shared by the app.
///
/// The iPhone Duo has a 466 x 678 point cover screen and a 626 x 890 point
/// inner screen (890 x 626 on its side). Most layouts just stretch, but
/// from [wideWidth] up the app shows a side bar instead of the bottom tab
/// bar, and the Groups tab shows the list next to the open group.
abstract final class Layout {
  /// Width from which the two-pane layout is used (Material's "expanded").
  static const wideWidth = 840.0;

  /// Width of the group list in the two-pane layout.
  static const listPaneWidth = 360.0;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideWidth;
}

/// Says whether pages below it sit in the right-hand pane, next to the
/// group list. A group page has no Back button there, as the list is
/// already on screen.
class SplitPane extends InheritedWidget {
  const SplitPane({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SplitPane>()?.active ?? false;

  @override
  bool updateShouldNotify(SplitPane oldWidget) => active != oldWidget.active;
}

/// The group open in the right-hand pane, so the list can highlight it.
class OpenGroup extends InheritedWidget {
  const OpenGroup({super.key, required this.id, required super.child});

  final String? id;

  static String? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OpenGroup>()?.id;

  @override
  bool updateShouldNotify(OpenGroup oldWidget) => id != oldWidget.id;
}
