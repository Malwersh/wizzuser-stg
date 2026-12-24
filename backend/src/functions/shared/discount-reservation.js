'use strict';
const {isDeepStrictEqual}=require('node:util');
const { GetCommand, QueryCommand } = require('@aws-sdk/lib-dynamodb');
const {normalizeDiscount, normalizePlatformPromo, validateDiscount, validatePlatformPromo, calculateCheckoutDiscountAmount} = require('./discount-engine');
const {planBuyGet}=require('./buy-get-benefit');
const {validVersion}=require('./campaign-version');
const {eligibility,catalogItems}=require('./offer-eligibility');
const {createStagingOrderGoodsPricing,planCappedUnitDiscount,planMealBundle}=require('../create-order/quote-runtime/orderGoodsPricing');
const fail = (code='DISCOUNT_UNAVAILABLE') => {throw Object.assign(Error(code), {statusCode:409});};
const {checkoutTables}=require('../create-order/quote-runtime/checkoutTables');
const tables=checkoutTables(process.env);
const production=tables.orders==='wizz-production-Orders';
const merchantTable=production?tables.merchantDiscounts:(process.env.DISCOUNTS_TABLE||tables.merchantDiscounts);
const platformTable=production?tables.platformDiscounts:(process.env.PLATFORM_DISCOUNTS_TABLE||tables.platformDiscounts);
const fields = ['discountId','businessId','code','privateCode','buyGet','gift','mealBundle','unitDiscount','status','isActive','type','discountType','value','discountValue',
 'calculationMode','applicability','applicable_item_ids','applicable_category_ids','conditionalParameters','conditional_parameters',
 'validFrom','validTo','valid_from','valid_to','startDate','endDate','minimumOrderAmount','minimum_order_amount',
 'minOrderAmount','minOrderValue','usageCount','usage_count','usage','currentUsage','usageLimit','usage_limit','limit',
 'version','fundingPolicyId','fundingPolicyVersion','updatedAt','updated_at','funding','merchantShare','platformShare','maxDiscount','maxDiscountAmount',
 'allowedBusinessIds','businessIds','customerIds','firstOrderOnly','firstOrderScope','merchantAudience','perCustomerLimit',
 'isDeleted','deletedAt','deletionStatus','target','targetRestaurants','targetSegments','customerSegments','occasions','singleUse','applicableToAll',
 // Live audience constraints must be pinned even when absent at preview time.
 'targetRegionIds','excludedRegionIds','campaignType','weeklySchedule','selfBudgetIqd','requiresSharedFunding',
 'campaignGroupId','campaignOwnerId','campaignMerchantIqd','campaignPlatformIqd','fundingTermsId'];
