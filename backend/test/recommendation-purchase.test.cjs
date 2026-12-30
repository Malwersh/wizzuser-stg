const {test}=require('node:test');
const assert=require('node:assert/strict');
const {issueReceipt}=require('../src/functions/get-business-products/recommendation-events');
const {collectPurchase}=require('../src/functions/get-business-products/recommendation-purchase');

const now=Date.UTC(2026,11,30,21,0,10);
const key=Buffer.alloc(32,49).toString('base64url');
const session='a'.repeat(32);
const feed={requestId:'request',branchId:'branch',policyVersion:2,rankingVersion:1,
 sections:[{sectionId:'value',items:[{productId:'product',rank:2}]}]};
const receipt=issueReceipt(feed,session,key,now-20000);
const request={orderId:'order',lineIndex:1,receipt,productId:'product',sectionId:'value',rank:2};
const order={userSub:'owner',storeId:'branch',createdAt:new Date(now-8000).toISOString(),
 items:[{itemId:'other',quantity:2},{lineId:'configured-line',itemId:'product',quantity:1}],status:'pending'};
const add={kind:'STORE_RECOMMENDATION_EVENT',receivedAt:new Date(now-14000).toISOString(),
 recommendationEventExpiresAt:Math.floor(now/1000)+1000};
const params=(input=request)=>({now,key,table:'staff',ordersTable:'orders',branchId:'branch',
 event:{headers:{'x-wizz-recommendation-session':session},body:JSON.stringify(input)},owner:async()=> 'owner'});

test('attributes a saved order once across retries and uses order day in Baghdad',async()=>{
 const writes=new Map();
 const db={send:async command=>{
  if(command.input.TableName==='orders'){
   assert.equal(command.input.ConsistentRead,true);
   assert.deepEqual(command.input.Key,{PK:'ORDER#order',SK:'META'});
   return {Item:order};
  }
  if(command.input.Key){
   assert.deepEqual(command.input.Key,{pk:'RECOMMENDATION_EVENTS#2026-12-30',sk:'request#value#product#cartAdd'});
   return {Item:add};
  }
  const row=command.input.Item;
  assert.equal(row.pk,'RECOMMENDATION_EVENTS#2026-12-31');
  assert.equal(command.input.ConditionExpression,'attribute_not_exists(pk)');
  if(writes.has(row.sk))throw Object.assign(Error(),{name:'ConditionalCheckFailedException'});
  writes.set(row.sk,row);
 }};
 assert.equal(await collectPurchase({...params(),db}),204);
 assert.equal(await collectPurchase({...params(),db,now:now+3000}),204);
 assert.equal(writes.size,1);
 const [row]=writes.values();
 assert.equal(row.action,'purchase');
 assert.equal(row.occurredAt,order.createdAt);
 assert.equal(row.productId,'product');
 assert.deepEqual(row.purchaseOrderRef,{orderId:'order',lineId:'configured-line'});
 for(const field of ['receipt','session','userSub','orderId']) assert(!Object.hasOwn(row,field));
});

test('requires ownership, valid prior placement and add, matching branch and order line',async()=>{
 const read=(savedOrder,added=add)=>({send:async command=>{
  assert(command.input.Key,'unexpected analytics write');
  return {Item:command.input.TableName==='orders'?savedOrder:added};
 }});
 for(const [changes, expected] of [
  [{owner:async()=>null,db:{send:assert.fail}},401],
  [{db:read({...order,userSub:'other'})},404],
  [{db:read({...order,storeId:'other'})},404],
  [{db:read(undefined)},404],
  [{db:read({...order,status:'cancelled'})},422],
  [{...params({...request,lineIndex:0}),db:read(order)},422],
  [{...params({...request,receipt:issueReceipt(feed,session,key,now-3000)}),db:read(order)},422],
  [{db:read(order,{...add,receivedAt:new Date(now-1000).toISOString()})},422],
  [{db:read(order,null)},409],
  [{...params({...request,orderId:['order']}),db:{send:assert.fail}},400],
  [{...params({...request,rank:3}),db:{send:assert.fail}},400],
  [{key:'',db:{send:assert.fail}},404],
 ]) assert.equal(await collectPurchase({...params(),...changes}),expected);
});
