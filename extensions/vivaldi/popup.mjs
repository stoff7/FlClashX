import { deletePageCookie, listPageCookies } from './cookies.mjs';
import { setupSiteStudy } from './study-popup.mjs';
import { setupDirectWindow } from './direct-popup.mjs';

const load = document.querySelector('#load');
const site = document.querySelector('#site');
const status = document.querySelector('#status');
const list = document.querySelector('#cookies');
const confirm = document.querySelector('#confirm');
const description = document.querySelector('#description');

const tunnelStatus = document.querySelector('#tunnel-status');
const refreshTunnel = document.querySelector('#refresh-tunnel');
const connectTunnel = document.querySelector('#connect-tunnel');
const disconnectTunnel = document.querySelector('#disconnect-tunnel');

async function controlTunnel(command) {
  refreshTunnel.disabled = true;
  connectTunnel.disabled = true;
  disconnectTunnel.disabled = true;
  tunnelStatus.textContent = 'Проверяю состояние…';
  try {
    const reply = await chrome.runtime.sendNativeMessage(
      'com.flclashx.browser', { command },
    );
    switch (reply?.state) {
      case 'connected':
        tunnelStatus.textContent = 'Подключён';
        disconnectTunnel.disabled = false;
        break;
      case 'disconnected':
        tunnelStatus.textContent = 'Отключён';
        connectTunnel.disabled = false;
        break;
      case 'busy':
        tunnelStatus.textContent = 'Клиент выполняет предыдущую команду.';
        break;
      default:
        tunnelStatus.textContent = {
          client_unavailable: 'Откройте FlClashX и включите связь с Vivaldi.',
          no_profile: 'Сначала выберите профиль в FlClashX.',
          operation_failed: 'Команда не выполнена. Проверьте FlClashX.',
        }[reply?.error] ?? 'Не удалось получить состояние FlClashX.';
        break;
    }
  } catch {
    tunnelStatus.textContent = 'Компонент Native Messaging недоступен.';
  } finally {
    refreshTunnel.disabled = false;
  }
}

refreshTunnel.addEventListener('click', () => controlTunnel('status'));
connectTunnel.addEventListener('click', () => controlTunnel('connect'));
disconnectTunnel.addEventListener('click', () => controlTunnel('disconnect'));
controlTunnel('status');

async function initialize() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  const url = tab?.url && new URL(tab.url);
  if (!url || tab.id == null || !['https:', 'http:'].includes(url.protocol)) {
    status.textContent = 'Откройте веб-сайт в текущей вкладке.';
    return;
  }
  site.textContent = url.hostname;
  setupSiteStudy(tab.id, url.origin);
  setupDirectWindow(url.origin);
  const route = document.querySelector('#route');
  const subdomains = document.querySelector('#subdomains');
  const openRoute = document.querySelector('#open-route');
  const labels = url.hostname.split('.');
  if (labels.length > 1 && /[a-z]/i.test(labels.at(-1)) &&
      labels.every(part => /^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/i.test(part))) {
    const updateRouteLink = () => {
      const query = new URLSearchParams({
        host: url.hostname,
        scope: subdomains.checked ? 'suffix' : 'exact',
      });
      openRoute.href = `flclashx-site://route?${query}`;
    };
    updateRouteLink();
    subdomains.addEventListener('change', updateRouteLink);
    route.disabled = false;
  } else {
    route.hidden = true;
  }
  url.username = '';
  url.password = '';
  url.search = '';
  url.hash = '';
  const origins = [`${url.protocol}//${url.hostname}/*`];

  async function refresh() {
    const { cookies, partitionReadable } =
      await listPageCookies(chrome.cookies, url.href, tab.id);
    list.replaceChildren(...cookies.map(cookie => {
      const row = document.createElement('li');
      const name = document.createElement('strong');
      name.textContent = cookie.name || '(без имени)';
      const scope = document.createElement('p');
      const expires = cookie.expirationDate == null
        ? 'До конца сеанса'
        : new Date(cookie.expirationDate * 1000).toLocaleString();
      scope.textContent = [
        `${cookie.domain}${cookie.path}`,
        cookie.hostOnly ? 'Точный хост' : 'Включая поддомены',
        expires,
        cookie.partitionKey ? 'С привязкой к сайту' : '',
        cookie.secure ? 'Secure' : '',
        cookie.httpOnly ? 'HttpOnly' : '',
      ].filter(Boolean).join(' · ');
      const remove = document.createElement('button');
      remove.type = 'button';
      remove.textContent = 'Удалить';
      remove.addEventListener('click', () => {
        description.textContent =
          `Удалить cookie «${name.textContent}» для ${cookie.domain}${cookie.path}?`;
        confirm.returnValue = 'cancel';
        confirm.addEventListener('close', async () => {
          if (confirm.returnValue !== 'delete') return;
          load.disabled = true;
          list.inert = true;
          try {
            const deleted = await deletePageCookie(chrome.cookies, url.href, cookie);
            await refresh();
            if (!deleted) status.textContent =
              'Cookie уже изменился или совпадает по имени с другой записью.';
          } catch {
            status.textContent = 'Не удалось удалить cookie.';
          } finally {
            load.disabled = false;
            list.inert = false;
          }
        }, { once: true });
        confirm.showModal();
      });
      row.append(name, scope, remove);
      return row;
    }));
    status.textContent = [
      cookies.length ? `Найдено: ${cookies.length}` : 'Cookies для этой страницы не найдены.',
      partitionReadable ? '' : 'Cookies с привязкой к сайту недоступны в этой версии браузера.',
    ].filter(Boolean).join(' ');
  }

  load.addEventListener('click', async () => {
    load.disabled = true;
    list.replaceChildren();
    try {
      if (!await chrome.permissions.request({ origins })) {
        status.textContent = 'Разрешение для сайта не выдано.';
        return;
      }
      await refresh();
    } catch {
      status.textContent = 'Не удалось прочитать cookies для этой страницы.';
    } finally {
      load.disabled = false;
    }
  });
  load.disabled = false;
}

initialize().catch(() => {
  status.textContent = 'Данные текущей вкладки недоступны.';
});
