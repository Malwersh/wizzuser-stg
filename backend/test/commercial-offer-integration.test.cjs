'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict');
const {resolveDiscount}=require('../src/functions/shared/discount-reservation');
const {catalogItems}=require('../src/functions/shared/offer-eligibility');
const raw=()=>({discountId:'p1',code:'CODE',status:'active',type:'percentage',value:25,usage:0,currentUsage:0,version:1,applicability:'specificCategories',applicable_category_ids:['cat'],customerSegments:['registered'],firstOrderOnly:true,perCustomerLimit:1,targetRegionIds:['region'],fundingPolicyId:'fund',fundingPolicyVersion:1});
function input(campaign=raw(),patch={}){
 const calls=[];
 const db={async send(c){const q=c.input;calls.push(q);if(q.TableName==='WizzCentral_Platform_Discounts')return {Item:campaign};if(q.TableName==='staging-WizzOfferJourney')return {};throw Error('Unexpected read '+q.TableName);}};
 return {calls,db,branchId:'branch',platformDiscountId:'p1',subtotal:3000000,deliveryFee:1000000,
  items:[{itemId:'one',price:1000000,quantity:1,categoryId:'cat'},{itemId:'two',price:2000000,quantity:1,categoryId:'other'}],
  identity:{sub:'subject',userId:'customer',profile:{}},customer:{getCount:async()=>0,history:async()=>({uses:{}})},regionIds:['region'],...patch};
}
test('financial source reuses live per-customer and region eligibility, targeted catalog and campaign funding reference',async()=>{
 const p=input(),r=await resolveDiscount(p);
 assert.equal(r.amount,250000);assert.deepEqual(r.lines,[{itemId:'one',grossFils:1000000,savingsFils:250000,netFils:750000}]);
 assert.equal(r.campaign.fundingPolicyId,'fund');assert.equal(r.snapshot.provesFunding,false);
 assert.equal(r.operations.length,2);assert.equal(r.operations[1].Put.TableName,'staging-WizzOfferJourney');assert.equal(r.operations[1].Put.Item.sk,'OFFER#platform#p1');
 assert.ok(p.calls.every(q=>q.ConsistentRead));
});
test('wrong region, first-order mismatch and already-used promotion never downgrade to an untargeted discount',async()=>{
 for(const patch of [{regionIds:['other']},{customer:{getCount:async()=>1}},{db:{async send(c){return c.input.TableName==='WizzCentral_Platform_Discounts'?{Item:raw()}:{Item:{count:1,version:1}};}}}])
  await assert.rejects(resolveDiscount(input(raw(),patch)),e=>['OFFER_WRONG_REGION','OFFER_FIRST_ORDER_ONLY','OFFER_ALREADY_USED'].includes(e.message));
});
test('platform discount ID cannot select a campaign with a different supplied code or stack merchant discounts',async()=>{
 for(const patch of [{promoCode:'OTHER'},{discountId:'merchant'}])await assert.rejects(resolveDiscount(input(raw(),patch)),/DISCOUNT_UNAVAILABLE/);
});
test('category identity used by targeted offers comes from the fenced server catalog',()=>{
 const result=catalogItems({lines:[{productId:'one',quantity:1,unitPrice:{minorAmount:1000}}],conditions:[{ConditionCheck:{Key:{productId:'one'},ExpressionAttributeNames:{'#g1':'categoryId'},ExpressionAttributeValues:{':g1':'verified'}}}]});
 assert.equal(result[0].categoryId,'verified');assert.equal(result[0].price,1000);
});
test('campaign cap is honored without changing original campaign or claiming funded status',async()=>{
 const campaign={...raw(),maxDiscountAmount:250},r=await resolveDiscount(input(campaign));assert.equal(r.amount,250000);assert.equal(r.campaign.maxDiscountAmount,250);assert.equal(r.snapshot.provesFunding,false);
});

