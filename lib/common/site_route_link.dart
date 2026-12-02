/// A browser can request the group picker, but cannot select a group or save.
typedef SiteRouteRequest = ({String host, bool includeSubdomains});

SiteRouteRequest? parseSiteRouteLink(Uri uri) {
  if (uri.scheme != 'flclashx-site' ||
      uri.authority != 'route' ||
      uri.path.isNotEmpty ||
      uri.hasFragment) {
    return null;
  }

  final params = uri.queryParametersAll;
  if (params.length != 2 ||
      params['host']?.length != 1 ||
      params['scope']?.length != 1) {
    return null;
  }
  final host = params['host']!.single.toLowerCase();
  final scope = params['scope']!.single;
  if (scope != 'exact' && scope != 'suffix') return null;

  final labels = host.split('.');
  final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
  if (host.length > 253 ||
      host.contains(RegExp(r'[^a-z0-9.-]')) ||
      labels.length < 2 ||
      !RegExp(r'[a-z]').hasMatch(labels.last) ||
      labels.any((part) => !label.hasMatch(part))) {
    return null;
  }

  return (host: host, includeSubdomains: scope == 'suffix');
}
