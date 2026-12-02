import { maxDestinations, studyPermissions } from './study-policy.mjs';

export function setupSiteStudy(tabId, origin) {
  const section = document.querySelector('#study');
  const start = section.querySelector('#study-start');
  const refresh = section.querySelector('#study-refresh');
  const stop = section.querySelector('#study-stop');
  const presetBox = section.querySelector('#study-preset');
  const presetStatus = section.querySelector('#study-preset-status');
  const save = section.querySelector('#study-save');
  const apply = section.querySelector('#study-apply');
  const clear = section.querySelector('#study-clear');
  const tryPreset = section.querySelector('#study-try');
  const buttons = [start, refresh, stop, save, apply, clear, tryPreset];
  const status = section.querySelector('#study-status');
  const hosts = section.querySelector('#study-hosts');
  let busy = false;
  let expiryTimer;

  async function send(action, host) {
    if (busy) return;
    busy = true;
    for (const button of buttons) button.disabled = true;
    hosts.inert = true;
    try {
      if (['start', 'applyPreset', 'tryPreset'].includes(action) &&
          !await chrome.permissions.request(studyPermissions)) {
        status.textContent = 'Для наблюдения нужен доступ к адресам, которые запрашивает сайт.';
        return;
      }
      const reply = await chrome.runtime.sendMessage({
        kind: 'siteStudy', action, tabId, origin, host,
      });
      if (reply?.error) {
        status.textContent = reply.error;
        return;
      }
      clearTimeout(expiryTimer);
      render(reply.study, reply.preset);
    } catch {
      status.textContent = 'Не удалось обновить состояние фильтра.';
    } finally {
      busy = false;
      for (const button of buttons) button.disabled = false;
      hosts.inert = false;
    }
  }

  function render(study, preset) {
    start.hidden = study != null;
    refresh.hidden = stop.hidden = study == null;
    presetBox.hidden = !preset.name;
    if (preset.name) {
      presetStatus.textContent = preset.count
        ? `${preset.name}. Сохранено адресов: ${preset.count}.`
        : `${preset.name}. Проверьте отправку письма или воспроизведение видео после блокировки.`;
      tryPreset.hidden = study != null;
      save.hidden = !study?.destinations.some(entry => entry.blocked);
      apply.hidden = study != null || preset.count === 0;
      clear.hidden = study != null || preset.count === 0;
    }
    if (study == null) {
      hosts.replaceChildren();
      status.textContent = 'Наблюдение выключено.';
      return;
    }
    const { destinations, expiresAt } = study;
    const endTime = new Date(expiresAt).toLocaleTimeString([], {
      hour: '2-digit', minute: '2-digit',
    });
    status.textContent = destinations.length === 0
      ? 'Выполните действие на сайте и обновите список.'
      : `До ${endTime}. Адресов: ${destinations.length} из ${maxDestinations}.`;
    hosts.replaceChildren(...destinations.map(({ host, type, blocked }) => {
      const row = document.createElement('li');
      const name = document.createElement('strong');
      name.textContent = host;
      const details = document.createElement('p');
      details.textContent = blocked ? `${type} · заблокирован` : type;
      const toggle = document.createElement('button');
      toggle.type = 'button';
      toggle.textContent = blocked ? 'Разблокировать' : 'Заблокировать';
      toggle.setAttribute('aria-label', `${toggle.textContent} ${host}`);
      toggle.addEventListener('click', () => send(blocked ? 'unblock' : 'block', host));
      row.append(name, details, toggle);
      return row;
    }));
    expiryTimer = setTimeout(() => send('view'), Math.max(0, expiresAt - Date.now()));
  }

  start.addEventListener('click', () => send('start'));
  refresh.addEventListener('click', () => send('view'));
  stop.addEventListener('click', () => send('stop'));
  save.addEventListener('click', () => send('savePreset'));
  apply.addEventListener('click', () => send('applyPreset'));
  clear.addEventListener('click', () => send('clearPreset'));
  tryPreset.addEventListener('click', () => send('tryPreset'));
  section.hidden = false;
  void send('view');
}
