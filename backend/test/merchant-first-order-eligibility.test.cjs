'use strict';

const assert = require('node:assert/strict');
const {test} = require('node:test');
const {eligibility, regionAncestors, merchantOfferRegions} = require('../src/functions/shared/offer-eligibility');

const offer = {discountId: 'first', businessId: 'a', firstOrderOnly: true, firstOrderScope: 'organization'};
const context = {
    identity: {sub: 'customer'},
    customer: {getCount: async () => 1},
    branchId: 'a',
    source: 'merchant',
    preview: true,
};
const branches = {a: 'one', b: 'one', c: 'two'};

function database(orders) {
    return {
        async send({input}) {
            if (input.Key) {
                const id = input.Key.businessId;
                return {Item: branches[id] && {businessId: id, organizationId: branches[id]}};
            }
            return {Items: orders};
        },
    };
}

test('first merchant order is scoped to the activity and includes earlier open orders', async () => {
    await eligibility(database([{storeId: 'c'}]), offer, context);
    await assert.rejects(eligibility(database([{storeId: 'b'}]), offer, context), /OFFER_FIRST_ORDER_ONLY/);
    await assert.rejects(eligibility(database([{storeId: 'removed-branch'}]), offer, context), /OFFER_HISTORY_UNAVAILABLE/);
});

test('only the recorded pre-acceptance release restores first merchant order eligibility', async () => {
    const released = {schemaVersion: 1, policy: 'BEFORE_MERCHANT_ACCEPTANCE'};
    await eligibility(database([{storeId: 'b', offerUsageRelease: released}]), offer, context);
    await assert.rejects(eligibility(database([{storeId: 'b', offerUsageRelease: {...released, policy: 'AFTER_ACCEPTANCE'}}]), offer, context), /OFFER_FIRST_ORDER_ONLY/);
    await assert.rejects(eligibility(database([]), {...offer, firstOrderScope: undefined}, context), /OFFER_FIRST_ORDER_ONLY/);
});

test('merchant audiences count distinct completed orders across branches and keep completed returns', async () => {
    const audience = merchantAudience => ({
        discountId: 'audience', businessId: 'a', merchantAudience,
    });
    const delivered = (orderId, storeId, days, status = 'delivered') => ({
        orderId, storeId, status, deliveredAt: new Date(Date.now() - days * 86400000).toISOString(),
    });
    const one = delivered('one', 'a', 2, 'returned');
    const two = delivered('two', 'b', 11);
    const three = delivered('three', 'b', 18);
    await eligibility(database([one]), audience('returning_v1'), context);
    await assert.rejects(eligibility(database([one, two, one, delivered('foreign','c',2)]), audience('frequent_v1'), context), /OFFER_NOT_ELIGIBLE/);
    await eligibility(database([one, two, three]), audience('frequent_v1'), context);
    await eligibility(database([delivered('old','b',61)]), audience('lapsed_v1'), context);
    await assert.rejects(eligibility(database([delivered('recent','a',59)]), audience('lapsed_v1'), context), /OFFER_NOT_ELIGIBLE/);
    await assert.rejects(eligibility(database([{orderId:'unknown', storeId:'a', status:'delivered'}]), audience('lapsed_v1'), context), /OFFER_HISTORY_UNAVAILABLE/);
});

test('geographic exclusions override eligible ancestor regions and require a known address', async () => {
    const regionalOffer = {discountId:'regional', businessId:'a',
        targetRegionIds:['city'], excludedRegionIds:['closed-district']};
    const regionalContext = {...context, identity:null, customer:null};
    await eligibility(database([]), regionalOffer, {...regionalContext, regionIds:['district','city']});
    for (const regionIds of [[], ['other-city'], ['closed-district','city']]) {
        await assert.rejects(eligibility(database([]), regionalOffer, {...regionalContext, regionIds}), /OFFER_WRONG_REGION/);
    }
    await assert.rejects(eligibility(database([]), {...regionalOffer, targetRegionIds:[]}, regionalContext), /OFFER_WRONG_REGION/);
    await assert.rejects(eligibility(database([]), {...regionalOffer, excludedRegionIds:'closed-district'}, regionalContext), /OFFER_REGION_UNSUPPORTED/);
});

test('an incomplete or cyclic region hierarchy cannot qualify an address', async () => {
    const db = {async send({input}) {
        const id = input.Key.regionId;
        return {Item: id === 'district' ? {regionId: id, parent_id: 'city'} : undefined};
    }};
    assert.deepEqual(await regionAncestors(db, 'district'), []);
    const cycle = {async send({input}) {
        return {Item: {regionId: input.Key.regionId, parent_id: 'district'}};
    }};
    assert.deepEqual(await regionAncestors(cycle, 'district'), []);
});

test('merchant geography requires agreement between saved address and delivery quote', () => {
    const chain = ['district', 'city'];
    assert.deepEqual(merchantOfferRegions(chain,'district'), chain);
    assert.deepEqual(merchantOfferRegions(chain,'city'), []);
    assert.deepEqual(merchantOfferRegions(chain,'another-district'), []);
    assert.deepEqual(merchantOfferRegions(chain,undefined), []);
    assert.deepEqual(merchantOfferRegions([],'district'), []);
});
