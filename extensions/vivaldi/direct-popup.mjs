export function setupDirectWindow(origin) {
  const section = document.querySelector('#direct');
  const prepare = section.querySelector('#direct-prepare');
  const open = section.querySelector('#direct-open');
  const stop = section.querySelector('#direct-stop');
  const credentials = section.querySelector('#direct-credentials');
  const password = section.querySelector('#direct-password');
  const copy = section.querySelector('#direct-copy');
  const status = section.querySelector('#direct-status');

  async function send(command) {
    for (const button of [prepare, open, stop]) button.disabled = true;
    status.textContent = '';
    try {
      const request = command === 'direct_open' ? { command, origin } : { command };
      const reply = await chrome.runtime.sendNativeMessage('com.flclashx.browser', request);
      if (reply?.state === 'direct_ready' && reply.username === 'flclashx' &&
          /^[0-9a-f]{48}$/.test(reply.password)) {
        password.value = reply.password;
        credentials.hidden = false;
        if (command === 'direct_prepare') password.select();
      } else if (reply?.state === 'direct_stopped') {
        password.value = '';
        credentials.hidden = true;
        status.textContent = 'Режим DIRECT завершён.';
      } else {
        status.textContent = {
          client_unavailable: 'Откройте FlClashX и включите связь с Vivaldi.',
          tunnel_required: 'Сначала подключитесь в FlClashX.',
          vivaldi_missing: 'FlClashX не нашёл Vivaldi в стандартной папке установки.',
        }[reply?.error] ?? 'Не удалось выполнить команду DIRECT.';
      }
    } catch {
      status.textContent = 'Компонент Native Messaging недоступен.';
    } finally {
      for (const button of [prepare, open, stop]) button.disabled = false;
    }
  }

  prepare.addEventListener('click', () => send('direct_prepare'));
  open.addEventListener('click', () => send('direct_open'));
  stop.addEventListener('click', () => send('direct_stop'));
  copy.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(password.value);
      status.textContent = 'Пароль одного сеанса скопирован.';
    } catch {
      password.select();
      status.textContent = 'Скопируйте выделенный пароль вручную.';
    }
  });
  password.addEventListener('focus', () => password.select());
  section.hidden = false;
}