test('the allocation option preserves the existing Platform balance and entitlement operation', async (t) => {
 const previous = process.env.COMMERCIAL_PRICING_MODE;
 process.env.COMMERCIAL_PRICING_MODE = 'REQUIRED';
 t.after(() => {
  if (previous === undefined) delete process.env.COMMERCIAL_PRICING_MODE;
  else process.env.COMMERCIAL_PRICING_MODE = previous;
 });
 t.mock.timers.enable({apis:['Date'], now:new Date('2026-11-01T12:00:00.000Z')});
 const campaign = {
  ...raw(), isActive:true, startDate:'2026-01-01T00:00:00.000Z', endDate:'2090-01-01T00:00:00.000Z',
  benefit:{schemaVersion:1,kind:'GOODS_AMOUNT',amountIqd:250,maximumPerOrderIqd:250,
   usesPerCustomer:1,minimumGoodsIqd:0,maximumRoadMeters:10000,grantMode:'AUTO',audience:'ALL',
   branchIds:[],regionIds:['region'],customerIds:[],allowGoodsStacking:false},
 };
 const guarded = {sub:'subject',condition:{ConditionCheck:{TableName:'customer'}}};
 const base = await resolveDiscount(input(campaign,{guarded,orderId:'order'}));
 const allocated = await resolveDiscount(input(campaign,{guarded,orderId:'order',allocationFingerprint:'catalog'}));
 assert.deepEqual(allocated.operations,base.operations);
 assert.ok(allocated.operations.some(op=>op.Put?.Item.orderId==='order'&&op.Put.Item.status==='RESERVED'));
 assert.deepEqual(allocated.benefitReceipt,base.benefitReceipt);
 assert.deepEqual(allocated.allocation,{
  goodsFingerprint:'catalog',
  weights:[{lineId:'one',unitWeightMinor:1000000},{lineId:'two',unitWeightMinor:2000000}],
 });
});

