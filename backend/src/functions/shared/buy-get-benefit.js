'use strict';

const cashIncrementFils = 250000;

function unavailable() {
    throw Object.assign(Error('OFFER_BUY_GET_UNAVAILABLE'), { statusCode: 409 });
}

/**
 * Plans free units already present in the priced basket. The caller supplies
 * lines for the exact published configuration, with prices verified upstream.
 */
function planBuyGet(lines, { buyQuantity, freeQuantity, maxGroups }) {
    for (const quantity of [buyQuantity, freeQuantity, maxGroups]) {
        if (!Number.isSafeInteger(quantity) || quantity < 1) unavailable();
    }
    const groupSize = buyQuantity + freeQuantity;
    if (!Number.isSafeInteger(groupSize)) unavailable();

    if (!Array.isArray(lines)) unavailable();
    const unitPrice = lines[0]?.price;
    const ids = new Set();
    let quantity = 0;
    for (const line of lines) {
        if (!line || typeof line.lineId !== 'string' || !line.lineId || ids.has(line.lineId) ||
            !Number.isSafeInteger(line.quantity) || line.quantity < 1 ||
            !Number.isSafeInteger(line.price) || line.price <= 0 || line.price !== unitPrice) unavailable();
        ids.add(line.lineId);
        quantity += line.quantity;
        if (!Number.isSafeInteger(quantity)) unavailable();
    }
    const groups = Math.min(maxGroups, Math.floor(quantity / groupSize));
    if (!groups) return { groups: 0, amount: 0, weights: [] };
    const freeUnits = groups * freeQuantity;
    const amount = freeUnits * unitPrice;
    // A partly paid unit cannot be advertised or refunded as a free unit.
    if (!Number.isSafeInteger(amount) || unitPrice % 1000 !== 0 || amount % cashIncrementFils !== 0) unavailable();

    const weights = [];
    let remaining = freeUnits;
    const descendingLines = [...lines].sort((a, b) => a.lineId > b.lineId ? -1 : a.lineId < b.lineId ? 1 : 0);
    for (const line of descendingLines) {
        if (remaining === 0) break;
        const selected = Math.min(remaining, line.quantity);
        weights.push({
            lineId: line.lineId,
            unitWeightMinor: unitPrice,
            eligibleUnits: { firstUnit: line.quantity - selected + 1, quantity: selected },
        });
        remaining -= selected;
    }
    return { groups, amount, weights };
}

module.exports = { planBuyGet };
