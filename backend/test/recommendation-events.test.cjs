const {test} = require('node:test');
const assert = require('node:assert/strict');
const {issueReceipt,collect} = require('../src/functions/get-business-products/recommendation-events');
const now=Date.UTC(2026,11,30,20,59,59);
const key=Buffer.alloc(32,49).toString('base64url'), session='a'.repeat(32);
const feed={
 requestId:'server-request',branchId:'branch',policyVersion:4,rankingVersion:1,
 sections:[{sectionId:'value',items:[{productId:'product',rank:2}]}],
};
const impression={action:'impression',sectionId:'value',productId:'product',rank:2,occurredAt:new Date(now+1100).toISOString()};
const receipt=issueReceipt(feed,session,key,now);
const args=(events=[impression],token=receipt,device=session)=>({
 key,table:'staff',branchId:'branch',now:now+1500,
 event:{headers:{'X-Wizz-Recommendation-Session':device},body:JSON.stringify({events,receipt:token})},
});

test('receipt binds session, branch, placement, rank and expiry',async()=>{
 for (const scenario of [
  args([impression],receipt,'b'.repeat(32)),
  {...args(),branchId:'other'}, {...args(),now:now+31*60000},
  args([{...impression,productId:'forged'}]), args([{...impression,rank:1}]),
  args([{...impression,userId:'injected'}]), args([impression],receipt+'x'),
 ]) {
  assert.equal(await collect({...scenario,db:{send:assert.fail}}),400);
 }
 assert.equal(await collect({...args(),key:undefined,db:{send:assert.fail}}),404);
});

test('events deduplicate over retries across midnight, exclude identifying transport data and expire',async()=>{
 const stored=new Map();
 const db={send:async command=>{
  const {Item:item,ConditionExpression}=command.input;
  assert.equal(ConditionExpression,'attribute_not_exists(pk)');
  assert.equal(item.pk,'RECOMMENDATION_EVENTS#2026-12-30');
  if(stored.has(item.sk))throw Object.assign(Error(),{name:'ConditionalCheckFailedException'});
  stored.set(item.sk,item);
 }};
 const request=args([impression,{...impression,action:'click'},{...impression,action:'cartAdd'},{...impression,action:'cartRemove'}]);
 assert.equal(await collect({...request,db}),204);
 assert.equal(await collect({...request,db}),204);
 assert.equal(stored.size,4);
 assert.equal([...stored.values()].filter(row=>row.action==='cartRemove').length,1);
 assert.equal([...stored.values()].filter(row=>row.action==='cartAdd').length,1);
 assert.equal(await collect({...args([{...impression,action:'purchase'}]),db}),400);
 const item=[...stored.values()][0];
 assert.equal(item.recommendationEventExpiresAt,Math.floor(request.now/1000)+30*86400);
 assert.equal(Object.hasOwn(item,'session'),false);
 assert.equal(Object.hasOwn(item,'receipt'),false);
 assert.equal(Object.hasOwn(item,'userId'),false);
});
