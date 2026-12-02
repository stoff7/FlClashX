// The popup receives only fields needed to identify and display a cookie.
export function cookieMetadata(cookie) {
  const {
    name, domain, path, storeId, partitionKey, hostOnly, secure, httpOnly,
    sameSite, expirationDate,
  } = cookie;
  return {
    name, domain, path, storeId, partitionKey, hostOnly, secure, httpOnly,
    sameSite, expirationDate,
  };
}

function matchesCookie(a, b) {
  return a != null &&
    a.name === b.name &&
    a.domain === b.domain &&
    a.hostOnly === b.hostOnly &&
    a.path === b.path &&
    a.storeId === b.storeId &&
    a.partitionKey?.topLevelSite === b.partitionKey?.topLevelSite &&
    a.partitionKey?.hasCrossSiteAncestor === b.partitionKey?.hasCrossSiteAncestor;
}

export async function listPageCookies(api, url, tabId) {
  const stores = await api.getAllCookieStores();
  const store = stores.find(item => item.tabIds.includes(tabId));
  if (!store) throw new Error('Хранилище вкладки недоступно.');
  const filter = { url, storeId: store.id };
  const ordinary = await api.getAll(filter);

  if (typeof api.getPartitionKey !== 'function') {
    return { cookies: ordinary.map(cookieMetadata), partitionReadable: false };
  }

  try {
    const { partitionKey } = await api.getPartitionKey({ tabId, frameId: 0 });
    if (!partitionKey) {
      return { cookies: ordinary.map(cookieMetadata), partitionReadable: false };
    }
    const partitioned = await api.getAll({ ...filter, partitionKey });
    return {
      cookies: [...ordinary, ...partitioned].map(cookieMetadata),
      partitionReadable: true,
    };
  } catch {
    return { cookies: ordinary.map(cookieMetadata), partitionReadable: false };
  }
}

export async function deletePageCookie(api, pageUrl, cookie) {
  // A shorter path can disambiguate a cookie from a longer-path namesake.
  const scopedUrl = new URL(pageUrl);
  scopedUrl.pathname = cookie.path;
  const details = {
    url: scopedUrl.href,
    name: cookie.name,
    storeId: cookie.storeId,
    ...(cookie.partitionKey && { partitionKey: cookie.partitionKey }),
  };

  // remove() addresses a cookie by URL and name, so verify which exact
  // domain/path/store/partition the browser resolves before deleting it.
  if (!matchesCookie(await api.get(details), cookie)) return false;
  return (await api.remove(details)) != null;
}
