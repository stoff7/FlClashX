export const ruleIdBase = 10000;
export const maxDestinations = 100;
export const studyPermissions = {
  permissions: ['webRequest', 'declarativeNetRequestWithHostAccess'],
  origins: ['http://*/*', 'https://*/*'],
};

export function webOrigin(value) {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' || url.protocol === 'http:'
      ? url.origin
      : null;
  } catch {
    return null;
  }
}

export function observedHost(study, details) {
  if (study == null || details.tabId !== study.tabId ||
      details.type === 'main_frame' || webOrigin(details.initiator) !== study.origin) {
    return null;
  }
  const origin = webOrigin(details.url);
  return origin == null ? null : new URL(origin).hostname;
}

export function destinationRule(study, host, id) {
  const escapedHost = host.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return {
    id,
    action: { type: 'block' },
    condition: {
      tabIds: [study.tabId],
      initiatorDomains: [new URL(study.origin).hostname],
      regexFilter: `^https?://${escapedHost}(:[0-9]+)?/`,
      excludedResourceTypes: ['main_frame'],
    },
  };
}

export function isStudyRule(rule) {
  return rule.id >= ruleIdBase && rule.id < ruleIdBase + maxDestinations;
}

export function presetForOrigin(origin) {
  if (typeof origin !== 'string' || webOrigin(origin) !== origin) return null;
  const { hostname } = new URL(origin);
  if (['mail.yandex.ru', 'mail.yandex.com', 'mail.ya.ru'].includes(hostname)) {
    return { name: 'Яндекс Почта', candidates: ['mc.yandex.ru', 'mc.yandex.com'] };
  }
  if (['vkvideo.ru', 'www.vkvideo.ru'].includes(hostname)) {
    return { name: 'VK Видео', candidates: ['top-fwz1.mail.ru', 'mytopf.com'] };
  }
  return null;
}

export function presetHosts(value) {
  if (!Array.isArray(value)) return [];
  return [...new Set(value.filter(host => {
    if (typeof host !== 'string' || host.length === 0 || host.length > 255) return false;
    try {
      return new URL(`https://${host}/`).hostname === host;
    } catch {
      return false;
    }
  }))].slice(0, maxDestinations);
}
