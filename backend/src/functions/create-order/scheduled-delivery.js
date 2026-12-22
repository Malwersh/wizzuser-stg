'use strict';

const minute = 60 * 1000;
const minimumLead = 45 * minute;
const horizon = 7 * 24 * 60 * minute;
const invalid = () => Object.assign(Error('INVALID_SCHEDULED_DELIVERY'), {statusCode:400});

function parse(body) {
    const {scheduledAt, scheduled, deliveryType} = body;
    if (scheduled !== true || (deliveryType != null && deliveryType !== 'delivery') ||
        typeof scheduledAt !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:00\.000Z$/.test(scheduledAt)) {
        throw invalid();
    }
    const ms = Date.parse(scheduledAt);
    if (!Number.isFinite(ms) || new Date(ms).toISOString() !== scheduledAt) throw invalid();
    return {at: scheduledAt, date: new Date(ms + 180 * minute).toISOString().slice(0, 10), ms};
}

function checkWindow(schedule, now) {
    if (schedule.ms < now + minimumLead || schedule.ms > now + horizon) throw invalid();
}

module.exports = {parse, checkWindow};
