import 'dart:async';

import 'package:app_links/app_links.dart';

import 'print.dart';
import 'site_route_link.dart';

typedef InstallConfigCallBack = void Function(String url);

class LinkManager {

  factory LinkManager() {
    _instance ??= LinkManager._internal();
    return _instance!;
  }

  LinkManager._internal() {
    _appLinks = AppLinks();
  }
  static LinkManager? _instance;
  late AppLinks _appLinks;
  StreamSubscription? subscription;

  Future<void> initAppLinksListen(
    InstallConfigCallBack installConfigCallBack, {
    required void Function(SiteRouteRequest) onSiteRoute,
  }) async {
    commonPrint.log("initAppLinksListen");
    destroy();
    subscription = _appLinks.uriLinkStream.listen(
      (uri) {
        if (uri.scheme == 'flclashx-site') {
          final request = parseSiteRouteLink(uri);
          if (request != null) onSiteRoute(request);
          return;
        }
        if (uri.host == 'install-config') {
          final parameters = uri.queryParameters;
          final url = parameters['url'];
          if (url != null) {
            installConfigCallBack(url);
          }
        }
      },
    );
  }

  void destroy() {
    if (subscription != null) {
      subscription?.cancel();
      subscription = null;
    }
  }
}

final linkManager = LinkManager();
