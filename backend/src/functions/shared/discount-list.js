'use strict';
const {DynamoDBClient}=require('@aws-sdk/client-dynamodb');
const {DynamoDBDocumentClient,QueryCommand,ScanCommand,GetCommand}=require('@aws-sdk/lib-dynamodb');
const {normalizeDiscount,normalizePlatformPromo,validateDiscount,validatePlatformPromo}=require('./discount-engine');
const {universal,removed}=require('./discount-contract');
const db=DynamoDBDocumentClient.from(new DynamoDBClient({}));
const headers={'Content-Type':'application/json','Access-Control-Allow-Origin':'*','Access-Control-Allow-Methods':'GET,OPTIONS'};
exports.list = (platform, store=db) => async event => {
 const reply=(statusCode,b)=>({statusCode,headers,body:JSON.stringify(b)});
 if(event.httpMethod==='OPTIONS')return reply(204,{});
 const branch=event.pathParameters?.businessId;
 if(!platform&&(typeof branch!=='string'||branch.length>150||!branch))return reply(400,{success:false,message:'INVALID_BRANCH'});
 try {
  const table=platform?(process.env.PLATFORM_DISCOUNTS_TABLE||'WizzCentral_Platform_Discounts'):(process.env.DISCOUNTS_TABLE||'WhizzMerchants_Discounts');
  const query=event.queryStringParameters||{};
  const itemIds=query.itemIds?query.itemIds.split(','):[];
  if(itemIds.length>40||itemIds.some(id=>!/^[-\w]{1,150}$/.test(id))||new Set(itemIds).size!==itemIds.length)return reply(400,{success:false,message:'INVALID_ITEM_SELECTION'});

  const authenticated=!!(event.headers?.Authorization||event.headers?.authorization);
  const context=authenticated&&query.userId?await require('./offer-context').offerContext(store,event,{userId:query.userId,addressId:query.addressId}):null;
  const rows=[];let cursor;
  for(let page=0;page<20;page++) {
   const args={TableName:table,Limit:50,...(cursor?{ExclusiveStartKey:cursor}:{})};
   const result=platform?await store.send(new ScanCommand({...args,ConsistentRead:true})):
    await store.send(new QueryCommand({...args,IndexName:'BusinessIdIndex',KeyConditionExpression:'#b=:b',
      ExpressionAttributeNames:{'#b':'businessId'},ExpressionAttributeValues:{':b':branch}}));
   for(let raw of result.Items||[]) {
    if(!platform)raw=(await store.send(new GetCommand({TableName:table,Key:{discountId:raw.discountId},ConsistentRead:true}))).Item;
    if(!raw||(!platform&&raw.businessId!==branch))continue;
    if(removed(raw)||raw.benefit||raw.buyGet!==undefined||(!platform&&raw.privateCode!=null))continue;
    // The home code card has no merchant selector; scoped offers use the slideshow/detail journey.
    if(platform&&!branch&&(raw.businessId||raw.targetRestaurants?.length||raw.allowedBusinessIds?.length||raw.businessIds?.length))continue;
    if(context){try{await require('./offer-eligibility').eligibility(store,raw,{...context,branchId:branch,source:platform?'platform':'merchant',preview:true});}catch(e){if(e.statusCode===409||e.status===409)continue;throw e;}}
    else if(!universal(raw)||(authenticated&&(raw.customerSegments||[]).some(s=>s!=='all')))continue;
    let d;try{d=platform?normalizePlatformPromo(raw):normalizeDiscount(raw);}catch{continue;}
    if(process.env.COMMERCIAL_PRICING_MODE==='REQUIRED'&&d.type==='freeDelivery')continue;
    if(!(platform?validatePlatformPromo(d,Number.MAX_SAFE_INTEGER):validateDiscount(d,Number.MAX_SAFE_INTEGER)).valid)continue;
    if(![undefined,'allItems','minimumOrder','specificItems','specificCategories'].includes(d.applicability))continue;
    if(platform&&!d.code)continue;
    const terms={calculationMode:d.calculationMode||'order',maxDiscountAmount:d.maxDiscountAmount??d.maxDiscount??null,
      firstOrderOnly:d.firstOrderOnly===true||['first-order','first_order'].includes(d.campaignType),
      newCustomerOnly:['new-customer','new_customer'].includes(d.campaignType),
      singleUse:d.singleUse===true,perCustomerLimit:d.perCustomerLimit??null,customerSegments:d.customerSegments||['all'],
      applicability:d.applicability||'allItems',applicable_item_ids:d.applicable_item_ids||[],applicable_category_ids:d.applicable_category_ids||[]};
    rows.push(platform?{...terms,code:d.code,title:d.title||'',description:d.description||'',type:d.type,value:d.value,minOrderAmount:d.minimumOrderAmount,endDate:d.validTo||null,imageUrl:d.imageUrl||d.image_url||null}:
      {...terms,discountId:d.discountId,businessId:branch,title:d.title||'',description:d.description||'',type:d.type,value:d.value,
       applicability:d.applicability||'allItems',applicable_item_ids:d.applicable_item_ids||[],applicable_category_ids:d.applicable_category_ids||[],minimumOrderAmount:d.minimumOrderAmount,validFrom:d.validFrom||null,validTo:d.validTo||null,imageUrl:d.imageUrl||d.image_url||null});
    if(rows.length>200)throw Error('DISCOUNT_LIST_LIMIT');
   }
   cursor=result.LastEvaluatedKey;if(!cursor){
    if(!platform&&itemIds.length) await require('./menu-item-prices').enrich(store,branch,rows,itemIds,{GetCommand});
    return reply(200,{success:true,[platform?'promos':'discounts']:rows,count:rows.length});
   }
  }
  throw Error('DISCOUNT_LIST_LIMIT');
 }catch{return reply(503,{success:false,message:'DISCOUNT_LIST_UNAVAILABLE'});}
};
