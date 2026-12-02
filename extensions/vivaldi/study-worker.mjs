import {
  destinationRule, isStudyRule, maxDestinations, observedHost, ruleIdBase, webOrigin,
  presetForOrigin, presetHosts, studyPermissions,
} from './study-policy.mjs';

const studyKey = 'siteStudy';
const expiryAlarm = 'siteStudyExpiry';
const studyDuration = 10 * 60 * 1000;
let study = null;
const ready = chrome.storage.session.get(studyKey).then(data => {
  study = data[studyKey] ?? null;
});
let pending = Promise.resolve();
let saveTimer;

function enqueue(work) {
  const task = pending.then(async () => {
    await ready;
    return work();
  });
  pending = task.catch(() => {});
  return task;
}

function persist() {
  clearTimeout(saveTimer);
  saveTimer = undefined;
  return study == null
    ? chrome.storage.session.remove(studyKey)
    : chrome.storage.session.set({ [studyKey]: study });
}

function collect(details) {
  void ready.then(() => {
    if (study == null || Date.now() >= study.expiresAt) return;
    const host = observedHost(study, details);
    if (host == null || study.destinations.some(entry => entry.host === host) ||
        study.destinations.length >= maxDestinations) return;
    study.destinations.push({ host, type: details.type });
    saveTimer ??= setTimeout(() => {
      void enqueue(persist).catch(() => {});
    }, 500);
  }).catch(() => {});
}

function listenForRequests() {
  try {
    const requests = chrome.webRequest?.onBeforeRequest;
    if (!requests) return false;
    if (!requests.hasListener(collect)) {
      requests.addListener(collect, { urls: studyPermissions.origins });
    }
    return true;
  } catch {
    return false;
  }
}

listenForRequests();
chrome.permissions.onAdded.addListener(listenForRequests);

async function finish() {
  const api = chrome.declarativeNetRequest;
  if (api && await chrome.permissions.contains({
    permissions: ['declarativeNetRequestWithHostAccess'],
  })) {
    const rules = await api.getSessionRules();
    const removeRuleIds = rules.filter(isStudyRule).map(rule => rule.id);
    if (removeRuleIds.length) await api.updateSessionRules({ removeRuleIds });
  }
  await chrome.alarms.clear(expiryAlarm);
  study = null;
  await persist();
}

function finishInBackground(predicate) {
  void enqueue(async () => {
    if (predicate()) await finish();
  }).catch(() => {});
}

chrome.alarms.onAlarm.addListener(alarm => {
  if (alarm.name === expiryAlarm) {
    finishInBackground(() => study == null || Date.now() >= study.expiresAt);
  }
});
chrome.tabs.onRemoved.addListener(tabId => {
  finishInBackground(() => study?.tabId === tabId);
});
chrome.tabs.onReplaced.addListener((_addedTabId, removedTabId) => {
  finishInBackground(() => study?.tabId === removedTabId);
});
chrome.tabs.onUpdated.addListener((tabId, change) => {
  if (change.url != null) {
    finishInBackground(() => study?.tabId === tabId &&
      webOrigin(change.url) !== study.origin);
  }
});
chrome.permissions.onRemoved.addListener(() => {
  finishInBackground(() => study != null);
});

function presetKey(origin) {
  return `siteStudyPreset:${origin}`;
}

async function loadPreset(origin) {
  if (!presetForOrigin(origin)) return [];
  const key = presetKey(origin);
  return presetHosts((await chrome.storage.local.get(key))[key]);
}

async function view(tabId, origin) {
  const preset = {
    name: presetForOrigin(origin)?.name,
    count: (await loadPreset(origin)).length,
  };
  if (study?.tabId !== tabId) return { study: null, preset };
  if (origin !== study.origin) {
    await finish();
    return { study: null, preset };
  }
  const rules = await chrome.declarativeNetRequest.getSessionRules();
  const blocked = new Set(rules.filter(isStudyRule).map(rule => rule.id));
  return {
    preset,
    study: {
      origin: study.origin,
      expiresAt: study.expiresAt,
      destinations: study.destinations.map((entry, index) => ({
        ...entry,
        blocked: blocked.has(ruleIdBase + index),
      })),
    },
  };
}

