import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:zachranobed/common/presentation/utils/build_context_extensions.dart';
import 'package:zachranobed/common/presentation/widget/button/ui_icon_button.dart';

/// A modal panel that slides in from the right edge of the screen.
///
/// It is the web counterpart of a modal bottom sheet. The panel has a title
/// and a close button in the header. The content fills the rest of the height.
/// Tapping the dimmed background or the close button dismisses the panel
/// with a null result.
///
/// The panel lives on the root navigator, so it covers the whole window.
/// It closes itself when the route that opened it stops being active,
/// for example after the browser back button.
class UiSideSheet extends StatelessWidget {
  /// The width of the panel.
  static const double width = 466.0;

  /// The title shown in the header.
  final String title;

  /// The content below the header. It gets bounded height, so it must
  /// handle its own scrolling.
  ///
  /// The content spans the full width of the panel, so a scrollbar sits
  /// at the panel edge. The content applies its own horizontal padding.
  final Widget child;

  /// Creates a [UiSideSheet].
  const UiSideSheet({
    super.key,
    required this.title,
    required this.child,
  });

  /// Shows a side sheet with [title] and the content built by [builder].
  ///
  /// Returns the value passed to `context.pop` from inside the content,
  /// or null when the sheet is dismissed.
  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
  }) {
    final openerRouteData = context.findAncestorWidgetOfExactType<RouteDataScope>()?.routeData;
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: const Color(0x40000000),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (context, _, _) => _CloseWhenOpenerInactive(
        openerRouteData: openerRouteData,
        child: UiSideSheet(
          title: title,
          child: Builder(builder: builder),
        ),
      ),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween(begin: const Offset(1.0, 0.0), end: Offset.zero).animate(curved),
          child: child,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width;
    return Align(
      alignment: Alignment.centerRight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.uiColors.surfaceWhite,
          boxShadow: const [
            BoxShadow(
              color: Color(0x26000000),
              offset: Offset(-8.0, 0.0),
              blurRadius: 4.0,
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SizedBox(
            width: width < maxWidth ? width : maxWidth,
            height: double.infinity,
            child: SafeArea(
              left: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 40.0, bottom: 24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 24.0,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24.0),
                      child: Row(
                        spacing: 10.0,
                        children: [
                          Expanded(
                            child: Text(title, style: context.textStyles.titleLarge),
                          ),
                          UiIconButton.gradient(
                            icon: Icons.close,
                            onPressed: () => context.pop(),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Removes the side sheet route when [openerRouteData] stops being active.
///
/// The side sheet is a pageless route on the root navigator. A nested router
/// can replace the page that opened it without touching the root navigator,
/// so the sheet would otherwise stay visible over a different screen.
class _CloseWhenOpenerInactive extends StatefulWidget {
  final RouteData? openerRouteData;
  final Widget child;

  const _CloseWhenOpenerInactive({
    required this.openerRouteData,
    required this.child,
  });

  @override
  State<_CloseWhenOpenerInactive> createState() => _CloseWhenOpenerInactiveState();
}

class _CloseWhenOpenerInactiveState extends State<_CloseWhenOpenerInactive> {
  // Notifies whenever the visible URL segments change. Those segments decide
  // whether a route is active.
  Listenable? _history;

  @override
  void initState() {
    super.initState();
    _history = widget.openerRouteData?.router.navigationHistory;
    _history?.addListener(_onRoutingChanged);
  }

  @override
  void dispose() {
    _history?.removeListener(_onRoutingChanged);
    super.dispose();
  }

  void _onRoutingChanged() {
    final opener = widget.openerRouteData;
    if (opener == null || opener.router.isRouteDataActive(opener)) {
      return;
    }
    // Remove the route after the current navigation update has finished.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) {
        Navigator.of(context).removeRoute(route);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