// Pin all observed fields plus absence of known constraints: concurrent edits or usage invalidate the order.
function reserve(raw, table, platform) {
 validVersion(raw);
 const names={},values={},conditions=[];
 for(const [i,f] of [...new Set([...fields,...Object.keys(raw)])].entries()) {
  names['#r'+i]=f;
  if(raw[f] === undefined)conditions.push('attribute_not_exists(#r'+i+')');
  else {values[':r'+i]=raw[f];conditions.push('#r'+i+' = :r'+i);}
 }
 const d=platform?normalizePlatformPromo(raw):normalizeDiscount(raw);
 const count=d.usageCount;
 if(!Number.isSafeInteger(count)||count<0||count>=Number.MAX_SAFE_INTEGER)fail();
 const counters=platform?['usage','currentUsage']:['usage_count',...(raw.usageCount!==undefined?['usageCount']:[])];
 values[':next']=count+1;
 const updates=counters.map((f,i)=>{names['#u'+i]=f;return '#u'+i+'=:next';});
 const condition=conditions.join(' AND '); if(Buffer.byteLength(condition)>3900)fail();
 return {Update:{TableName:table,Key:{discountId:raw.discountId},UpdateExpression:'SET '+updates.join(', '),
  ConditionExpression:condition,ExpressionAttributeNames:names,ExpressionAttributeValues:values}};
}
async function readPromo(db,code) {
 if(typeof code!=='string'||!code.trim()||code.length>80)fail();
 const matches=await db.send(new QueryCommand({TableName:platformTable,IndexName:'code-index',
  KeyConditionExpression:'#c=:c',ExpressionAttributeNames:{'#c':'code'},ExpressionAttributeValues:{':c':code.trim()},Limit:2}));
 if(matches.LastEvaluatedKey||matches.Items?.length!==1||!matches.Items[0].discountId)fail();
 const raw=(await db.send(new GetCommand({TableName:platformTable,Key:{discountId:matches.Items[0].discountId},ConsistentRead:true}))).Item;
 if(!raw||raw.code!==code.trim())fail(); return raw;
}
function unitWeights(items, discount) {
 return items.map(item => ({
  lineId: item.lineId ?? item.itemId ?? item.id,
  unitWeightMinor: discount?.calculationMode === 'perItem'
   ? calculateCheckoutDiscountAmount(discount, item.price, [{...item, quantity:1}], 0)
   : item.price,
 }));
}
async function groupUsage(db, raw, identity, allocationFingerprint) {
 if(raw.campaignGroupId===undefined)return null;
 if(process.env.OFFERS_MULTI_BRANCH_CAMPAIGNS_ENABLED!=='true'||
    production||!allocationFingerprint||
    !/^[a-f0-9]{40}$/.test(raw.campaignGroupId)||!/^[-\w]{1,150}$/.test(raw.campaignOwnerId))
  fail('CAMPAIGN_UNAVAILABLE');
 if(!identity?.sub)fail('OFFER_LOGIN_REQUIRED');
 const groupKey={pk:'OFFER_CAMPAIGN_OWNER#'+raw.campaignOwnerId,sk:'CAMPAIGN#'+raw.campaignGroupId};
 const key={pk:'CAMPAIGN#'+raw.campaignGroupId,sk:'ORDERS'};
 const [groupResponse, countResponse]=await Promise.all([
  db.send(new GetCommand({TableName:tables.platform,Key:groupKey,ConsistentRead:true})),
  db.send(new GetCommand({TableName:tables.journey,Key:key,ConsistentRead:true})),
 ]);
 const group=groupResponse.Item, counter=countResponse.Item;
 const branch=group?.branches?.find(entry=>entry.businessId===raw.businessId&&entry.discountId===raw.discountId);
 if(!branch||group.ownerId!==raw.campaignOwnerId||group.id!==raw.campaignGroupId||
    group.merchantAudience!==raw.merchantAudience||group.privateCode!==raw.privateCode||
    group.perCustomerLimit!==(raw.perCustomerLimit??null)||
    (group.minimumOrderAmount??0)!==(raw.minimumOrderAmount??0)||
    (group.firstOrderAtOrganization===true)!==(raw.firstOrderScope==='organization' && raw.firstOrderOnly===true)||
    !isDeepStrictEqual(branch.buyGet,raw.buyGet)||
    !isDeepStrictEqual(group.unitDiscount,raw.unitDiscount)||
    (group.unitDiscount!==undefined&&(group.value!==raw.value||group.maxDiscountIqd!==raw.maxDiscountAmount||
      !isDeepStrictEqual(branch.itemIds,raw.applicable_item_ids)))||
    ((group.buyGet!==undefined)!==(branch.buyGet!==undefined))||
    (branch.buyGet!==undefined&&(!branch.buyGet||group.buyGet?.maxGroups!==branch.buyGet.maxGroups||
      branch.platformIqd!==0))||
    branch.merchantIqd!==raw.campaignMerchantIqd||branch.platformIqd!==raw.campaignPlatformIqd||
    (counter&&(!Number.isSafeInteger(counter.version)||counter.version<1||counter.version>=Number.MAX_SAFE_INTEGER||
      !Number.isSafeInteger(counter.count)||counter.count<0||counter.count>=Number.MAX_SAFE_INTEGER)))
  fail('CAMPAIGN_UNAVAILABLE');
 const count=counter?.count??0;
 if(group.usageLimit!==null&&(!Number.isSafeInteger(group.usageLimit)||count>=group.usageLimit))
  fail('OFFER_EXHAUSTED');
 return {groupId:group.id,operations:[
  {ConditionCheck:{TableName:tables.platform,Key:groupKey,
   ConditionExpression:'#v=:v AND branches=:branches AND usageLimit=:usageLimit AND perCustomerLimit=:perCustomerLimit'+
    (group.minimumOrderAmount==null?' AND attribute_not_exists(minimumOrderAmount)':' AND minimumOrderAmount=:minimumOrderAmount')+
    (group.firstOrderAtOrganization===true?' AND firstOrderAtOrganization=:firstOrder':' AND attribute_not_exists(firstOrderAtOrganization)')+
    (group.merchantAudience?' AND merchantAudience=:audience':' AND attribute_not_exists(merchantAudience)')+
    (group.privateCode?' AND privateCode=:privateCode':' AND attribute_not_exists(privateCode)')+
    (group.buyGet?' AND buyGet=:buyGet':' AND attribute_not_exists(buyGet)')+
    (group.unitDiscount?' AND unitDiscount=:unitDiscount AND #value=:value AND maxDiscountIqd=:maxDiscountIqd':' AND attribute_not_exists(unitDiscount)'),
   ExpressionAttributeNames:{'#v':'version',...(group.unitDiscount?{'#value':'value'}:{})},
   ExpressionAttributeValues:{':v':group.version,':branches':group.branches,
    ':usageLimit':group.usageLimit,':perCustomerLimit':group.perCustomerLimit,
    ...(group.minimumOrderAmount==null?{}:{':minimumOrderAmount':group.minimumOrderAmount}),
    ...(group.merchantAudience?{':audience':group.merchantAudience}:{}),
    ...(group.privateCode?{':privateCode':group.privateCode}:{}),
    ...(group.buyGet?{':buyGet':group.buyGet}:{}),
    ...(group.unitDiscount?{':unitDiscount':group.unitDiscount,':value':group.value,':maxDiscountIqd':group.maxDiscountIqd}:{}),
    ...(group.firstOrderAtOrganization===true?{':firstOrder':true}:{})}}},
  {Put:{TableName:tables.journey,Item:{...key,count:count+1,version:(counter?.version??0)+1},
   ...(counter?{ConditionExpression:'#v=:v AND #count=:count',ExpressionAttributeNames:{'#v':'version','#count':'count'},
    ExpressionAttributeValues:{':v':counter.version,':count':count}}:{ConditionExpression:'attribute_not_exists(pk)'})}},
 ]};
}