function handlerFixture({preview=false,totalMinor=3750000,catalogLines=null,scheduledEnabled=false,storeNumbers=false,publishedMenu=false,unitAllocation=false,buyGet=null}={}){
 const vm=require('node:vm'),fs=require('node:fs'),path=require('node:path');
 const file=path.resolve(__dirname,'../src/functions/create-order/index.js'),realRequire=require('node:module').createRequire(file);
 const writes=[],customer={key:{pk:'USER#subject',sk:'ORDERS'},getCount:async()=>0,history:async()=>({uses:{}})};
 const context={identity:{sub:'subject',userId:'customer',profile:{}},customer,regionIds:['region'],
  guarded:{sub:'subject',condition:{ConditionCheck:{TableName:'WizzUser_users_staging',Key:{userId:'customer'},ConditionExpression:'attribute_exists(userId)'}}},
  addressCondition:{ConditionCheck:{TableName:'WizzUser_addresses_staging',Key:{addressId:'address'},ConditionExpression:'attribute_exists(addressId)'}}};
 const merchantCampaign={discountId:'m1',businessId:'branch',status:'active',type:'percentage',value:25,
  version:1,usage_count:0,applicability:'specificCategories',applicable_category_ids:['cat'],
  ...(buyGet?{type:'fixedAmount',value:250,applicability:'specificItems',applicable_item_ids:['one'],buyGet}:{}),
 };
 const db={async send(c){
  const q=c.input;
  if(q.TransactItems)throw Error('Unquoted write');
  if(q.TableName==='WizzCentral_Platform_Discounts')return {Item:raw()};
  if(q.TableName==='WhizzMerchants_Discounts'&&q.Key.discountId==='m1')return {Item:merchantCampaign};
  if(q.TableName==='staging-WizzOfferJourney')return {};
  if(q.TableName==='WizzOrders')return {Items:[]};
  if(storeNumbers&&q.TableName==='staging-WalletLifecycle'&&q.UpdateExpression==='ADD lastNumber :one')return {Attributes:{lastNumber:427}};
  if(q.TableName==='WhizzMerchants_Businesses')return {Item:{businessId:'branch',latitude:31.9,longitude:44.4,regionId:'region'}};
  if(q.TableName==='staging-MerchantPlatform'&&q.Key.pk==='BRANCH#branch'&&q.Key.sk==='INVENTORY_RESERVATION#order')return {};
  if (publishedMenu && q.TableName === 'staging-MerchantPlatform') {
   if (q.Key.sk === 'MENU_VERSION#ACTIVE') return { Item: { publishedVersion: 'v1' } };
   const productId = q.Key.sk.split('#').at(-1);
   return { Item: { version: 'v1', product: { productId, businessId: 'branch',
    price: productId === 'one' ? 1000 : 2000, categoryId: productId === 'one' ? 'cat' : 'other',
    isAvailable: true } } };
  }
  if (publishedMenu && q.TableName === 'WhizzMerchants_Categories') {
   return { Item: { categoryId: q.Key.categoryId, businessId: 'branch', isActive: true } };
  }
  if(q.TableName==='WhizzMerchants_Products'&&['one','two'].includes(q.Key.productId)) {
   return {Item:{productId:q.Key.productId,businessId:'branch',isAvailable:true}};
  }
  throw Error('Unexpected '+q.TableName);
 }};
 const catalog={goodsGross:{minorAmount:3000000},lines:[{productId:'one',quantity:1,unitPrice:{minorAmount:1000000}},{productId:'two',quantity:1,unitPrice:{minorAmount:2000000}}],conditions:['one','two'].map((id,i)=>({ConditionCheck:{Key:{productId:id},TableName:'WhizzMerchants_Products',ExpressionAttributeNames:{'#g1':'categoryId'},ExpressionAttributeValues:{':g1':i?'other':'cat'}}}))};
 if(catalogLines)catalog.lines=catalogLines;
 if(buyGet){
  catalog.fingerprint='catalog-buy-get';
  if(!catalogLines)catalog.lines=[{productId:'one',quantity:3,unitPrice:{minorAmount:1000000}}];
  catalog.goodsGross={minorAmount:catalog.lines.reduce((sum,line)=>sum+line.quantity*line.unitPrice.minorAmount,0)};
 }
 let selectedDiscount;const selectors=[];
 const commercial={digest:'consented',expiresAt:new Date(Date.now()+60000).toISOString(),calculation:{allocationInput:{goodsGross:{minorAmount:3000000},customerDeliveryFee:{minorAmount:1000000}},customerTotal:{minorAmount:totalMinor},serviceFee:{amount:{minorAmount:0}}},goodsLines:catalog.lines,operations:[],branchCondition:{ConditionCheck:{TableName:'WhizzMerchants_Businesses',Key:{businessId:'branch'},ConditionExpression:'attribute_exists(businessId)'}},funding:{holdId:null}};
 const quoted={orderId:'order',deliveryFeeMinor:1000000,origin:{latitude:31.9,longitude:44.4},destination:{latitude:31.91,longitude:44.41},destinationRegionId:'region',createdAt:new Date().toISOString(),expiresAt:commercial.expiresAt,
  async commit(order,operations){writes.push({order,operations});return {order,replayed:false};}};
 const sdk=realRequire('@aws-sdk/lib-dynamodb');
 const modules={'@aws-sdk/client-dynamodb':{DynamoDBClient:class{}},'@aws-sdk/lib-dynamodb':{...sdk,DynamoDBDocumentClient:{from:()=>db}},'uuid':{v4:()=> 'synthetic'},'../shared/offer-context':{offerContext:async()=>context},'./quote-runtime/orderGoodsPricing':{createStagingOrderGoodsPricing:()=>({price:async input=>{selectors.push(input.items);return catalog;}})},'./quote-runtime/deliveryQuoteOrder':{createStagingQuoteOrder:()=>({prepare:async()=>quoted}),QuoteOrderError:class extends Error{}},'./quote-runtime/orderCommercialSource':{createStagingCommercialSource:()=>({prepare:async input=>{selectedDiscount=input.discount;return commercial;}})}};
 if (publishedMenu) delete modules['./quote-runtime/orderGoodsPricing'];
 if (unitAllocation) {
  modules['./quote-runtime/orderCommercialSource'].createStagingCommercialSource=()=>({prepare:async input=>{
   selectedDiscount=input.discount;
   assert.ok(input.discount.allocation);
   const {createOrderGoodsDiscountAllocation}=realRequire('./quote-runtime/orderGoodsDiscountAllocation');
   const {fromWholeIqd}=realRequire('./quote-runtime/money');
   const amountIqd=input.discount.snapshot.amount/1000;
   return {...commercial,goodsDiscountAllocation:createOrderGoodsDiscountAllocation({
    orderId:'order', goodsFingerprint:input.discount.allocation.goodsFingerprint, basis:input.discount.snapshot.calculationMode,
    lines:commercial.goodsLines.map(line=>({...line,unitPrice:fromWholeIqd(line.unitPrice.minorAmount/1000)})),
    weights:input.discount.allocation.weights, discount:fromWholeIqd(amountIqd),
    merchantShare:fromWholeIqd(amountIqd-100), platformShare:fromWholeIqd(100),
   })};
  }});
 }
 const scopeEnv=require('../../../whizzCentralPlatform-stg/backend/wallet-service/test/helpers/finance-rollout-fixture.cjs').scopeEnv({orders:[{orderId:'order',branchId:'branch',customerSubjectId:'subject'}]});
 modules['./quote-runtime/financeRollout']={createFinanceRollout:o=>require('../src/functions/create-order/quote-runtime/financeRollout').createFinanceRollout({...o,env:scopeEnv})};
 const exports={};vm.runInNewContext(fs.readFileSync(file,'utf8'),{exports,require:n=>modules[n]||realRequire(n),Buffer,Date,console:{log(){},warn(){},error(){}},process:{env:{USERS_TABLE:'WizzUser_users_staging',USER_POOL_ID:'us-east-1_TpyyrVkEE',USER_POOL_CLIENT_ID:'staging-client',AWS_REGION:'us-east-1',DELIVERY_QUOTE_MODE:'REQUIRED',COMMERCIAL_PRICING_MODE:'REQUIRED',SCHEDULED_DELIVERY_ENABLED:String(scheduledEnabled),STORE_ORDER_NUMBER_ENABLED:String(storeNumbers),OFFER_UNIT_ALLOCATION_ENABLED:String(unitAllocation)}}});
 const body={userId:'customer',storeId:'branch',storeName:'Store',storeAddress:'Address',deliveryAddress:{id:'address',latitude:31.91,longitude:44.41},paymentMethod:'cod',items:[{id:'one',price:1000,quantity:1},{id:'two',price:2000,quantity:1}],quoteId:'quote',idempotencyKey:'request',platformDiscountId:'p1',discount:250,commercialConsent:{digest:'consented',customerTotalMinor:3750000},...(preview?{action:'preview_commercial'}:{})};
 return {invoke:(patch={})=>exports.handler({httpMethod:'POST',resource:preview?'/orders/commercial-preview':'/orders',body:JSON.stringify({...body,...patch})}),writes,discount:()=>selectedDiscount,selectors};
}
test('actual commercial create handler preserves audience counters, targeted campaign and offer snapshot in the quote commit',async()=>{
 const f=handlerFixture(),r=await f.invoke();assert.equal(r.statusCode,201,r.body);assert.equal(f.writes.length,1);
 const {order,operations}=f.writes[0];assert.equal(order.offerSnapshot.discountId,'p1');assert.equal(order.promoCode,'CODE');assert.equal(order.discountId,null);
 assert.equal(order.offerUsageReservation.accountReserved,true);assert.equal(order.offerUsageReservation.customerReserved,true);assert.equal(order.offerUsageReservation.campaign.id,'p1');assert.equal(order.offerUsageReservation.userSub,'subject');assert.equal(order.pricing.discount,250000);assert.equal(order.pricing.deliveryFee,1000000);
 assert.equal(f.discount().campaign.fundingPolicyId,'fund');
 const counters=operations.filter(x=>x.Put?.TableName==='staging-WizzOfferJourney');assert.deepEqual(Array.from(counters,x=>x.Put.Item.sk).sort(),['OFFER#platform#p1','ORDERS']);
 assert.equal(operations.filter(x=>x.ConditionCheck?.TableName==='WizzUser_users_staging').length,1);
});
test('actual commercial preview applies the same campaign eligibility without committing counters or order',async()=>{
 const f=handlerFixture({preview:true}),r=await f.invoke();assert.equal(r.statusCode,200,r.body);assert.equal(f.writes.length,0);assert.equal(f.discount().snapshot.amount,250000);
});

