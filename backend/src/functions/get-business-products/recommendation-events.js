'use strict';

const {createHmac,timingSafeEqual} = require('node:crypto');
const {PutCommand} = require('@aws-sdk/lib-dynamodb');

const baghdadDay = new Intl.DateTimeFormat('en-CA', {
 timeZone:'Asia/Baghdad',year:'numeric',month:'2-digit',day:'2-digit',
});
const sessionPattern = /^[A-Za-z0-9_-]{32}$/;
const keyPattern = /^[A-Za-z0-9_-]{43}$/;
const id = value => typeof value === 'string' && /^[-\w]{1,128}$/.test(value);
const headerSession = headers => Object.entries(headers || {}).find(([name]) =>
 name.toLowerCase() === 'x-wizz-recommendation-session')?.[1];
const sign = (key, purpose, value) => createHmac('sha256', Buffer.from(key,'base64url'))
 .update(purpose).update('\0').update(value).digest('base64url');
const matches = (value, expected) => typeof value === 'string' && keyPattern.test(value) &&
 timingSafeEqual(Buffer.from(value),Buffer.from(expected));
const invalid = () => Object.assign(Error('INVALID_RECOMMENDATION_EVENT'),{status:400});

function issueReceipt(feed, session, key, issuedAt) {
 if (!feed?.sections.length || !sessionPattern.test(session ?? '') || !keyPattern.test(key ?? '')) return null;
 const placements = feed.sections.flatMap(section =>
  section.items.map(item=>[section.sectionId,item.productId,item.rank]));
 const scope = {
  version:1, requestId:feed.requestId, branchId:feed.branchId, issuedAt,
  session:sign(key,'recommendation-session',session),
  policyVersion:feed.policyVersion, rankingVersion:feed.rankingVersion, placements,
 };
 const body = Buffer.from(JSON.stringify(scope)).toString('base64url');
 return body + '.' + sign(key,'recommendation-receipt-v1',body);
}

function validateBatch(event, branchId, key, now) {
 if (event.isBase64Encoded || typeof event.body !== 'string' ||
     Buffer.byteLength(event.body)>24000 || !keyPattern.test(key ?? '')) throw invalid();
 let data;
 try {data=JSON.parse(event.body);} catch {throw invalid();}
 if (!data || Object.keys(data).length!==2 || !Array.isArray(data.events) ||
     !data.events.length || data.events.length>12 || typeof data.receipt!=='string') throw invalid();
 const token=data.receipt.split('.');
 const session=headerSession(event.headers);
 if (token.length!==2 || !sessionPattern.test(session ?? '') ||
     !matches(token[1],sign(key,'recommendation-receipt-v1',token[0]))) throw invalid();
 const scope=JSON.parse(Buffer.from(token[0],'base64url').toString('utf8'));
 if (scope.version!==1 || scope.branchId!==branchId ||
     !matches(scope.session,sign(key,'recommendation-session',session)) ||
     !Number.isSafeInteger(scope.issuedAt) || scope.issuedAt>now || now-scope.issuedAt>30*60000 ||
     !Number.isSafeInteger(scope.policyVersion) || !Number.isSafeInteger(scope.rankingVersion)) throw invalid();
 const placements=new Map(scope.placements.map(([section,product,rank])=>[section+':'+product,rank]));
 return data.events.map(input=>{
  if (!input || Object.keys(input).length!==5 ||
      !['impression','click','cartAdd','cartRemove'].includes(input.action) || !id(input.sectionId) || !id(input.productId) ||
      !Number.isSafeInteger(input.rank) || placements.get(input.sectionId+':'+input.productId)!==input.rank) throw invalid();
  const occurredAt=Date.parse(input.occurredAt);
  if (!Number.isFinite(occurredAt) || occurredAt < scope.issuedAt-60000 || occurredAt > now+60000 ||
      (input.action==='impression' && now-scope.issuedAt<1000)) throw invalid();
  // Use the server-issued local feed day for a stable idempotency key across midnight.
  return {
   pk:'RECOMMENDATION_EVENTS#'+baghdadDay.format(scope.issuedAt),
   sk:[scope.requestId,input.sectionId,input.productId,input.action].join('#'),
   kind:'STORE_RECOMMENDATION_EVENT', schemaVersion:1, surface:'store',
   requestId:scope.requestId, branchId, sectionId:input.sectionId, productId:input.productId,
   rank:input.rank, action:input.action, occurredAt:new Date(occurredAt).toISOString(),
   receivedAt:new Date(now).toISOString(), policyVersion:scope.policyVersion,
   rankingVersion:scope.rankingVersion, strategy:'RuleRanker',
   recommendationEventExpiresAt:Math.floor(now/1000)+30*86400,
  };
 });
}

async function collect({db,table,key,event,branchId,now=Date.now()}) {
 if (!table || !keyPattern.test(key ?? '')) return 404;
 let rows;
 try {rows=validateBatch(event,branchId,key,now);} catch {return 400;}
 try {
  await Promise.all(rows.map(async row=>{
   try {
    await db.send(new PutCommand({
     TableName:table,Item:row,ConditionExpression:'attribute_not_exists(pk)',
    }),{abortSignal:AbortSignal.timeout(1200)});
   } catch (error) {
    if (error.name!=='ConditionalCheckFailedException') throw error;
   }
  }));
  return 204;
 } catch {return 503;}
}

module.exports = {issueReceipt,collect,headerSession,validateBatch,baghdadDay};
