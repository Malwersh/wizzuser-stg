'use strict';

const { randomUUID } = require('node:crypto');

const day = 86400000;
const compareId = (a, b) => a < b ? -1 : a > b ? 1 : 0;

class RuleRanker {
  score(signals, weights) {
    let sum = 0;
    let total = 0;
    for (const [index, signal] of signals.entries()) {
      const weight = weights[index];
      if (!Number.isFinite(signal) || signal < 0 || signal > 1 || !weight) continue;
      sum += weight * signal;
      total += weight;
    }
    return total ? sum / total : null;
  }
}

function rankStore({ branchId, products, firstAvailable, stats, offerProducts, policy, now, ranker = new RuleRanker() }) {
  if (policy?.enabled !== true || !policy.branches?.includes(branchId)) return null;
  const eligible = products.filter(product =>
    product.businessId === branchId && product.is_available === true && Boolean(product.productId));
  const counts = stats || {};
  const strongest = Math.max(1, ...eligible.map(product => counts[product.productId]?.days30 || 0));
  const added = product => {
    const start = Date.parse(firstAvailable.get(product.productId));
    return Number.isFinite(start) && start <= now && now - start <= 14 * day ? start : null;
  };
  const evidence = (type, product) => {
    const count = counts[product.productId];
    switch (type) {
      case 'popular':
        return count?.days30 >= 10 ? count.days30 : null;
      case 'picked':
        if (!(count?.days30 >= 10)) return null;
        return ranker.score([null, count.days30 / strongest, null, null, null,
          added(product) === null ? null : 1], policy.weights);
      case 'deals':
        return offerProducts?.has(product.productId) ? 1 : null;
      case 'value':
        return Number.isSafeInteger(product.price) && product.price > 0 &&
          product.price <= policy.maxValueIqd ? -product.price : null;
      case 'new':
        return added(product);
      case 'trending':
        return count?.recent >= 10 && count.previous >= 5 &&
          count.recent >= count.previous * 1.5 ? count.recent / count.previous : null;
      default:
        return null;
    }
  };
  const shown = new Set();
  const sections = [];
  for (const type of policy.sections || []) {
    const candidates = eligible.map(product => ({
      productId: product.productId,
      score: evidence(type, product),
    })).filter(item => item.score !== null).sort((a, b) =>
      b.score - a.score || compareId(a.productId, b.productId)).slice(0, 20);
    const preview = candidates.filter(item => !shown.has(item.productId)).slice(0, 6);
    if (preview.length < 2) continue;
    for (const item of preview) shown.add(item.productId);
    sections.push({
      sectionId: type,
      titleKey: type === 'picked' ? 'suggested' : type,
      reasonMetadata: type === 'value' ? { maxValueIqd: policy.maxValueIqd } : {},
      items: candidates.map(({ productId }, index) => ({ productId, rank: index + 1, reasonCode: type })),
      previewIds: preview.map(item => item.productId),
    });
    if (sections.length === 3) break;
  }
  return {
    surface: 'store', requestId: randomUUID(), branchId, policyVersion: policy.version,
    rankingStrategy: 'RuleRanker', rankingVersion: 1,
    generatedAt: new Date(now).toISOString(), sections,
  };
}

module.exports = { RuleRanker, rankStore };
