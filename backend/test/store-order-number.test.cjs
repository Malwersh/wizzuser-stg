'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { reserveStoreOrderNumber } = require('../src/functions/create-order/store-order-number');

const order = { orderId: 'original-id', storeId: 'test#branch', createdAt: '2026-12-15T20:59:59Z' };

test('concurrent checkouts within a branch get distinct references, with separate Baghdad days and branches', async () => {
  const counters = new Map();
  const db = { send: async ({ input }) => {
    assert.equal(input.UpdateExpression, 'ADD lastNumber :one');
    const key = input.Key.operationId;
    const lastNumber = (counters.get(key) ?? 0) + input.ExpressionAttributeValues[':one'];
    counters.set(key, lastNumber);
    return { Attributes: { lastNumber } };
  } };
  const reserve = input => reserveStoreOrderNumber(db, 'lifecycle', input);
  const [first, second, other, tomorrow] = await Promise.all([
    reserve(order), reserve({ ...order, orderId: 'second-id' }),
    reserve({ ...order, storeId: 'another' }),
    reserve({ ...order, createdAt: '2026-12-15T21:00:00Z' }),
  ]);
  assert.deepEqual(first.fields, { storeOrderNumber: '0001', storeOrderBusinessDate: '2026-12-15' });
  assert.equal(second.fields.storeOrderNumber, '0002');
  assert.deepEqual(other.fields, first.fields);
  assert.deepEqual(tomorrow.fields, { storeOrderNumber: '0001', storeOrderBusinessDate: '2026-12-16' });
  assert.deepEqual(first.lookup.Put.Item, {
    operationId: 'STORE_ORDER_NUMBER#test%23branch#2026-12-15#0001', targetOrderId: order.orderId,
  });
  assert.equal(first.lookup.Put.ConditionExpression, 'attribute_not_exists(operationId)');
  assert.equal(first.lookup.Put.TableName, 'lifecycle');
});

test('the counter does not wrap at four digits or publish unusable references', async () => {
  const db = { send: async () => ({ Attributes: { lastNumber: 10000 } }) };
  const result = await reserveStoreOrderNumber(db, 'lifecycle', { ...order, ttlEpoch: 2000000000 });
  assert.equal(result.fields.storeOrderNumber, '10000');
  assert.equal(result.lookup.Put.Item.ttlEpoch, 2000000000);
  await assert.rejects(reserveStoreOrderNumber({ send: async () => ({}) }, 'lifecycle', order),
    { statusCode: 503 });
});
