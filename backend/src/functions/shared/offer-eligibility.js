'use strict';
const {GetCommand,ScanCommand}=require('@aws-sdk/lib-dynamodb');
const {checkoutTables}=require('../create-order/quote-runtime/checkoutTables');
const tables=checkoutTables(process.env);
const TABLE=tables.journey;
const fail=code=>{throw Object.assign(Error(code),{statusCode:409,status:409});};
const read=async(db,Key)=>(await db.send(new GetCommand({TableName:TABLE,Key,ConsistentRead:true}))).Item;
async function history(db,sub,userId){let cursor,count=0,lastAt=0,uses={};for(let n=0;n<100;n++){
 const r=await db.send(new ScanCommand({TableName:tables.orders,ConsistentRead:true,Select:'SPECIFIC_ATTRIBUTES',ExclusiveStartKey:cursor,FilterExpression:'userSub = :sub OR userId = :uid',ExpressionAttributeValues:{':sub':sub,':uid':userId||sub},ProjectionExpression:'orderId,createdAt,discountId,promoCode,offerSnapshot,offerUsageRelease'}));
 for(const o of r.Items||[]){if(o.offerUsageRelease?.schemaVersion===1&&o.offerUsageRelease.policy==='BEFORE_MERCHANT_ACCEPTANCE')continue;count++;lastAt=Math.max(lastAt,Date.parse(o.createdAt)||0);for(const key of [o.discountId&&'id:'+o.discountId,o.promoCode&&'code:'+o.promoCode,o.offerSnapshot?.source==='PLATFORM'&&'platform-id:'+o.offerSnapshot.discountId].filter(Boolean))uses[key]=(uses[key]||0)+1;}
 cursor=r.LastEvaluatedKey;if(!cursor)return {count,lastAt,uses};
 }fail('OFFER_HISTORY_UNAVAILABLE');}
