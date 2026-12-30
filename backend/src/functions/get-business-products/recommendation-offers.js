'use strict';

const stagingApi = /^https:\/\/[a-z0-9]+\.execute-api\.us-east-1\.amazonaws\.com\/staging$/;
const itemId = /^[-a-z0-9_]{1,128}$/i;

function publicOfferProducts(payload, branchId) {
  if (payload?.success !== true || !Array.isArray(payload.discounts) || payload.discounts.length > 200) {
    return new Set();
  }
  const products = new Set();
  for (const offer of payload.discounts) {
    if (offer?.businessId !== branchId || offer.applicability !== 'specificItems' ||
        offer.type === 'freeDelivery' || offer.privateCode != null || offer.code != null ||
        offer.newCustomerOnly === true || !Array.isArray(offer.customerSegments) ||
        offer.customerSegments.some(segment => segment !== 'all') ||
        !['unrestricted', 'unknown'].includes(offer.discovery?.area) ||
        !Array.isArray(offer.applicable_item_ids)) continue;
    for (const id of offer.applicable_item_ids) {
      if (typeof id === 'string' && itemId.test(id)) products.add(id);
    }
  }
  return products;
}

async function loadPublicOfferProducts({baseUrl, branchId, fetcher = fetch}) {
  if (!stagingApi.test(baseUrl) || !itemId.test(branchId)) return new Set();
  try {
    const response = await fetcher(
      baseUrl + '/business/' + encodeURIComponent(branchId) + '/discounts?surface=store',
      {headers: {Accept: 'application/json'}, redirect: 'error', signal: AbortSignal.timeout(450)},
    );
    if (!response.ok) return new Set();
    return publicOfferProducts(await response.json(), branchId);
  } catch {
    // Recommendations fail independently of store discovery and pricing.
    return new Set();
  }
}

module.exports = {publicOfferProducts, loadPublicOfferProducts};
