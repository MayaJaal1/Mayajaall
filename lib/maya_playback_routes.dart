import 'package:flutter/material.dart';

final _openLinks = Expando<Set<String>>();

void mayaOpenLinkOnce(NavigatorState navigator, String target, WidgetBuilder builder) {
  final active = _openLinks[navigator] ??= <String>{};
  if (!active.add(target)) return;
  try {
    navigator.push<void>(MaterialPageRoute<void>(builder: builder))
        .whenComplete(() { active.remove(target); });
  } catch (_) {
    active.remove(target);
    rethrow;
  }
}

final mayaMediaRoutes = RouteObserver<PageRoute<dynamic>>();

mixin MayaPauseWhenCovered<T extends StatefulWidget> on State<T> implements RouteAware {
  PageRoute<dynamic>? _page;
  bool covered = false;
  bool get mediaPageActive => _page?.isActive == true;
  void pauseMedia();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _page) {
      mayaMediaRoutes.unsubscribe(this);
      _page = route;
      mayaMediaRoutes.subscribe(this, route);
    }
  }
  @override
  void didPush() {}
  @override
  void didPopNext() {} // Returning requires an explicit Play.
  @override
  void didPushNext() { covered = true; pauseMedia(); }
  @override
  void didPop() { covered = true; pauseMedia(); }
  @override
  void dispose() {
    mayaMediaRoutes.unsubscribe(this);
    super.dispose();
  }
}

/// Only mounted while the player is fullscreen. The normal player page
/// handles the next Back after the parent switches layouts.
class MayaFullscreenBack extends StatelessWidget {
  const MayaFullscreenBack({super.key, required this.exit, required this.child});
  final VoidCallback exit;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) exit();
    },
    child: child,
  );
}

enum MayaTabBack { drawer, nested, home, leave }

MayaTabBack mayaTabBack(int tab, {required bool drawer, required bool nested}) {
  if (drawer) return MayaTabBack.drawer;
  if ((tab == 1 || tab == 2) && nested) return MayaTabBack.nested;
  return tab == 0 ? MayaTabBack.leave : MayaTabBack.home;
}

// Attach a real surface while the decoder is still reporting a zero size.
Size mayaPlaybackFrame(Size? size) =>
    size != null && size.width.isFinite && size.height.isFinite &&
    size.width > 0 && size.height > 0 ? size : const Size(1280,720);

double mayaInlinePlaybackHeight(Size window) {
  final limit = window.height * .40;
  return (window.width * 9 / 16).clamp(limit < 180 ? limit : 180.0, limit).toDouble();
}
