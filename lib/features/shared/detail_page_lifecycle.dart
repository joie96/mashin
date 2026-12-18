import 'package:flutter/material.dart';

final detailPageRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// Keep the current-route dependency off the page's expensive media sections.
/// The page owns its initial load and any requests while covered.
class RefreshOnRouteReturn extends StatefulWidget {
  const RefreshOnRouteReturn({
    super.key,
    required this.onReturn,
    required this.child,
  });

  final VoidCallback onReturn;
  final Widget child;

  @override
  State<RefreshOnRouteReturn> createState() => _RefreshOnRouteReturnState();
}

class _RefreshOnRouteReturnState extends State<RefreshOnRouteReturn> {
  bool _isCurrent = true;

  // A refresh may notify descendants, so wait for the return frame to finish.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (isCurrent && !_isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isCurrent) widget.onReturn();
      });
    }
    _isCurrent = isCurrent;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Keeps read ownership aligned with the visible route, not widget disposal.
mixin DetailPageLifecycle<Page extends StatefulWidget> on State<Page>
    implements RouteAware {
  ModalRoute<dynamic>? _detailRoute;

  void onDetailPageVisibilityChanged(bool isVisible);

  // Route subscription follows navigator changes and is released with the widget.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _detailRoute)) return;
    detailPageRouteObserver.unsubscribe(this);
    _detailRoute = route;
    if (route != null) detailPageRouteObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    detailPageRouteObserver.unsubscribe(this);
    super.dispose();
  }

  // Covered routes remain mounted, but no longer own active detail requests.
  @override
  void didPush() =>
      onDetailPageVisibilityChanged(_detailRoute?.isCurrent ?? true);

  @override
  void didPushNext() => onDetailPageVisibilityChanged(false);

  @override
  void didPopNext() => onDetailPageVisibilityChanged(true);

  @override
  void didPop() => onDetailPageVisibilityChanged(false);
}
