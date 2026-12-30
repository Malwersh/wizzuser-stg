const test = require('node:test');
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { runInNewContext } = require('node:vm');

const entry = '../src/functions/get-business-products/index.js';
const rec = require('../src/functions/get-business-products/recommendations');
const mockCommands = {};
for (const kind of ['GetCommand','QueryCommand','BatchGetCommand']) {
  mockCommands[kind] = class { constructor(input) { this.input = input; this.kind = kind; } };
}
const query = {
  pathParameters:{businessId:'b'}, httpMethod:'GET',
  queryStringParameters:{view:'store-recommendations-v1'},
};

function load(env, send) {
  const exports = {};
  runInNewContext(readFileSync(require.resolve(entry),'utf8'), {
    exports, process:{env}, console:{log(){},warn(){},error(){}},
    AbortController, AbortSignal, setTimeout, clearTimeout,
    require:name => {
      if (name === './recommendations') return rec;
      if (name === './recommendation-events') return require('../src/functions/get-business-products/recommendation-events');
      if (name === '@aws-sdk/client-dynamodb') return { DynamoDBClient: class {} };
      return { ...mockCommands, DynamoDBDocumentClient:{from:() => ({send})} };
    },
  });
  return exports.handler;
}

test('opt-out and failed policy reads return no recommendations without reading catalog', async () => {
  const disabled = await load({}, () => assert.fail('unexpected read'))(query);
  assert.equal(disabled.headers['Cache-Control'],'no-store');
  assert.equal(JSON.parse(disabled.body).recommendations,null);
  let failedReads = 0;
  const handler = load({STORE_RECOMMENDATIONS_V9:'true', DISCOVERY_TABLE:'Staff', RECOMMENDATION_BUSINESSES_TABLE:'Businesses'}, async () => {
    failedReads++;
    throw new Error();
  });
  assert.equal(JSON.parse((await handler(query)).body).recommendations,null);
  assert.equal(failedReads,1);
});

test('atomic published policy, current menu and live stock drive the public store view', async () => {
  const product = (id, price) => ({
    businessId:'b', productId:id, name:id, categoryId:'c', price, isAvailable:true,
    publishedCategory:{categoryId:'c', businessId:'b', isActive:true},
  });
  const products = [product('a',5000), product('b',5100), product('c',2000)];
  const policy = {
    branches:['b'], enabled:true, sections:['value'], maxValueIqd:6000,
  };
  const env = {STORE_RECOMMENDATIONS_V9:'true', DISCOVERY_TABLE:'Staff', RECOMMENDATION_BUSINESSES_TABLE:'Businesses'};
  const handler = load(env, async ({kind,input}) => {
    if (input.Key?.sk === 'RECOMMENDATIONS#CURRENT') {
      return {Item:{version:5,draft:{enabled:false},published:{revision:4,policy}}};
    }
    if (input.TableName === 'Businesses') return {Item:{businessId:'b',status:'approved',isActive:true}};
    if (input.Key?.sk === 'MENU_VERSION#ACTIVE') return {Item:{publishedVersion:'v1'}};
    if (kind === 'QueryCommand') return {Items:products.map(product => ({product}))};
    if (kind === 'BatchGetCommand') return {Responses: {
      WhizzMerchants_Products: products.map(p => ({...p, stock:p.productId === 'c' ? 0 : 1})),
    }};
    return {};
  });
  const result = JSON.parse((await handler(query)).body).recommendations;
  assert.equal(result.policyVersion,4);
  assert.deepEqual(result.sections[0].previewIds,['a','b']);
});

test('an approved policy never exposes unpublished branches', async () => {
  const env = {STORE_RECOMMENDATIONS_V9:'true', DISCOVERY_TABLE:'Staff', RECOMMENDATION_BUSINESSES_TABLE:'Businesses'};
  const handler = load(env, async ({input}) => {
    if (input.TableName === 'Staff') return {Item:{published:{revision:1,policy:{branches:['b'],enabled:true}}}};
    if (input.TableName === 'Businesses') return {Item:{businessId:'b',status:'pending',isActive:true}};
    assert.fail('unexpected catalog read');
  });
  assert.equal(JSON.parse((await handler(query)).body).recommendations,null);
});

