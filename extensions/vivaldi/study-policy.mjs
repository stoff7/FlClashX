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