async function command(message) {
  if (study != null && Date.now() >= study.expiresAt) await finish();
  const { action, tabId } = message;
  if (!Number.isInteger(tabId) || tabId < 0) throw new Error('Вкладка недоступна.');
  const origin = webOrigin((await chrome.tabs.get(tabId)).url);
  if (origin == null || origin !== message.origin) {
    throw new Error('Текущий сайт изменился.');
  }

  if (['start', 'applyPreset', 'tryPreset'].includes(action)) {
    if (!await chrome.permissions.contains(studyPermissions) || !listenForRequests()) {
      throw new Error('Для наблюдения нужно разрешение на чтение запросов.');
    }
    const blockedHosts = action === 'tryPreset'
      ? presetForOrigin(origin)?.candidates ?? []
      : action === 'applyPreset' ? await loadPreset(origin) : [];
    if (action !== 'start' && !blockedHosts.length) throw new Error('Список пока пуст.');
    await finish();
    study = {
      tabId, origin, expiresAt: Date.now() + studyDuration,
      destinations: blockedHosts.map(host => ({
        host,
        type: action === 'tryPreset' ? 'адрес счётчика' : 'из сохранённого списка',
      })),
    };
    await chrome.alarms.create(expiryAlarm, { when: study.expiresAt });
    await persist();
    if (blockedHosts.length) {
      try {
        await chrome.declarativeNetRequest.updateSessionRules({
          addRules: blockedHosts.map((host, index) =>
            destinationRule(study, host, ruleIdBase + index)),
        });
      } catch (error) {
        await finish();
        throw error;
      }
    }
  } else if (action === 'stop' && study?.tabId === tabId) {
    await finish();
  } else if (action === 'clearPreset') {
    if (presetForOrigin(origin)) await chrome.storage.local.remove(presetKey(origin));
  } else if (action === 'savePreset') {
    if (!presetForOrigin(origin) || study?.tabId !== tabId || study.origin !== origin) {
      throw new Error('Сначала начните наблюдение для этой вкладки.');
    }
    const snapshot = await view(tabId, origin);
    const hosts = snapshot.study.destinations.filter(entry => entry.blocked).map(entry => entry.host);
    if (!hosts.length) throw new Error('Выберите адреса, которые хотите сохранить.');
    await chrome.storage.local.set({ [presetKey(origin)]: hosts });
  } else if (action === 'block' || action === 'unblock') {
    if (study?.tabId !== tabId) throw new Error('Сеанс уже завершён.');
    const index = study.destinations.findIndex(entry => entry.host === message.host);
    if (index < 0) throw new Error('Адрес отсутствует в наблюдении.');
    if (webOrigin((await chrome.tabs.get(tabId)).url) !== study.origin) {
      await finish();
      throw new Error('Текущий сайт изменился.');
    }
    const id = ruleIdBase + index;
    await chrome.declarativeNetRequest.updateSessionRules({
      removeRuleIds: [id],
      addRules: action === 'block' ? [destinationRule(study, message.host, id)] : [],
    });
  }
  return view(tabId, origin);
}

chrome.runtime.onMessage.addListener((message, sender, respond) => {
  if (sender.id !== chrome.runtime.id || message?.kind !== 'siteStudy') return false;
  if (![
    'view', 'start', 'stop', 'block', 'unblock', 'savePreset', 'applyPreset', 'clearPreset', 'tryPreset',
  ].includes(message.action)) return false;
  void enqueue(() => command(message)).then(respond, error => {
    respond({ error: error.message || 'Ошибка фильтра.' });
  });
  return true;
});

// Recreate an alarm if the browser did not persist it across worker startup.
void enqueue(async () => {
  if (study == null || Date.now() >= study.expiresAt ||
      !await chrome.permissions.contains(studyPermissions)) {
    await finish();
  } else {
    await chrome.alarms.create(expiryAlarm, { when: study.expiresAt });
  }
}).catch(() => {});
