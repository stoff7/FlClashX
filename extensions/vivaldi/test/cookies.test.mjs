import assert from 'node:assert/strict';
import test from 'node:test';
import { deletePageCookie, listPageCookies } from '../cookies.mjs';

const pageUrl = 'https://mail.example.test/inbox/thread';
const cookie = {
  name: 'session',
  domain: 'mail.example.test',
  hostOnly: true,
  path: '/inbox',
  storeId: 'private',
  value: 'sample',
};
const partitionKey = {
  topLevelSite: 'https://example.test',
  hasCrossSiteAncestor: false,
};

test('reads the active tab store and keeps partitioned cookies separate', async () => {
  const api = {
    getAllCookieStores: async () => [
      { id: 'default', tabIds: [1] },
      { id: 'private', tabIds: [2] },
    ],
    getPartitionKey: async frame => {
      assert.deepEqual(frame, { tabId: 2, frameId: 0 });
      return { partitionKey };
    },
    getAll: async filter => {
      assert.equal(filter.storeId, 'private');
      assert.equal(filter.url, pageUrl);
      return filter.partitionKey ? [{ ...cookie, partitionKey }] : [cookie];
    },
  };
  const result = await listPageCookies(api, pageUrl, 2);
  assert.equal(result.partitionReadable, true);
  assert.equal(result.cookies.length, 2);
  assert.deepEqual(result.cookies[1].partitionKey, partitionKey);
  assert.ok(result.cookies.every(item => !Object.hasOwn(item, 'value')));
});

test('older browser lists ordinary cookies and reports unavailable partitions', async () => {
  const result = await listPageCookies({
    getAllCookieStores: async () => [{ id: 'private', tabIds: [2] }],
    getAll: async () => [cookie],
  }, pageUrl, 2);
  assert.equal(result.partitionReadable, false);
  assert.equal(result.cookies.length, 1);
});

test('refuses deletion when the browser resolves a namesake on a parent domain', async () => {
  const result = await deletePageCookie({
    get: async () => ({ ...cookie, domain: '.example.test', hostOnly: false }),
    remove: async () => assert.fail('Unexpected deletion'),
  }, pageUrl, cookie);
  assert.equal(result, false);
});

test('deletes only the selected record from the requested cookie partition', async () => {
  const selected = { ...cookie, partitionKey };
  const result = await deletePageCookie({
    get: async () => selected,
    remove: async details => {
      assert.deepEqual(details, {
        url: 'https://mail.example.test/inbox',
        name: 'session',
        storeId: 'private',
        partitionKey,
      });
      return details;
    },
  }, pageUrl, selected);
  assert.equal(result, true);
});