test('opt-in checkout commits verified unit allocations and keeps them out of public responses', async () => {
 for (const preview of [true, false]) {
  const f = handlerFixture({preview, publishedMenu:true, unitAllocation:true});
  const r = await f.invoke();
  assert.equal(r.statusCode, preview ? 200 : 201, r.body);
  assert.doesNotMatch(r.body, /goodsDiscountAllocation|unitWeightMinor|eligiblePriceIqd/);
  const terms = f.discount().allocation;
  assert.deepEqual(Array.from(terms.weights, row => [row.lineId, row.unitWeightMinor]), [['one',1000000]]);
  if (preview) {
   assert.equal(f.writes.length, 0);
   continue;
  }
  const saved = f.writes[0].order;
  assert.deepEqual(Array.from(saved.items, item => item.lineId), ['one','two']);
  const evidence = saved.commercialPricing.goodsDiscountAllocation;
  assert.equal(evidence.goodsFingerprint, terms.goodsFingerprint);
  assert.deepEqual(evidence.groups.map(row=>[row.lineId,row.customerIqd,row.merchantIqd,row.platformIqd]),
   [['one',750,150,100],['two',2000,0,0]]);
 }
});

test('customer preview and commit honor the published category using real catalog pricing', async () => {
 for (const preview of [true, false]) {
  const fixture = handlerFixture({ preview, publishedMenu: true });
  const response = await fixture.invoke({
   items: [
    { id: 'one', price: 1000, quantity: 1, categoryId: 'other' },
    { id: 'two', price: 2000, quantity: 1, categoryId: 'cat' },
   ],
  });
  assert.equal(response.statusCode, preview ? 200 : 201, response.body);
  const discount = fixture.discount();
  assert.equal(discount.snapshot.amount, 250000);
  assert.equal(fixture.writes.length, preview ? 0 : 1);
  if (!preview) assert.equal(fixture.writes[0].order.pricing.discount, 250000);
 }
});