function normalizeMerchantOfferCode(value) {
 if(typeof value!=='string'||value.length>80)return null;
 const code=value.trim().replace(/[٠-٩۰-۹]/g,digit=>{
  const point=digit.charCodeAt(0);
  return String(point-(point>=0x06f0?0x06f0:0x0660));
 });
 return /^[a-zA-Z0-9_-]{1,40}$/.test(code)?code.toUpperCase():null;
}

async function findMerchantOfferByCode(db, branchId, code) {
 const normalized = normalizeMerchantOfferCode(code);
 if(!normalized || typeof branchId!=='string' || !branchId)fail();
 let cursor, match;
 for(let page=0;page<20;page++){
  const result=await db.send(new QueryCommand({
   TableName:merchantTable,IndexName:'BusinessIdIndex',Limit:50,
   KeyConditionExpression:'#branch = :branch',
   ExpressionAttributeNames:{'#branch':'businessId'},
   ExpressionAttributeValues:{':branch':branchId},
   ...(cursor?{ExclusiveStartKey:cursor}:{})
  }));
  for(const candidate of result.Items||[]){
   const {Item:current}=await db.send(new GetCommand({
    TableName:merchantTable,Key:{discountId:candidate.discountId},ConsistentRead:true
   }));
   if(!current||current.businessId!==branchId||current.isDeleted===true||
      current.deletedAt!=null||current.deletionStatus!=null||
      normalizeMerchantOfferCode(current.privateCode)!==normalized)continue;
   if(match && match!==current.discountId)fail();
   match=current.discountId;
  }
  cursor=result.LastEvaluatedKey;
  if(!cursor){
   if(!match)fail();
   return match;
  }
 }
 fail();
}

