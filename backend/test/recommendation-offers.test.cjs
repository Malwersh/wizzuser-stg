const test = require('node:test');
const assert = require('node:assert/strict');
const {publicOfferProducts, loadPublicOfferProducts} =
  require('../src/functions/get-business-products/recommendation-offers');
const {rankStore} = require('../src/functions/get-business-products/recommendations');

const baseUrl = 'https://example123.execute-api.us-east-1.amazonaws.com/staging';
const branchId = 'branch-1';
const offer = (changes = {}) => ({
  businessId: branchId, discovery:{area:'unknown'}, type:'percentage', applicability:'specificItems',
  customerSegments:['all'], applicable_item_ids:['falafel','tahini'], ...changes,
});

test('only exact item links in public store discovery are projected', () => {
  const ids = publicOfferProducts({success:true, discounts:[
    offer(), offer({privateCode:'private', applicable_item_ids:['private']}),
    offer({customerSegments:['returning'], applicable_item_ids:['personal']}),
    offer({applicability:'allItems', applicable_item_ids:['entire-menu']}),
    offer({applicability:'specificCategories', applicable_item_ids:['category']}),
    offer({discovery:undefined, applicable_item_ids:['legacy-list']}),
    offer({type:'freeDelivery', applicable_item_ids:['delivery']}),
    offer({businessId:'other', applicable_item_ids:['foreign']}),
  ]}, branchId);
  assert.deepEqual([...ids], ['falafel','tahini']);
});

test('reuse anonymous discovery with a deadline and reject foreign hosts and redirects', async () => {
  const products = await loadPublicOfferProducts({baseUrl,branchId,fetcher:async (url, request) => {
    assert.equal(url, baseUrl + '/business/branch-1/discounts?surface=store');
    assert.deepEqual(request.headers, {Accept:'application/json'});
    assert.equal(request.redirect, 'error');
    assert(request.signal instanceof AbortSignal);
    return {ok:true,json:async () => ({success:true,discounts:[offer()]})};
  }});
  assert(products.has('falafel'));
  assert.equal((await loadPublicOfferProducts({baseUrl:'https://untrusted.example',branchId,fetcher:assert.fail})).size,0);
  assert.equal((await loadPublicOfferProducts({baseUrl,branchId,fetcher:async () => {throw Error();}})).size,0);
});

test('deal recommendations intersect with published inventory and emit no offer prices', () => {
  const products = ['falafel','tahini','extra','unavailable'].map(productId => ({
    productId, businessId:branchId, is_available:productId !== 'unavailable', price:3500,
  }));
  const feed = rankStore({
    branchId,products,offerProducts:new Set(['falafel','tahini','unavailable']),firstAvailable:new Map(),
    now:Date.now(),policy:{enabled:true,branches:[branchId],sections:['deals']},
  });
  assert.deepEqual(feed.sections[0].items,[
    {productId:'falafel',rank:1,reasonCode:'deals'},
    {productId:'tahini',rank:2,reasonCode:'deals'},
  ]);
});