// Read all relevant orders for the account. The checkout account-order write
// fences the eligibility read against concurrent orders, including regular orders.
async function matchesOrganizationAudience(db, identity, branchId, audience, now) {
 const organizations = new Map();
 const organizationFor = id => {
  if (typeof id !== 'string' || !id) fail('OFFER_HISTORY_UNAVAILABLE');
  if (!organizations.has(id)) {
   organizations.set(id, db.send(new GetCommand({
    TableName: tables.branches, Key: {businessId: id}, ConsistentRead: true,
   })).then(({Item}) => {
    if (Item?.businessId !== id || typeof Item.organizationId !== 'string' ||
        !Item.organizationId) fail('OFFER_HISTORY_UNAVAILABLE');
    return Item.organizationId;
   }));
  }
  return organizations.get(id);
 };
 const organizationId = await organizationFor(branchId);
 const completed = new Map();
 const day = 24 * 60 * 60 * 1000;
 let cursor;
 for (let page = 0; page < 100; page++) {
  const response = await db.send(new ScanCommand({
   TableName: tables.orders,
   ConsistentRead: true,
   Select: 'SPECIFIC_ATTRIBUTES',
   ExclusiveStartKey: cursor,
   FilterExpression: 'userSub = :sub OR userId = :uid',
   ExpressionAttributeValues: {':sub': identity.sub, ':uid': identity.userId || identity.sub},
   ProjectionExpression: 'orderId,storeId,businessId,offerUsageRelease,deliveredAt,#orderStatus',
   ExpressionAttributeNames: {'#orderStatus':'status'},
  }));
  for (const order of response.Items || []) {
   if (order.offerUsageRelease?.schemaVersion === 1 &&
       order.offerUsageRelease.policy === 'BEFORE_MERCHANT_ACCEPTANCE') continue;
   if (audience !== 'first' && order.deliveredAt == null &&
       !['delivered','completed','returned'].includes(String(order.status).toLowerCase())) continue;
   if (await organizationFor(order.storeId || order.businessId) !== organizationId) continue;
   if (audience === 'first') return false;
   const deliveredAt = Date.parse(order.deliveredAt);
   if (!order.orderId || !Number.isFinite(deliveredAt) || deliveredAt > now)
    fail('OFFER_HISTORY_UNAVAILABLE');
   if (completed.has(order.orderId) && completed.get(order.orderId) !== deliveredAt)
    fail('OFFER_HISTORY_UNAVAILABLE');
   completed.set(order.orderId, deliveredAt);
  }
  cursor = response.LastEvaluatedKey;
  if (!cursor) {
   if (audience === 'first') return true;
   if (audience === 'returning_v1') return completed.size > 0;
   const dates = [...completed.values()];
   if (audience === 'frequent_v1') return dates.filter(date => now - date <= 30 * day).length >= 3;
   return dates.length > 0 && now - Math.max(...dates) >= 60 * day;
  }
 }
 fail('OFFER_HISTORY_UNAVAILABLE');
}
async function customerState(db,identity){if(!identity?.sub)return null;const key={pk:'USER#'+identity.sub,sk:'ORDERS'},stored=await read(db,key);let pending;return {key,stored,history:()=>pending ||= history(db,identity.sub,identity.userId),getCount:async()=>stored?.count??(await (pending ||= history(db,identity.sub,identity.userId))).count};}
function putCount(key,stored,count,extra={}){return {Put:{TableName:TABLE,Item:{...key,count,...extra,version:(stored?.version||0)+1},ConditionExpression:stored?'#v=:v':'attribute_not_exists(pk)',...(stored?{ExpressionAttributeNames:{'#v':'version'},ExpressionAttributeValues:{':v':stored.version}}:{})}};}
async function orderOperation(state){if(!state)return null;return putCount(state.key,state.stored,await state.getCount()+1,{lastAt:Date.now()});}
async function eligibility(db,raw,{identity,customer,regionIds=[],branchId,source='platform',preview=false}={}){
 const signedIn=!!identity?.sub,segments=raw.customerSegments||['all'];
 const firstOrder=raw.firstOrderOnly===true||['first-order','first_order'].includes(raw.campaignType);
 const newCustomer=['new-customer','new_customer'].includes(raw.campaignType);
 if(!Array.isArray(segments)||segments.some(s=>!['all','registered','guests','new','returning','vip','inactive'].includes(s)))fail('OFFER_AUDIENCE_UNSUPPORTED');
 if(raw.targetSegments?.length||raw.occasions?.length)fail('OFFER_AUDIENCE_UNSUPPORTED');
 if(raw.customerIds?.length&&(!signedIn||!raw.customerIds.includes(identity.userId)&&!raw.customerIds.includes(identity.sub)))fail('OFFER_NOT_ELIGIBLE');
 const merchants=raw.targetRestaurants?.length?raw.targetRestaurants:raw.allowedBusinessIds?.length?raw.allowedBusinessIds:raw.businessIds?.length?raw.businessIds:raw.businessId?[raw.businessId]:[];
 if(!Array.isArray(merchants)||raw.applicableToAll===false&&!merchants.length&&!raw.targetRegionIds?.length&&!raw.customerIds?.length&&!firstOrder&&!newCustomer&&!segments.some(s=>s!=='all'))fail('OFFER_MERCHANT_UNSUPPORTED');
 if(branchId&&merchants.length&&!merchants.includes(branchId))fail('OFFER_WRONG_MERCHANT');
 const regions=raw.targetRegionIds??[];
 const excluded=raw.excludedRegionIds??[];
 const validRegions=list=>Array.isArray(list)&&list.every(id=>typeof id==='string'&&id.trim()&&id.length<=150);
 if(!validRegions(regions)||!validRegions(excluded))fail('OFFER_REGION_UNSUPPORTED');
 if((regions.length||excluded.length)&&!regionIds.length)fail('OFFER_WRONG_REGION');
 if(excluded.some(id=>regionIds.includes(id))||
    (regions.length&&!regions.some(id=>regionIds.includes(id))))fail('OFFER_WRONG_REGION');
 if(!regions.length&&(raw.targetLocation||raw.target&&!['all','All regions','All Customers'].includes(raw.target)))fail('OFFER_REGION_UNSUPPORTED');
 let count;const orders=async()=>count??=(customer?await customer.getCount():0);
 let audience=!segments.length||segments.includes('all')||segments.includes(signedIn?'registered':'guests');
 if(signedIn&&!audience){for(const s of segments){if(s==='returning'&&await orders()>0)audience=true;
 if(s==='new'){const joined=Date.parse(identity.profile?.createdAt);if(Number.isFinite(joined)&&Date.now()>=joined&&Date.now()-joined<7*86400000)audience=true;}
 if(s==='vip'&&identity.profile?.isVip===true)audience=true;
 if(s==='inactive'&&await orders()>0){const last=customer.stored?.historyRequired?(await customer.history()).lastAt:customer.stored?.lastAt??(await customer.history()).lastAt;if(last>0&&Date.now()-last>=30*86400000)audience=true;}}
 }
 if(!audience)fail('OFFER_NOT_ELIGIBLE');
 if(newCustomer){const joined=Date.parse(identity?.profile?.createdAt);if(!signedIn||!Number.isFinite(joined)||Date.now()<joined||Date.now()-joined>=7*86400000)fail('OFFER_NOT_ELIGIBLE');}
 if (raw.firstOrderScope !== undefined && (source !== 'merchant' ||
     raw.firstOrderScope !== 'organization' || !firstOrder)) fail('OFFER_AUDIENCE_UNSUPPORTED');
 if (firstOrder && (!signedIn || (raw.firstOrderScope === 'organization'
  ? !customer || !await matchesOrganizationAudience(db, identity, branchId, 'first', Date.now())
  : await orders() !== 0))) fail('OFFER_FIRST_ORDER_ONLY');
 if (raw.merchantAudience !== undefined) {
  if (source !== 'merchant' || firstOrder ||
      !['returning_v1','frequent_v1','lapsed_v1'].includes(raw.merchantAudience)) fail('OFFER_AUDIENCE_UNSUPPORTED');
  if (!signedIn || !customer ||
      !await matchesOrganizationAudience(db, identity, branchId, raw.merchantAudience, Date.now()))
   fail('OFFER_NOT_ELIGIBLE');
 }
 const limit=raw.singleUse?1:raw.perCustomerLimit;
 if(limit!=null&&(!Number.isSafeInteger(limit)||limit<1))fail('OFFER_CUSTOMER_LIMIT_UNSUPPORTED');
 let redemption=null;
 if(signedIn&&(!preview||limit)){const key={pk:'USER#'+identity.sub,sk:'OFFER#'+source+'#'+raw.discountId},stored=await read(db,key);const uses=stored?null:(await customer.history()).uses;const used=stored?.count??(source==='merchant'?uses['id:'+raw.discountId]??0:uses['platform-id:'+raw.discountId]??(raw.code?uses['code:'+raw.code]:0)??0);
 if(limit&&used>=limit)fail('OFFER_ALREADY_USED');redemption=putCount(key,stored,used+1);
 }else if(!signedIn&&(limit||firstOrder))fail('OFFER_LOGIN_REQUIRED');
 return {redemption,merchants};
}
async function regionAncestors(db, regionId) {
 const chain = [];
 for (let depth = 0; regionId && depth < 8; depth++) {
  if (typeof regionId !== 'string' || chain.includes(regionId)) return [];
  const response = await db.send(new GetCommand({
   TableName: tables.regions, Key: {regionId}, ConsistentRead: true,
  }));
  const region = response.Item;
  if (region?.regionId !== regionId) return [];
  chain.push(regionId);
  regionId = Number(region.level) === 0 && ['ROOT','root'].includes(region.parent_id)
   ? undefined : region.parent_id;
 }
 // A partial chain cannot establish that no excluded ancestor applies.
 return regionId ? [] : chain;
}
function merchantOfferRegions(addressRegions, quotedRegionId) {
 // The first element is the saved address region, followed by its ancestors.
 // A quote from a neighboring region cannot qualify an address for a campaign.
 return quotedRegionId && addressRegions[0] === quotedRegionId
  ? addressRegions
  : [];
}
function catalogItems(catalog) {
 return catalog.lines.map(line => {
  let categoryId = null;
  if (catalog.categoryByProduct) {
   if (Object.hasOwn(catalog.categoryByProduct, line.productId)) {
    categoryId = catalog.categoryByProduct[line.productId];
   }
  } else {
   // Compatibility for callers using the previous server pricing result.
   const check = catalog.conditions.find(row => row.ConditionCheck?.Key?.productId === line.productId)?.ConditionCheck;
   const key = Object.entries(check?.ExpressionAttributeNames || {})
    .find(([, field]) => field === 'categoryId')?.[0];
   if (key) categoryId = check.ExpressionAttributeValues[':' + key.slice(1)];
  }
  return {
   itemId: line.productId,
   ...(line.lineId ? {lineId: line.lineId} : {}),
   categoryId,
   price: line.unitPrice.minorAmount,
   ...(line.optionPrices?.some(option=>option.unitChargeMinor>0)?{hasPaidOptions:true}:{}),
   quantity: line.quantity,
  };
 });
}
module.exports={TABLE,read,history,customerState,orderOperation,eligibility,regionAncestors,merchantOfferRegions,catalogItems,fail};