function buyGetPlan(raw, discount, eligibleItems, allocationFingerprint, platform) {
 const terms=raw.buyGet;
 if(terms===undefined)return null;
 if(platform||production||process.env.OFFERS_BUY_GET_ENABLED!=='true'||!allocationFingerprint||
    !terms||terms.version!==1||discount.type!=='fixedAmount'||discount.calculationMode==='perItem'||
    discount.applicability!=='specificItems'||discount.applicable_item_ids.length!==1||
    discount.applicable_item_ids[0]!==terms.productId||
    typeof terms.lineId!=='string'||
    (terms.lineId!==terms.productId&&!/^CONFIG#[a-f0-9]{64}$/.test(terms.lineId))||
    discount.maxDiscountAmount!=null||discount.maxDiscount!=null)fail('OFFER_BUY_GET_UNAVAILABLE');
 const configured=eligibleItems.filter(item=>(item.lineId??item.itemId)===terms.lineId&&!item.hasPaidOptions);
 return planBuyGet(configured.map(item=>({...item,lineId:terms.lineId})),terms);
}

async function resolveDiscount({db,branchId,discountId,merchantOfferCode,promoCode,platformDiscountId,subtotal,items,deliveryFee,identity,customer,regionIds=[],merchantRegionIds,preview=false,orderId,guarded,allocationFingerprint,pricedGoods}) {
 if(discountId&&(promoCode||platformDiscountId))fail();
 const suppliedMerchantCode=merchantOfferCode!=null;
 if(suppliedMerchantCode&&(promoCode||platformDiscountId))fail();
 if(suppliedMerchantCode&&discountId==null){
  if(!preview)fail();
  discountId=await findMerchantOfferByCode(db,branchId,merchantOfferCode);
 }
 if (discountId !== undefined && discountId !== null && (typeof discountId !== 'string' || !/^[A-Za-z0-9_-]{1,150}$/.test(discountId))) fail();
 if(!discountId&&!promoCode&&!platformDiscountId)return {amount:0,operations:[],snapshot:null};
 const platform=!!(promoCode||platformDiscountId);
 if(platformDiscountId&&(typeof platformDiscountId!=='string'||!/^[-\w]{1,150}$/.test(platformDiscountId)))fail();
 const raw=platform?(platformDiscountId?(await db.send(new GetCommand({TableName:platformTable,Key:{discountId:platformDiscountId},ConsistentRead:true}))).Item:await readPromo(db,promoCode)):(await db.send(new GetCommand({TableName:merchantTable,Key:{discountId},ConsistentRead:true}))).Item;
 if(!raw||raw.isDeleted===true||raw.deletedAt!=null||raw.deletionStatus!=null||raw.isActive===false||(!platform&&(raw.discountId!==discountId||raw.businessId!==branchId)))fail();
 const gift=raw.gift;
 if(gift!==undefined&&(
   production||platform||process.env.OFFERS_MERCHANT_GIFT_ENABLED!=='true'||
   process.env.COMMERCIAL_PRICING_MODE!=='REQUIRED'||process.env.FINANCIAL_SETTLEMENT_MODEL!=='FULL_CASH_AT_DELIVERY_V1'||
   !allocationFingerprint||pricedGoods?.fingerprint!==allocationFingerprint||pricedGoods.branchId!==branchId||
   !Number.isSafeInteger(raw.selfBudgetIqd)||raw.selfBudgetIqd<1||raw.campaignGroupId!==undefined||
   raw.buyGet!==undefined||raw.mealBundle!==undefined||raw.requiresSharedFunding===true||raw.fundingPolicyId||
   !gift||Object.keys(gift).sort().join(',')!==(Object.hasOwn(gift,'selectedOptions')
     ? 'minimumPaidIqd,productId,selectedOptions,version' : 'minimumPaidIqd,productId,version')||gift.version!==1||
   typeof gift.productId!=='string'||!/^[-\w]{1,150}$/.test(gift.productId)||
   !Number.isSafeInteger(gift.minimumPaidIqd)||gift.minimumPaidIqd<1||gift.minimumPaidIqd>1_000_000_000
 ))fail('OFFER_GIFT_PREVIEW_ONLY');
 if(platformDiscountId&&promoCode&&raw.code!==promoCode)fail();
 if(!platform&&(raw.privateCode!=null||suppliedMerchantCode)){
  const expected=normalizeMerchantOfferCode(raw.privateCode);
  if(!expected||normalizeMerchantOfferCode(merchantOfferCode)!==expected)fail();
 }
 if(!platform&&!allocationFingerprint){
  if(raw.selfBudgetIqd!==undefined)fail('GOODS_CAMPAIGN_BUDGET_UNAVAILABLE');
  if(raw.requiresSharedFunding===true)fail('DISCOUNT_FUNDING_UNAVAILABLE');
 }
 if(platform&&raw.benefit){
  const result=await require('./platform-benefits').resolve(db,raw,{identity,customer,regionIds,guarded},{branchId,subtotal,items,deliveryFee,preview,orderId});
  if(allocationFingerprint&&result.snapshot?.target==='GOODS'){
   return {...result,allocation:{goodsFingerprint:allocationFingerprint,weights:unitWeights(items)}};
  }
  return result;
 }
 let d;try{d=platform?normalizePlatformPromo(raw):normalizeDiscount(raw);}catch{fail();}
 // Commercial delivery savings require an approved, budgeted delivery policy.
 // A legacy coupon is never authority to fund delivery through goods accounting.
 if(process.env.COMMERCIAL_PRICING_MODE==='REQUIRED'&&d.type==='freeDelivery')
  throw Object.assign(Error('OFFER_DELIVERY_POLICY_REQUIRED'),{statusCode:409});
 if (!['allItems','minimumOrder','specificItems','specificCategories',undefined].includes(d.applicability)) fail();
 if(d.applicability==='specificItems'&&(!Array.isArray(d.applicable_item_ids)||!d.applicable_item_ids.length))fail();
 if(d.applicability==='specificCategories'&&(!Array.isArray(d.applicable_category_ids)||!d.applicable_category_ids.length))fail();
 const validation=platform?validatePlatformPromo(d,subtotal):validateDiscount(d,subtotal);
 if(!validation.valid){const codes={'Discount is not active':'OFFER_PAUSED','Discount is not valid yet':'OFFER_NOT_STARTED','Discount has expired':'OFFER_EXPIRED','Discount usage limit reached':'OFFER_EXHAUSTED'};fail(validation.code||codes[validation.message]||(validation.message?.startsWith('Order must be at least')?'OFFER_MINIMUM_ORDER':'DISCOUNT_UNAVAILABLE'));}
 const group=platform?null:await groupUsage(db,raw,identity,allocationFingerprint);
 const eligible=await eligibility(db,group?{...raw,discountId:group.groupId}:raw,
  {identity,customer,regionIds:platform?regionIds:(merchantRegionIds??regionIds),branchId,source:platform?'platform':'merchant',preview});
 if(gift!==undefined){
  if(d.type!=='fixedAmount'||d.calculationMode==='perItem'||d.applicability!=='allItems'||
   raw.maxDiscountAmount!=null||raw.maxDiscount!=null)fail('OFFER_GIFT_UNAVAILABLE');
  const quote=await createStagingOrderGoodsPricing({db}).quoteGift(pricedGoods,gift);
  if(!quote.giftLine||quote.discountMinor<=0)fail('OFFER_NO_SAVINGS');
  const {privateCode:_privateCode,...campaign}=raw;
  return {amount:0,lines:[],campaign,expiresAt:d.validTo?Date.parse(d.validTo):null,merchantGift:quote.giftLine,
   operations:[reserve(raw,merchantTable,false),...(eligible.redemption?[eligible.redemption]:[])],
   allocation:{goodsFingerprint:allocationFingerprint,weights:[]},
   snapshot:{discountId:raw.discountId,source:'MERCHANT',calculationMode:'perItem',type:d.type,target:'GOODS',
    amount:quote.discountMinor,version:raw.version,updatedAt:raw.updatedAt??raw.updated_at??null,provesFunding:false}};
 }
 const eligibleItems=(items||[]).filter(i=>d.applicability==='specificItems'?d.applicable_item_ids.includes(i.itemId||i.id):d.applicability==='specificCategories'?d.applicable_category_ids.includes(i.categoryId):true);
 if(['specificItems','specificCategories'].includes(d.applicability)&&!eligibleItems.length)fail('OFFER_NO_MATCHING_ITEMS');
 if(raw.mealBundle!==undefined){
  if(platform||production||process.env.OFFERS_MEAL_BUNDLE_ENABLED!=='true'||
   process.env.COMMERCIAL_PRICING_MODE!=='REQUIRED'||process.env.FINANCIAL_SETTLEMENT_MODEL!=='FULL_CASH_AT_DELIVERY_V1'||
   !allocationFingerprint||pricedGoods?.fingerprint!==allocationFingerprint||pricedGoods.branchId!==branchId||
   !normalizeMerchantOfferCode(raw.privateCode)||raw.buyGet!==undefined||raw.gift!==undefined||group||
   !Number.isSafeInteger(raw.selfBudgetIqd)||raw.selfBudgetIqd<=0||raw.requiresSharedFunding===true||raw.fundingPolicyId||
   d.type!=='fixedAmount'||d.applicability!=='allItems'||d.calculationMode!=='order'||
   raw.maxDiscountAmount!=null||raw.maxDiscount!=null)fail('OFFER_MEAL_BUNDLE_UNAVAILABLE');
  const plan=planMealBundle(pricedGoods,raw.mealBundle);
  if(!plan.amount)fail('OFFER_NO_SAVINGS');
  if(plan.amount>subtotal)fail('OFFER_MEAL_BUNDLE_UNAVAILABLE');
  const {moneyFromMinor}=require('../create-order/quote-runtime/money');
  const {createOrderGoodsDiscountAllocation}=require('../create-order/quote-runtime/orderGoodsDiscountAllocation');
  const amount=moneyFromMinor(plan.amount);
  const allocation={goodsFingerprint:allocationFingerprint,weights:plan.weights};
  const distribution=createOrderGoodsDiscountAllocation({
   orderId:orderId??'preview',...allocation,basis:'perItem',lines:pricedGoods.lines,
   discount:amount,merchantShare:amount,platformShare:moneyFromMinor(0),
  });
  const savings=new Map();
  for(const unit of distribution.groups){
   savings.set(unit.lineId,(savings.get(unit.lineId)??0)+unit.discountIqd*unit.quantity*1000);
  }
  const lines=catalogItems(pricedGoods).map(item=>{
   const grossFils=item.price*item.quantity,savingsFils=savings.get(item.lineId??item.itemId)??0;
   return {itemId:item.itemId,...(item.lineId?{lineId:item.lineId}:{}),grossFils,savingsFils,netFils:grossFils-savingsFils};
  });
  const {privateCode:_privateCode,...campaign}=raw;
  return {amount:plan.amount,lines,campaign,allocation,expiresAt:d.validTo?Date.parse(d.validTo):null,
   operations:[reserve(raw,merchantTable,false),...(eligible.redemption?[eligible.redemption]:[])],
   snapshot:{discountId:raw.discountId,source:'MERCHANT',calculationMode:'perItem',type:d.type,target:'GOODS',
    amount:plan.amount,version:raw.version??null,updatedAt:raw.updatedAt??raw.updated_at??null,provesFunding:false}};
 }
 if(raw.unitDiscount!=null){
  if(platform||production||process.env.COMMERCIAL_PRICING_MODE!=='REQUIRED'||
   process.env.FINANCIAL_SETTLEMENT_MODEL!=='FULL_CASH_AT_DELIVERY_V1'||!allocationFingerprint||
   pricedGoods?.fingerprint!==allocationFingerprint||pricedGoods.branchId!==branchId||
   (!(Number.isSafeInteger(raw.selfBudgetIqd)&&raw.selfBudgetIqd>0)&&
    raw.requiresSharedFunding!==true&&!raw.fundingPolicyId))
   fail('OFFER_UNIT_DISCOUNT_UNAVAILABLE');
  const plan=planCappedUnitDiscount(pricedGoods,d);
  if(!plan.amount)fail('OFFER_NO_SAVINGS');
  if(plan.amount>subtotal)fail('OFFER_UNIT_DISCOUNT_UNAVAILABLE');
  const {moneyFromMinor}=require('../create-order/quote-runtime/money');
  const {createOrderGoodsDiscountAllocation}=require('../create-order/quote-runtime/orderGoodsDiscountAllocation');
  const amount=moneyFromMinor(plan.amount);
  const allocation={goodsFingerprint:allocationFingerprint,weights:plan.weights};
  const receipt=createOrderGoodsDiscountAllocation({
   orderId:orderId??'preview',...allocation,basis:'perItem',lines:pricedGoods.lines,
   discount:amount,merchantShare:amount,platformShare:moneyFromMinor(0),
  });
  const savings=new Map();
  for(const unit of receipt.groups){
   savings.set(unit.lineId,(savings.get(unit.lineId)??0)+unit.discountIqd*unit.quantity*1000);
  }
  const lines=catalogItems(pricedGoods).map(item=>{
   const grossFils=item.price*item.quantity,savingsFils=savings.get(item.lineId??item.itemId)??0;
   return {itemId:item.itemId,...(item.lineId?{lineId:item.lineId}:{}),grossFils,savingsFils,netFils:grossFils-savingsFils};
  });
  const {privateCode:_privateCode,...campaign}=raw;
  return {amount:plan.amount,lines,campaign,allocation,expiresAt:d.validTo?Date.parse(d.validTo):null,
   operations:[reserve(raw,merchantTable,false),...(eligible.redemption?[eligible.redemption]:[]),...(group?.operations??[])],
   snapshot:{discountId:raw.discountId,source:'MERCHANT',calculationMode:'perItem',type:d.type,target:'GOODS',
    amount:plan.amount,...(group?{campaignGroupId:group.groupId}:{}),version:raw.version??null,updatedAt:raw.updatedAt??raw.updated_at??null,provesFunding:false}};
 }
 const buyGet=buyGetPlan(raw,d,eligibleItems,allocationFingerprint,platform);
 let amount;try{amount=buyGet?.amount??calculateCheckoutDiscountAmount(d,subtotal,items,deliveryFee);}catch{fail();}

 // A zero-saving offer must never consume campaign or customer usage.
 if(amount===0)throw Object.assign(Error('OFFER_NO_SAVINGS'),{statusCode:409});
 if(!Number.isSafeInteger(amount)||amount<0||amount>(d.type==='freeDelivery'?deliveryFee:subtotal))fail();
 const lines=[];let remaining=amount;const basis=eligibleItems.reduce((sum,i)=>sum+i.price*i.quantity,0);
 const buyGetSavings=new Map(buyGet?.weights.map(weight=>[
  weight.lineId, weight.unitWeightMinor*weight.eligibleUnits.quantity,
 ]));
 if(d.type!=='freeDelivery'&&basis>0){for(let n=0;n<eligibleItems.length;n++){
  const i=eligibleItems[n],gross=i.price*i.quantity;
  const saving=buyGet?(buyGetSavings.get(i.lineId??i.itemId)??0):
   d.calculationMode==='perItem'?calculateCheckoutDiscountAmount(d,gross,[i],0):
   n===eligibleItems.length-1?remaining:Number(BigInt(amount)*BigInt(gross)/BigInt(basis));
  remaining-=saving;
  lines.push({itemId:i.itemId||i.id,...(i.lineId?{lineId:i.lineId}:{}),grossFils:gross,savingsFils:saving,netFils:gross-saving});
 }}
 const allocation = allocationFingerprint && d.type !== 'freeDelivery' ? {
  goodsFingerprint: allocationFingerprint,
  weights: buyGet?.weights??unitWeights(eligibleItems, d),
 } : undefined;
 const {privateCode: _privateCode,...visibleCampaign}=raw;
 return {amount,lines,campaign:platform?raw:visibleCampaign,expiresAt:d.validTo?Date.parse(d.validTo):null,operations:[reserve(raw,platform?platformTable:merchantTable,platform),...(eligible.redemption?[eligible.redemption]:[]),...(group?.operations??[])],
  ...(allocation ? { allocation } : {}),
  snapshot:{discountId:raw.discountId,source:platform?'PLATFORM':'MERCHANT',calculationMode:buyGet?'perItem':d.calculationMode||'order',type:d.type,target:d.type==='freeDelivery'?'DELIVERY':'GOODS',
   amount,...(group?{campaignGroupId:group.groupId}:{}),version:raw.version??null,updatedAt:raw.updatedAt??raw.updated_at??null,
   // Explicitly a legacy checkout snapshot, not a commercial funding or settlement proof.
   provesFunding:false}};
}
module.exports={resolveDiscount,readPromo,reserve};