test('checkout sends the saved short reference and its lookup in the same commit', async () => {
 const fixture = handlerFixture({storeNumbers:true});
 const response = await fixture.invoke({storeOrderNumber:'9999',storeOrderBusinessDate:'2000-01-01'});
 assert.equal(response.statusCode,201,response.body);
 const [{order,operations}] = fixture.writes;
 assert.equal(order.storeOrderNumber,'0427');
 assert.match(order.orderNumber,/^ORD[0-9]+$/);
 assert.equal(JSON.parse(response.body).order.storeOrderNumber,'0427');
 const lookup = operations.find(op => op.Put?.TableName === 'staging-WalletLifecycle').Put;
 assert.equal(lookup.Item.operationId,'STORE_ORDER_NUMBER#branch#'+order.storeOrderBusinessDate+'#0427');
 assert.equal(lookup.Item.targetOrderId,order.orderId);
 assert.equal(lookup.ConditionExpression,'attribute_not_exists(operationId)');
});

test('checkout commits merchant discount usage with the quoted order and includes it in the saved pricing',async()=>{
 const f=handlerFixture(),result=await f.invoke({platformDiscountId:undefined,discountId:'m1'});
 assert.equal(result.statusCode,201,result.body);
 assert.equal(f.writes.length,1);
 const [{order,operations}]=f.writes;
 assert.equal(order.discountId,'m1');
 assert.equal(order.offerSnapshot.source,'MERCHANT');
 assert.equal(order.pricing.discount,250000);
 const usage=operations.find(op=>op.Update?.TableName==='WhizzMerchants_Discounts').Update;
 assert.equal(usage.Key.discountId,'m1');
 assert.equal(usage.ExpressionAttributeValues[':next'],1);
});


test('adding a region or new-customer constraint after eligibility invalidates the reserved campaign',async()=>{
 const campaign={...raw(),applicability:'allItems'};delete campaign.targetRegionIds;
 const r=await resolveDiscount(input(campaign)),op=r.operations[0].Update;
 for(const field of ['targetRegionIds','campaignType']){
  const alias=Object.keys(op.ExpressionAttributeNames).find(k=>op.ExpressionAttributeNames[k]===field);
  assert.ok(alias);assert.ok(op.ConditionExpression.includes('attribute_not_exists('+alias+')'));
 }
});

test('commercial preview and confirmation reject selected options without reserving usage',async()=>{
 for(const preview of [false,true])for(const alias of ['modifiers','customizations','selected_options','selectedOptions','variantId','size_id']){
  const f=handlerFixture({preview}),r=await f.invoke({items:[{id:'one',price:1000,quantity:1,[alias]:alias.endsWith('Id')||alias.endsWith('_id')?'choice':[{id:'choice',price:0}]}]});
  assert.equal(r.statusCode,409,r.body);assert.equal(JSON.parse(r.body).code,'UNSUPPORTED_DISCOUNT_ITEMS');assert.equal(f.writes.length,0);assert.equal(f.discount(),undefined);
 }
});

test('cash preview and confirmation reject incompatible totals without committing usage or subsidy',async()=>{
 for(const preview of [true,false]){
  const f=handlerFixture({preview,totalMinor:3760000});const response=await f.invoke();
  assert.equal(response.statusCode,409,response.body);assert.equal(JSON.parse(response.body).code,'CASH_TOTAL_DENOMINATION_UNSUPPORTED');assert.equal(f.writes.length,0);
 }
});

