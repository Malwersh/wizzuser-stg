'use strict';

const {createHash} = require('node:crypto');
const {GetCommand, PutCommand} = require('@aws-sdk/lib-dynamodb');
const {validateBatch, baghdadDay} = require('./recommendation-events');

let verifier;
async function verifyOwner(headers) {
 const auth = Object.entries(headers || {}).find(([name]) => name.toLowerCase() === 'authorization')?.[1];
 if (typeof auth !== 'string' || !auth.startsWith('Bearer ') || auth.length > 8192) return null;
 verifier ??= require('aws-jwt-verify').CognitoJwtVerifier.create({
  userPoolId: process.env.USER_POOL_ID,
  clientId: process.env.USER_POOL_CLIENT_ID,
  tokenUse: 'access',
 });
 return (await verifier.verify(auth.slice(7))).sub;
}

async function collectPurchase({db,table,ordersTable,key,event,branchId,owner=verifyOwner,now=Date.now()}) {
 if (!table || !ordersTable || !/^[A-Za-z0-9_-]{43}$/.test(key ?? '')) return 404;
 if (event.isBase64Encoded || typeof event.body !== 'string' || Buffer.byteLength(event.body)>24000) return 400;
 let input, placement;
 try {
  input=JSON.parse(event.body);
  if (!input || Object.keys(input).length!==6 ||
      typeof input.orderId!=='string' || !/^[-\w]{1,128}$/.test(input.orderId) ||
      !Number.isSafeInteger(input.lineIndex) || input.lineIndex<0 || input.lineIndex>499) return 400;
  // Reuse validation and the event key for the original add. This endpoint never writes an add.
  placement=validateBatch({...event,body:JSON.stringify({
   receipt:input.receipt,
   events:[{
    action:'cartAdd',sectionId:input.sectionId,productId:input.productId,
    rank:input.rank,occurredAt:new Date(now).toISOString(),
   }],
  })},branchId,key,now)[0];
 } catch {return 400;}
 let subject;
 try {subject=await owner(event.headers);} catch {return 401;}
 if (typeof subject!=='string' || !subject) return 401;
 const signal=AbortSignal.timeout(1800);
 try {
  const {Item:order}=await db.send(new GetCommand({
   TableName:ordersTable,Key:{PK:'ORDER#'+input.orderId,SK:'META'},ConsistentRead:true,
   ProjectionExpression:'userSub,storeId,createdAt,#lines,#st',
   ExpressionAttributeNames:{'#lines':'items','#st':'status'},
  }),{abortSignal:signal});
  if (!order || order.userSub!==subject || order.storeId!==branchId) return 404;
  const created=Date.parse(order.createdAt);
  const line=order.items?.[input.lineIndex];
  if (!Number.isFinite(created) || created>now || now-created>5*60000 ||
      ['cancelled','canceled','rejected'].includes(order.status) ||
      line?.itemId!==placement.productId || !Number.isSafeInteger(line.quantity) || line.quantity<1) return 422;
  // Validate again at order creation, to rule out a recommendation issued after checkout.
  try {
   validateBatch({...event,body:JSON.stringify({receipt:input.receipt,events:[{
    action:'cartAdd',sectionId:input.sectionId,productId:input.productId,
    rank:input.rank,occurredAt:order.createdAt,
   }]})},branchId,key,created);
  } catch {return 422;}

  const {Item:add}=await db.send(new GetCommand({
   TableName:table,Key:{pk:placement.pk,sk:placement.sk},ConsistentRead:true,
   ProjectionExpression:'kind, receivedAt, recommendationEventExpiresAt',
  }),{abortSignal:signal});
  const added=Date.parse(add?.receivedAt);
  if (!add) return 409;
  if (add.kind!=='STORE_RECOMMENDATION_EVENT' || !Number.isFinite(added) ||
      added>created || add.recommendationEventExpiresAt*1000<=now) return 422;

  const purchase={
   ...placement,
   pk:'RECOMMENDATION_EVENTS#'+baghdadDay.format(created),
   sk:'PURCHASE#'+createHash('sha256').update(input.orderId).digest('base64url'),
   action:'purchase',
   ...(typeof line.lineId==='string' && /^[-\w]{1,128}$/.test(line.lineId) ?
    {purchaseOrderRef:{orderId:input.orderId,lineId:line.lineId}} : {}),
   occurredAt:new Date(created).toISOString(),
  };
  try {
   await db.send(new PutCommand({
    TableName:table,Item:purchase,ConditionExpression:'attribute_not_exists(pk)',
   }),{abortSignal:signal});
  } catch (error) {
   if(error.name!=='ConditionalCheckFailedException') throw error;
  }
  return 204;
 } catch {return 503;}
}

module.exports={collectPurchase};
