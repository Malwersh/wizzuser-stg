'use strict';

const { UpdateCommand } = require('@aws-sdk/lib-dynamodb');

// Use the branch's operating calendar in Iraq, independent of the Lambda host.
const businessDateFormat = new Intl.DateTimeFormat('sv-SE', {
    timeZone: 'Asia/Baghdad', year: 'numeric', month: '2-digit', day: '2-digit',
});

async function reserveStoreOrderNumber(db, table, order) {
    const businessDate = businessDateFormat.format(new Date(order.createdAt));
    const scope = encodeURIComponent(order.storeId) + '#' + businessDate;
    const { Attributes } = await db.send(new UpdateCommand({
        TableName: table,
        Key: { operationId: 'STORE_ORDER_COUNTER#' + scope },
        UpdateExpression: 'ADD lastNumber :one',
        ExpressionAttributeValues: { ':one': 1 },
        ReturnValues: 'UPDATED_NEW',
    }));
    if (!Number.isSafeInteger(Attributes?.lastNumber) || Attributes.lastNumber < 1) {
        throw Object.assign(new Error('STORE_ORDER_NUMBER_UNAVAILABLE'), { statusCode: 503 });
    }
    const number = String(Attributes.lastNumber).padStart(4, '0');
    return {
        fields: { storeOrderNumber: number, storeOrderBusinessDate: businessDate },
        // Commit the lookup entry with the order. Failed checkouts can leave gaps
        // in the sequence, but cannot leave a searchable reference to an absent order.
        lookup: { Put: {
            TableName: table,
            Item: {
                operationId: 'STORE_ORDER_NUMBER#' + scope + '#' + number,
                targetOrderId: order.orderId,
                ...(order.ttlEpoch != null ? { ttlEpoch: order.ttlEpoch } : {}),
            },
            ConditionExpression: 'attribute_not_exists(operationId)',
        } },
    };
}

module.exports = { reserveStoreOrderNumber };
