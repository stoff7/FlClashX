import assert from 'node:assert/strict';
import test from 'node:test';
import {
  destinationRule, isStudyRule, maxDestinations, observedHost, presetForOrigin,
  presetHosts, ruleIdBase,
} from '../study-policy.mjs';

const study = { tabId: 7, origin: 'https://example.ru' };
const request = {
  tabId: 7,
  initiator: 'https://example.ru',
  url: 'https://tracker.example:8080/path?token=sample',
  type: 'xmlhttprequest',
};

test('reports only hosts requested by the selected tab and origin', () => {
  assert.equal(observedHost(study, request), 'tracker.example');
  for (const change of [
    { tabId: 8 },
    { initiator: 'https://other.example.ru' },
    { initiator: 'https://example.ru:8080' },
    { type: 'main_frame' },
    { url: 'data:text/plain,sample' },
  ]) {
    assert.equal(observedHost(study, { ...request, ...change }), null);
  }
});

test('limits blocking to a tab, initiating domain and exact destination', () => {
  const { condition } = destinationRule(study, 'tracker.example', ruleIdBase);
  assert.deepEqual(condition.tabIds, [7]);
  assert.deepEqual(condition.initiatorDomains, ['example.ru']);
  assert.deepEqual(condition.excludedResourceTypes, ['main_frame']);
  const pattern = new RegExp(condition.regexFilter);
  assert.match(request.url, pattern);
  assert.doesNotMatch('https://tracker.example.com/path', pattern);
  assert.doesNotMatch('https://cdn.tracker.example/path', pattern);
  assert.doesNotMatch('https://tracker-example/path', pattern);
});

test('escapes IP literals and reserves only study rule IDs', () => {
  for (const host of ['192.0.2.1', '[2001:db8::1]']) {
    const rule = destinationRule(study, host, ruleIdBase);
    assert.match(`https://${host}/path`, new RegExp(rule.condition.regexFilter));
    assert.equal(isStudyRule(rule), true);
  }
  assert.equal(isStudyRule({ id: ruleIdBase - 1 }), false);
  assert.equal(isStudyRule({ id: ruleIdBase + maxDestinations }), false);
});

test('limits reusable filters to the supported mail and video sites', () => {
  assert.deepEqual(presetForOrigin('https://mail.yandex.ru').candidates,
    ['mc.yandex.ru', 'mc.yandex.com']);
  assert.deepEqual(presetForOrigin('https://vkvideo.ru').candidates,
    ['top-fwz1.mail.ru', 'mytopf.com']);
  assert.equal(presetForOrigin('https://vkvideo.ru.example'), null);
  assert.equal(presetForOrigin('https://mail.yandex.ru/inbox'), null);
  assert.equal(presetForOrigin(null), null);
});

test('accepts only canonical hosts and deduplicates saved filters', () => {
  assert.deepEqual(presetHosts([
    'tracker.example', 'tracker.example', '[2001:db8::1]', '192.0.2.1',
    'tracker.example:8080', 'tracker.example/path', 'tracker.example?secret=demo',
    'user@tracker.example', null,
  ]), ['tracker.example', '[2001:db8::1]', '192.0.2.1']);
});
