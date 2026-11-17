import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/side_panel_scope.dart';

/// Width of the side panel the desktop opens instead of a phone bottom sheet
/// or a full-screen page.
const double kDesktopPanelWidth = 600;

/// Opens [child] in a full-height panel that slides in from the end edge of
/// the window, over a dimmed page — the desktop way to show a record's
/// details or a form, instead of the phone's bottom sheet.
///
/// The panel has its own navigator, so anything the content opens (another
/// sheet, a pushed page) stays inside the panel, and its own Sizer frame,
/// so phone widgets measure themselves against the panel. When the content
/// closes itself (Navigator.pop after saving, or its own back button) the
/// panel closes with it. Esc and a click outside close it too.
///
/// [title] adds a slim header with a close button; leave it null for
/// content that has its own app bar (a phone page).
Future<void> showDesktopPanel(
  BuildContext context, {
  required Widget child,
  String? title,
  double width = kDesktopPanelWidth,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: L.t('Close', 'إغلاق'),
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, _, _) => _DesktopPanel(
      width: width,
      title: title,
      onClosed: () {
        if (Navigator.of(dialogContext).canPop()) {
          Navigator.of(dialogContext).pop();
        }
      },
      child: child,
    ),
    transitionBuilder: (context, animation, _, child) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: Offset(rtl ? -1 : 1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
  );
}

class _DesktopPanel extends StatefulWidget {
  const _DesktopPanel({
    required this.width,
    required this.title,
    required this.onClosed,
    required this.child,
  });

  final double width;
  final String? title;
  final VoidCallback onClosed;
  final Widget child;

  @override
  State<_DesktopPanel> createState() => _DesktopPanelState();
}

class _DesktopPanelState extends State<_DesktopPanel> {
  bool _closed = false;

  @override
  void dispose() {
    // Closed from outside (Esc, a click beside the panel): nothing to do.
    _closed = true;
    super.dispose();
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    widget.onClosed();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final width = mq.size.width * 0.92 < widget.width
        ? mq.size.width * 0.92
        : widget.width;
    final height = mq.size.height;
    final title = widget.title;

    // The panel's first route is an empty host; the content is pushed on
    // top of it so a phone page shows its back arrow, and so popping the
    // content (its back arrow, or Navigator.pop after a save) closes the
    // whole panel.
    Route<void> contentRoute() {
      final route = PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => title == null
            ? widget.child
            : _SheetPage(title: title, child: widget.child),
      );
      route.popped.then((_) => _close());
      return route;
    }

    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SizedBox(
        width: width,
        height: height,
        child: Material(
          color: Colors.white,
          elevation: 24,
          shadowColor: Colors.black54,
          clipBehavior: Clip.antiAlias,
          borderRadius: const BorderRadiusDirectional.horizontal(
            start: Radius.circular(20),
          ).resolve(Directionality.of(context)),
          child: MediaQuery(
            data: mq.copyWith(
              size: Size(width, height),
              padding: EdgeInsets.zero,
              viewPadding: EdgeInsets.zero,
            ),
            child: SidePanelScope(
              child: ScaffoldMessenger(
                child: Scaffold(
                  backgroundColor: Colors.white,
                  body: Sizer(
                    builder: (_, _, _) => Navigator(
                      onGenerateInitialRoutes: (_, _) => [
                        PageRouteBuilder<void>(
                          transitionDuration: Duration.zero,
                          pageBuilder: (_, _, _) =>
                              const ColoredBox(color: Colors.white),
                        ),
                        contentRoute(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A phone sheet shown as a panel page: a header with the title and a close
/// button, then the sheet at the top of the panel.
class _SheetPage extends StatelessWidget {
  const _SheetPage({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 12, 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Hp.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: L.t('Close (Esc)', 'إغلاق (Esc)'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Hp.ink),
                ),
              ],
            ),
          ),
          // Full width, and as tall as the sheet wants up to the panel's
          // height: a sheet that fills itself (player details) gets it all,
          // a short form sits at the top.
          Expanded(
            child: Column(
              children: [
                Flexible(
                  child: SizedBox(width: double.infinity, child: child),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
