import 'package:flutter/material.dart';
import 'operations_workspace.dart';

/// Workspace pages use the persistent menu. Only separate routes need Back.
class WorkspaceAppBar extends StatelessWidget implements PreferredSizeWidget {
  WorkspaceAppBar({
    super.key,
    required BuildContext context,
    Widget? leading,
    bool automaticallyImplyLeading = true,
    Widget? title,
    List<Widget>? actions,
    Color? backgroundColor,
    Color? foregroundColor,
    double? elevation,
    double? scrolledUnderElevation,
    Color? surfaceTintColor,
    bool? centerTitle,
    double? titleSpacing,
    double? toolbarHeight,
    PreferredSizeWidget? bottom,
  }) : _bar = AppBar(
          leading: _hasBackDestination(context) ? leading : null,
          automaticallyImplyLeading:
              _hasBackDestination(context) && automaticallyImplyLeading,
          title: title,
          actions: actions,
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          elevation: elevation,
          scrolledUnderElevation: scrolledUnderElevation,
          surfaceTintColor: surfaceTintColor,
          centerTitle: centerTitle,
          titleSpacing: titleSpacing,
          toolbarHeight: toolbarHeight,
          bottom: bottom,
        );

  final AppBar _bar;
  @override
  Size get preferredSize => _bar.preferredSize;
  @override
  Widget build(BuildContext context) => _bar;

  static bool _hasBackDestination(BuildContext context) =>
      !OperationsWorkspace.isMainPage(context) &&
      Navigator.of(context).canPop();
}
