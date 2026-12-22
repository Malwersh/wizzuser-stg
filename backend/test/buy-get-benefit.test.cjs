'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { planBuyGet } = require('../src/functions/shared/buy-get-benefit');
const { fromWholeIqd: money } = require('../src/functions/create-order/quote-runtime/money');
const { createOrderGoodsDiscountAllocation } = require('../src/functions/create-order/quote-runtime/orderGoodsDiscountAllocation');

const terms = { buyQuantity: 2, freeQuantity: 1, maxGroups: 2 };
const line = (lineId, quantity, price = 3000000) => ({ lineId, quantity, price });

test('buy-get counts complete groups and honors the repeat ceiling', () => {
    assert.deepEqual(planBuyGet([line('a', 2)], terms), { groups: 0, amount: 0, weights: [] });
    const planned = planBuyGet([line('b', 2), line('a', 7)], terms);
    assert.equal(planned.groups, 2);
    assert.equal(planned.amount, 6000000);
    assert.deepEqual(planned.weights, [{
        lineId: 'b', unitWeightMinor: 3000000,
        eligibleUnits: { firstUnit: 1, quantity: 2 },
    }]);
    assert.deepEqual(planned, planBuyGet([line('a', 7), line('b', 2)], terms));
    assert.throws(() => planBuyGet([line('a', 2), line('b', 1, 3500000)], terms), /OFFER_BUY_GET_UNAVAILABLE/);
    assert.throws(() => planBuyGet([line('a', 3, 3100000)], terms), /OFFER_BUY_GET_UNAVAILABLE/);
});

test('the saved allocation leaves paid units refundable at their original amount and free units at zero', () => {
    const planned = planBuyGet([line('a', 5)], terms);
    const input = {
        orderId: 'test', goodsFingerprint: 'catalog', basis: 'perItem',
        lines: [{ productId: 'p1', lineId: 'a', unitPrice: money(3000), quantity: 5 }],
        weights: planned.weights, discount: money(3000), merchantShare: money(1800), platformShare: money(1200),
    };
    const result = createOrderGoodsDiscountAllocation(input);
    assert.deepEqual(result.groups.map(group => [
        group.firstUnit, group.quantity, group.discountIqd, group.merchantIqd, group.platformIqd, group.customerIqd,
    ]), [[1, 4, 0, 0, 0, 3000], [5, 1, 3000, 1800, 1200, 0]]);
    const invalidWeights = [{ ...input.weights[0], eligibleUnits: { firstUnit: 5, quantity: 2 } }];
    assert.throws(() => createOrderGoodsDiscountAllocation({ ...input, weights: invalidWeights }), /GOODS_DISCOUNT_ALLOCATION_UNAVAILABLE/);
});