test('preview and confirmation forward canonical options and persist them in the saved order',async()=>{
 for(const preview of [true,false]){
  const f=handlerFixture({preview}),r=await f.invoke({items:[{id:'one',price:1000,quantity:1,selected_options:{sides:['salad']}},{id:'two',price:2000,quantity:1}]});
  assert.equal(r.statusCode,preview?200:201,r.body);
  assert.deepEqual(JSON.parse(JSON.stringify(f.selectors[0][0].selectedOptions)),{sides:['salad']});
  if(!preview)assert.deepEqual(JSON.parse(JSON.stringify(f.writes[0].order.items[0].selectedOptions)),{sides:['salad']});
 }
});

test('two configurations of the same product compare prices by line and preserve distinct IDs',async()=>{
 const catalogLines=[{productId:'one',quantity:1,unitPrice:{minorAmount:1000000},lineId:'CONFIG#salad'},{productId:'one',quantity:1,unitPrice:{minorAmount:2000000},lineId:'CONFIG#rice'}];
 const f=handlerFixture({catalogLines,totalMinor:3250000});
 const response=await f.invoke({commercialConsent:{digest:'consented',customerTotalMinor:3250000},discount:750,items:[{id:'one',price:1000,quantity:1,selected_options:{sides:['salad']}},{id:'one',price:2000,quantity:1,selected_options:{sides:['rice']}}]});
 assert.equal(response.statusCode,201,response.body);
 assert.deepEqual(Array.from(f.writes[0].order.items,i=>i.lineId),['CONFIG#salad','CONFIG#rice']);
 assert.deepEqual(Array.from(f.writes[0].order.items,i=>i.unitPrice),[1000000,2000000]);
});

test('checkout saves the server size and quantity summary for the merchant', async () => {
 const catalogLines = [
  {productId:'one', quantity:1, unitPrice:{minorAmount:1000000}, lineId:'CONFIG#drink', optionSummary:['الحجم: وسط', 'المشروبات: بيبسي × 3'], optionPrices:[{label:'المشروبات: بيبسي × 3',unitChargeMinor:500000}]},
  {productId:'two', quantity:1, unitPrice:{minorAmount:2000000}},
 ];
 const f = handlerFixture({catalogLines});
 const response = await f.invoke({items:[
  {id:'one', price:1000, quantity:1, selected_options:{size:['medium'],drinks:['pepsi','pepsi','pepsi']}, optionSummary:['client label'], optionPrices:[{label:'client price',unitChargeMinor:1}]},
  {id:'two', price:2000, quantity:1},
 ]});
 assert.equal(response.statusCode, 201, response.body);
 const stored = JSON.parse(JSON.stringify(f.writes[0].order.items[0]));
 assert.deepEqual(stored.selectedOptions, {size:['medium'],drinks:['pepsi','pepsi','pepsi']});
 assert.deepEqual(stored.optionSummary, ['الحجم: وسط', 'المشروبات: بيبسي × 3']);
 assert.deepEqual(stored.optionPrices, [{label:'المشروبات: بيبسي × 3',unitChargeMinor:500000}]);
});


test('scheduled checkout stores a future Baghdad delivery date without changing the pending status', async () => {
 const at=new Date(Math.ceil((Date.now()+3600000)/60000)*60000).toISOString();
 const f=handlerFixture({scheduledEnabled:true});
 const response=await f.invoke({scheduled:true,scheduledAt:at,scheduledDate:'ignored-client-date'});
 assert.equal(response.statusCode,201,response.body);
 const order=f.writes[0].order;
 assert.equal(order.status,'pending');
 assert.equal(order.scheduled,true);
 assert.equal(order.scheduledAt,at);
 assert.equal(order.scheduledDate_gsi,new Date(Date.parse(at)+10800000).toISOString().slice(0,10));
 assert.equal(JSON.parse(response.body).order.scheduledAt,at);
});

