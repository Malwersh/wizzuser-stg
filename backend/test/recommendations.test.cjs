const test = require('node:test');
const assert = require('node:assert/strict');
const { RuleRanker, rankStore } = require('../src/functions/get-business-products/recommendations');

const now = Date.UTC(2026, 11, 29);
const catalogProduct = (productId, price, changes) => ({
  productId, price, businessId: 'branch', is_available: true, ...changes,
});
const policy = { enabled: true, branches: ['branch'], sections: ['value', 'new'], maxValueIqd: 6000, version: 7 };
const firstAvailable = new Map([['a', '2026-12-28T00:00:00Z'], ['d', '2026-12-26T00:00:00Z']]);
const products = [
  catalogProduct('b', 3000), catalogProduct('a', 3000), catalogProduct('c', 5000),
  catalogProduct('d', 6500), catalogProduct('foreign', 100, { businessId: 'other' }),
  catalogProduct('missing', 100, { is_available: false }),
];

test('store recommendations are absent for disabled or out-of-scope policy', () => {
  assert.equal(rankStore({ branchId: 'other', policy }), null);
  assert.equal(rankStore({ branchId: 'branch', policy: {...policy, enabled:false} }), null);
});

test('ranking filters to current available branch menu and sends only stable item references', () => {
  const feed = rankStore({ branchId: 'branch', products, policy, firstAvailable, now });
  assert.equal(feed.policyVersion, 7);
  assert.deepEqual(feed.sections.map(section => section.sectionId), ['value']);
  assert.deepEqual(feed.sections[0].previewIds, ['a','b','c']);
  assert.deepEqual(feed.sections[0].items[0], {productId:'a', rank:1, reasonCode:'value'});
});

test('first availability, rather than a recent edit, drives new recommendations', () => {
  const feed = rankStore({ branchId:'branch', products, policy:{...policy, sections:['new']}, firstAvailable, now });
  assert.deepEqual(feed.sections[0].previewIds, ['a','d']);
  assert.equal(new RuleRanker().score([null, .8, null], [30, 25, 15]), .8);
});