test('new section uses publication evidence and ignores recent edits', async () => {
  const today = new Date().toISOString();
  const products = ['a','b','c'].map(id => ({
    businessId:'b',productId:id,name:id,categoryId:'c',price:6000,isAvailable:true,
    updatedAt:today,firstAvailableAt:today,
    publishedCategory:{categoryId:'c',businessId:'b',isActive:true},
  }));
  const env = {STORE_RECOMMENDATIONS_V9:'true', DISCOVERY_TABLE:'Staff', RECOMMENDATION_BUSINESSES_TABLE:'Businesses'};
  const handler = load(env, async ({kind,input}) => {
    if (input.Key?.sk === 'RECOMMENDATIONS#CURRENT') {
      return {Item:{published:{revision:2,policy:{enabled:true,branches:['b'],sections:['new']}}}};
    }
    if (input.TableName === 'Businesses') return {Item:{businessId:'b',status:'approved',isActive:true}};
    if (input.Key?.sk === 'MENU_VERSION#ACTIVE') {
      return {Item:{publishedVersion:'v2',recommendationAvailability:{firstByProduct:{a:today,b:today}}}};
    }
    if (kind === 'QueryCommand') return {Items:products.map(product => ({product}))};
    if (kind === 'BatchGetCommand') return {Responses:{WhizzMerchants_Products:products}};
    return {};
  });
  const result = JSON.parse((await handler(query)).body).recommendations;
  assert.deepEqual(result.sections[0].previewIds,['a','b']);
});

test('store uses verified order-count snapshot only when the active generation matches', async () => {
  const now = new Date();
  const generation = now.toISOString();
  const env = {STORE_RECOMMENDATIONS_V9:'true', DISCOVERY_TABLE:'Staff', RECOMMENDATION_BUSINESSES_TABLE:'Businesses'};
  const products = ['a','b','c'].map(productId => ({
    productId, businessId:'b', name:productId, categoryId:'c', price:4000,
    isAvailable:true,publishedCategory:{categoryId:'c',businessId:'b',isActive:true},
  }));
  let marker = generation;
  const handler = load(env, async ({kind,input}) => {
    const sk = input.Key?.sk;
    if (sk === 'RECOMMENDATIONS#CURRENT') return {Item:{published:{
      revision:1,policy:{enabled:true,branches:['b'],sections:['popular']},
    }}};
    if (sk === 'STATS') return {Item:{asOf:marker}};
    if (sk === 'PRODUCTS#b') return {Item:{
      asOf:generation,expiresAt:new Date(now.getTime()+60000).toISOString(),counts:{c:999},
      recommendationOrders:{version:1,timezone:'Asia/Baghdad',counts:{a:{days30:10},b:{days30:14}}},
    }};
    if (input.TableName === 'Businesses') return {Item:{businessId:'b',status:'approved',isActive:true}};
    if (sk === 'MENU_VERSION#ACTIVE') return {Item:{publishedVersion:'v1'}};
    if (kind === 'QueryCommand') return {Items:products.map(product => ({product}))};
    if (kind === 'BatchGetCommand') return {Responses:{WhizzMerchants_Products:products}};
    return {};
  });
  const run = async () => JSON.parse((await handler(query)).body).recommendations.sections;
  assert.deepEqual((await run())[0].previewIds,['b','a']);
  marker = 'out-of-date';
  assert.deepEqual(await run(),[]);
});

test('the public menu endpoint issues a scoped receipt and accepts its event without running menu again',async()=>{
 const key=Buffer.alloc(32,111).toString('base64url');
 const session='c'.repeat(32);
 const menu=['a','b'].map(productId=>({
  productId,businessId:'b',name:productId,categoryId:'c',price:4000,isAvailable:true,
  publishedCategory:{categoryId:'c',businessId:'b',isActive:true},
 }));
 const env={STORE_RECOMMENDATIONS_V9:'true',RECOMMENDATION_EVENTS_ENABLED:'true',
  RECOMMENDATION_EVENT_KEY:key,DISCOVERY_TABLE:'Staff',RECOMMENDATION_BUSINESSES_TABLE:'Businesses'};
 const saved=[];
 let menuQueries=0;
 const handler=load(env,async command=>{
  const {kind,input}=command;
  if(input.Item){saved.push(input.Item);return {};}
  if(input.Key?.sk==='RECOMMENDATIONS#CURRENT')return {Item:{published:{revision:3,policy:{
   enabled:true,branches:['b'],sections:['value'],maxValueIqd:6000,
  }}}};
  if(input.TableName==='Businesses')return {Item:{businessId:'b',status:'approved',isActive:true}};
  if(input.Key?.sk==='MENU_VERSION#ACTIVE')return {Item:{publishedVersion:'v1'}};
  if(kind==='QueryCommand'){menuQueries++;return {Items:menu.map(product=>({product}))};}
  if(kind==='BatchGetCommand')return {Responses:{WhizzMerchants_Products:menu}};
  return {};
 });
 const headers={'X-Wizz-Recommendation-Session':session};
 const feed=JSON.parse((await handler({...query,headers})).body).recommendations;
 assert.equal(typeof feed.eventReceipt,'string');
 const response=await handler({...query,httpMethod:'POST',headers,body:JSON.stringify({
  receipt:feed.eventReceipt,events:[{action:'click',sectionId:'value',productId:'a',rank:1,occurredAt:new Date().toISOString()}],
 })});
 assert.equal(response.statusCode,204);
 assert.equal(menuQueries,1);
 assert.equal(saved.length,1);
 assert.equal(saved[0].requestId,feed.requestId);
});