test('scheduled checkout rejects invalid or disabled time before order creation', async()=>{
 const now=Math.floor(Date.now()/60000)*60000;
 for(const [enabled,at,code] of [
  [false,new Date(now+3600000).toISOString(),'SCHEDULED_DELIVERY_UNAVAILABLE'],
  [true,new Date(now+600000).toISOString(),'INVALID_SCHEDULED_DELIVERY'],
  [true,'2027-02-30T10:00:00.000Z','INVALID_SCHEDULED_DELIVERY'],
  [true,new Date(now+8*86400000).toISOString(),'INVALID_SCHEDULED_DELIVERY'],
 ]){
  const f=handlerFixture({scheduledEnabled:enabled});
  const response=await f.invoke({scheduled:true,scheduledAt:at});
  assert.equal(response.statusCode,400,response.body);
  assert.equal(JSON.parse(response.body).code,code);
  assert.equal(f.writes.length,0);
 }
});

test('checkout requires new consent when the funding digest changes at the same total',async()=>{
 const f=handlerFixture();
 const stale=await f.invoke({commercialConsent:{digest:'prior-funding-version',customerTotalMinor:3750000}});
 assert.equal(stale.statusCode,409,stale.body);
 assert.equal(JSON.parse(stale.body).code,'COMMERCIAL_CONSENT_REQUIRED');
 assert.equal(f.writes.length,0);
 const accepted=await f.invoke();
 assert.equal(accepted.statusCode,201,accepted.body);
 assert.equal(f.writes.length,1);
});

test('buy-get preview and checkout price the same free unit and commit usage only on confirmation',async t=>{
 const old=process.env.OFFERS_BUY_GET_ENABLED;
 process.env.OFFERS_BUY_GET_ENABLED='true';
 t.after(()=>old===undefined?delete process.env.OFFERS_BUY_GET_ENABLED:process.env.OFFERS_BUY_GET_ENABLED=old);
 const buyGet={version:1,productId:'one',lineId:'one',buyQuantity:2,freeQuantity:1,maxGroups:1};
 const request={platformDiscountId:undefined,discountId:'m1',discount:1000,
  items:[{id:'one',price:1000,quantity:3}],commercialConsent:{digest:'consented',customerTotalMinor:3000000}};
 const preview=handlerFixture({preview:true,unitAllocation:true,buyGet,totalMinor:3000000});
 const before=await preview.invoke(request);
 assert.equal(before.statusCode,200,before.body);
 assert.equal(preview.writes.length,0);
 const commit=handlerFixture({unitAllocation:true,buyGet,totalMinor:3000000});
 const after=await commit.invoke(request);
 assert.equal(after.statusCode,201,after.body);
 assert.deepEqual(commit.discount().allocation,preview.discount().allocation);
 assert.equal(commit.discount().snapshot.amount,1000000);
 const {order,operations}=commit.writes[0];
 assert.deepEqual(order.commercialPricing.goodsDiscountAllocation.groups.map(g=>[g.quantity,g.customerIqd]),
  [[2,1000],[1,0]]);
 assert.equal(operations.find(op=>op.Update?.TableName==='WhizzMerchants_Discounts').Update.ExpressionAttributeValues[':next'],1);
});

test('buy-get checkout does not commit when disabled, below the minimum, or for another configuration',async t=>{
 const old=process.env.OFFERS_BUY_GET_ENABLED;
 t.after(()=>old===undefined?delete process.env.OFFERS_BUY_GET_ENABLED:process.env.OFFERS_BUY_GET_ENABLED=old);
 const terms={version:1,productId:'one',lineId:'one',buyQuantity:2,freeQuantity:1,maxGroups:1};
 const cases=[
  {enabled:false,terms,quantity:3,code:'OFFER_BUY_GET_UNAVAILABLE'},
  {enabled:true,terms,quantity:2,code:'OFFER_NO_SAVINGS'},
  {enabled:true,terms:{...terms,lineId:'CONFIG#'+'a'.repeat(64)},quantity:3,code:'OFFER_NO_SAVINGS'},
 ];
 for(const {enabled,terms:buyGet,quantity,code} of cases){
  process.env.OFFERS_BUY_GET_ENABLED=String(enabled);
  const f=handlerFixture({unitAllocation:true,buyGet,
   catalogLines:[{productId:'one',quantity,unitPrice:{minorAmount:1000000}}]});
  const result=await f.invoke({platformDiscountId:undefined,discountId:'m1',discount:1000,
   items:[{id:'one',price:1000,quantity}],commercialConsent:{digest:'consented',customerTotalMinor:3000000}});
  assert.equal(result.statusCode,409,result.body);
  assert.equal(JSON.parse(result.body).message,code);
  assert.equal(f.writes.length,0);
 }
});
