"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.handler = void 0;
const client_dynamodb_1 = require("@aws-sdk/client-dynamodb");
const lib_dynamodb_1 = require("@aws-sdk/lib-dynamodb");
const client = new client_dynamodb_1.DynamoDBClient({});
const docClient = lib_dynamodb_1.DynamoDBDocumentClient.from(client);
const PRODUCTS_TABLE = process.env.PRODUCTS_TABLE || 'WhizzMerchants_Products';
const PLATFORM_TABLE = process.env.MERCHANT_PLATFORM_TABLE || 'staging-MerchantPlatform';
const GLOBAL_PRODUCTS_TABLE = process.env.GLOBAL_PRODUCTS_TABLE || 'WhizzMerchants_GlobalProducts';
const LEGACY_CATEGORY_IDS = Object.freeze({
  'fb-main-courses-002': '4d3e103e-a8e7-4361-88ca-11219ed884b5',
  'fb-desserts-003': 'd7438f4e-9dda-4915-bbf3-29327101ae7d',
  'fb-beverages-004': '4cccf116-24fe-46f0-a10f-e7d0ebc44cf1',
});
const categoryReference = id => LEGACY_CATEGORY_IDS[id] || id;
const CATEGORIES_TABLE = process.env.CATEGORIES_TABLE || 'WhizzMerchants_Categories'; // 🔥 إضافة جدول الفئات
const handler = async (event) => {
    const headers = {
        'Content-Type': 'application/json',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Headers': 'Content-Type,X-Amz-Date,Authorization,X-Api-Key,X-Amz-Security-Token,X-Wizz-Recommendation-Session',
        'Access-Control-Allow-Methods': 'GET,POST,OPTIONS',
    };
    try {
        // Handle preflight requests
        if (event.httpMethod === 'OPTIONS') {
            return {
                statusCode: 200,
                headers,
                body: '',
            };
        }
        const businessId = event.pathParameters?.businessId;
        if (!businessId) {
            return {
                statusCode: 400,
                headers,
                body: JSON.stringify({
                    error: 'Business ID is required',
                    message: 'معرف المطعم مطلوب'
                }),
            };
        }
        const eventsEnabled = process.env.STORE_RECOMMENDATIONS_V9 === 'true' &&
            process.env.RECOMMENDATION_EVENTS_ENABLED === 'true';
        const eventKey = eventsEnabled ? process.env.RECOMMENDATION_EVENT_KEY : undefined;
        if (event.httpMethod === 'POST') {
            const options = {db: docClient, table: process.env.DISCOVERY_TABLE, key: eventKey, event, branchId: businessId};
            const statusCode = event.queryStringParameters?.view === 'recommendation-purchase-v1'
                ? await require('./recommendation-purchase').collectPurchase({...options, ordersTable: process.env.WIZZORDERS_TABLE})
                : await require('./recommendation-events').collect(options);
            return {statusCode, headers: {...headers, 'Cache-Control':'no-store'}, body:''};
        }
        const recommendationsView = event.queryStringParameters?.view === 'store-recommendations-v1';
        const recommendationsReply = recommendations => ({
            statusCode: 200,
            headers: {...headers, 'Cache-Control': 'no-store'},
            body: JSON.stringify({success: true, recommendations}),
        });
        let recommendationRevision;
        if (recommendationsView) {
            if (process.env.STORE_RECOMMENDATIONS_V9 !== 'true' || !process.env.DISCOVERY_TABLE || !process.env.RECOMMENDATION_BUSINESSES_TABLE) {
                return recommendationsReply(null);
            }
            const controller = new AbortController();
            const timer = setTimeout(() => controller.abort(), 300);
            try {
                const {Item: policy} = await docClient.send(new lib_dynamodb_1.GetCommand({
                    TableName: process.env.DISCOVERY_TABLE,
                    Key: {pk:'HOME_DISCOVERY', sk:'RECOMMENDATIONS#CURRENT'}, ConsistentRead: true,
                }), {abortSignal: controller.signal});
                recommendationRevision = policy?.published;
                if (recommendationRevision?.policy?.enabled !== true ||
                    !recommendationRevision.policy.branches?.includes(businessId)) {
                    return recommendationsReply(null);
                }
                const {Item: business} = await docClient.send(new lib_dynamodb_1.GetCommand({
                    TableName: process.env.RECOMMENDATION_BUSINESSES_TABLE,
                    Key: {businessId}, ConsistentRead: true,
                    ProjectionExpression: 'businessId,#status,isActive,isDeleted,deletedAt,platformSuspended',
                    ExpressionAttributeNames: {'#status':'status'},
                }), {abortSignal: controller.signal});
                if (business?.businessId !== businessId || business.status !== 'approved' ||
                    business.isActive !== true || business.isDeleted || business.deletedAt ||
                    business.platformSuspended) return recommendationsReply(null);
            } catch (error) {
                console.warn('store_recommendations_unavailable', error?.name);
                return recommendationsReply(null);
            } finally {
                clearTimeout(timer);
            }
        }
        console.log(`Fetching products for business: ${businessId}`);
        
        // Prefer the immutable published menu. Branches not migrated yet keep the
        // legacy live-table behavior until their first explicit publish.
        const activeMenu=(await docClient.send(new lib_dynamodb_1.GetCommand({
            TableName:PLATFORM_TABLE,Key:{pk:`BRANCH#${businessId}`,sk:'MENU_VERSION#ACTIVE'},ConsistentRead:true
        }))).Item;
        const publishedVersion=activeMenu?.publishedVersion;
        if (recommendationsView && !publishedVersion) return recommendationsReply(null);
        const queryInput = publishedVersion ? {
            TableName:PLATFORM_TABLE,
            KeyConditionExpression:'pk = :pk AND begins_with(sk, :prefix)',
            ExpressionAttributeValues:{':pk':`BRANCH#${businessId}`,':prefix':`MENU_VERSION#${publishedVersion}#PRODUCT#`},
            ConsistentRead:true,
        } : {
            TableName: PRODUCTS_TABLE,
            IndexName: 'BusinessIdIndex',
            KeyConditionExpression: 'businessId = :businessId',
            ExpressionAttributeValues: { ':businessId': businessId },
        };
        const productItems=[];let productCursor;
        do {
            const productsResult=await docClient.send(new lib_dynamodb_1.QueryCommand({...queryInput,ExclusiveStartKey:productCursor}));
            productItems.push(...(productsResult.Items||[]).map(row=>publishedVersion?row.product:row));productCursor=productsResult.LastEvaluatedKey;
        } while(productCursor);
        
        if (productItems.length === 0) {
            if (recommendationsView) return recommendationsReply(null);
            console.log(`No products found for business: ${businessId}`);
            return {
                statusCode: 200,
                headers,
                body: JSON.stringify({
                    success: true,
                    products: [],
                    count: 0,
                    message: 'لا توجد منتجات لهذا المطعم'
                }),
            };
        }
        
        console.log(`Found ${productItems.length} products, fetching global product details...`);

        // Published prices/content remain immutable; current availability can only restrict them.
        const liveProducts = new Map();
        if (publishedVersion) {
            const keys = [...new Set(productItems.map(p=>p.productId))].map(productId=>({productId}));
            for(let offset=0;offset<keys.length;offset+=100){
                let request={[PRODUCTS_TABLE]:{Keys:keys.slice(offset,offset+100),ConsistentRead:true}};
                for(let attempt=0;attempt<3;attempt++){
                    const result=await docClient.send(new lib_dynamodb_1.BatchGetCommand({RequestItems:request}));
                    for(const row of result.Responses?.[PRODUCTS_TABLE]||[])liveProducts.set(row.productId,row);
                    request=result.UnprocessedKeys||{};
                    if(!Object.keys(request).length)break;
                    if(attempt===2)throw Error('MENU_AVAILABILITY_UNAVAILABLE');
                }
            }
        }
        // Step 2: Extract unique globalProductIds (remove duplicates)
        const uniqueGlobalProductIds = publishedVersion ? [] : [...new Set(
            productItems
                .filter(p => p.globalProductId)
                .map(p => p.globalProductId)
        )];
        
        const globalProductIds = uniqueGlobalProductIds.map(id => ({ globalProductId: id }));
        
        console.log(`Found ${uniqueGlobalProductIds.length} unique global product IDs`);
        
        // Step 3: Batch get GlobalProducts (handle up to 100 items)
        let globalProductsMap = new Map();
        
        if (globalProductIds.length > 0) {
            // Split into chunks of 100 for BatchGetItem limit
            const chunks = [];
            for (let i = 0; i < globalProductIds.length; i += 100) {
                chunks.push(globalProductIds.slice(i, i + 100));
            }
            
            for (const chunk of chunks) {
                const batchGetCommand = new lib_dynamodb_1.BatchGetCommand({
                    RequestItems: {
                        [GLOBAL_PRODUCTS_TABLE]: {
                            Keys: chunk
                        }
                    }
                });
                
                const globalProductsResult = await docClient.send(batchGetCommand);
                
                if (globalProductsResult.Responses && globalProductsResult.Responses[GLOBAL_PRODUCTS_TABLE]) {
                    globalProductsResult.Responses[GLOBAL_PRODUCTS_TABLE].forEach(gp => {
                        globalProductsMap.set(gp.globalProductId, gp);
                    });
                }
            }
        }
        
        console.log(`Fetched ${globalProductsMap.size} global products, merging data...`);
        
        // Step 4: Extract unique categoryIds and fetch category names
        const uniqueCategoryIds = [...new Set(
            productItems
                .filter(p => p.categoryId)
                .map(p => p.categoryId)
        )];
        
        console.log(`Found ${uniqueCategoryIds.length} unique category IDs`);
        
        // Step 5: Batch get Categories (handle up to 100 items)
        let categoriesMap = new Map();
        
        if (publishedVersion) {
            productItems.forEach(product=>{if(product.publishedCategory)categoriesMap.set(product.categoryId,product.publishedCategory);});
        } else if (uniqueCategoryIds.length > 0) {
            const categoryKeys = [...new Set(uniqueCategoryIds.map(categoryReference))].map(id => ({ categoryId: id }));
            
            // Split into chunks of 100 for BatchGetItem limit
            const categoryChunks = [];
            for (let i = 0; i < categoryKeys.length; i += 100) {
                categoryChunks.push(categoryKeys.slice(i, i + 100));
            }
            
            for (const chunk of categoryChunks) {
                const batchGetCommand = new lib_dynamodb_1.BatchGetCommand({
                    RequestItems: {
                        [CATEGORIES_TABLE]: {
                            Keys: chunk
                        }
                    }
                });
                
                const categoriesResult = await docClient.send(batchGetCommand);
                
                if (categoriesResult.Responses && categoriesResult.Responses[CATEGORIES_TABLE]) {
                    categoriesResult.Responses[CATEGORIES_TABLE].forEach(cat => {
                        categoriesMap.set(cat.categoryId, cat);
                    });
                }
            }
        }
        
        console.log(`Fetched ${categoriesMap.size} categories, merging all data...`);
        
        // Administrative discovery metadata applies independently of merchant menu drafts.
        const discovery = (await docClient.send(new lib_dynamodb_1.GetCommand({
            TableName: process.env.DISCOVERY_TABLE || 'staging-PlatformStaff',
            Key: {pk:'HOME_DISCOVERY', sk:'CATALOG'}, ConsistentRead:true
        }))).Item || {};
        const profile = discovery.profiles?.[businessId] || {};
        const classificationIds = new Set((discovery.cuisines || []).map(row => row.id));
        // Step 6: Merge data from all tables (Products + GlobalProducts + Categories)
        // Priority: Use data from Products table first, fallback to GlobalProducts if null/missing
        const products = productItems.map(product => {
            const globalProduct = globalProductsMap.get(product.globalProductId) || {};
            const category = categoriesMap.get(categoryReference(product.categoryId)) || {};
            const live=liveProducts.get(product.productId);
            const stock=publishedVersion?live?.stock:product.stock;
            const liveAvailable=(!publishedVersion||(live?.businessId===businessId&&live.isAvailable===true&&!live.isDeleted&&live.deletedAt==null))&&(stock===undefined||(Number.isSafeInteger(stock)&&stock>0));
            const categoryVisible=(!category.businessId||category.businessId===businessId)&&category.isActive!==false&&category.is_active!==false;
            
            return {
                productId: product.productId,
                cuisineIds: [...new Set([...(product.cuisineIds||[]),...(category.cuisineIds||[]),...(profile.productCuisineIds?.[product.productId]||[]),...(profile.categoryCuisineIds?.[product.categoryId]||[])])].filter(id=>classificationIds.has(id)),
                categoryId: product.categoryId || globalProduct.categoryId || '',
                categoryName: category.name_ar || category.categoryName || category.name || '', // 🔥 إضافة اسم الفئة
                businessId: product.businessId,
                // Use product-specific name first, fallback to canonical name from global
                name: product.name || globalProduct.canonicalName || '',
                description: product.description || globalProduct.description || '',
                price: product.price,
                imageUrl: product.imageUrl || globalProduct.imageUrl || '',
                is_available: liveAvailable && categoryVisible && (product.isAvailable !== undefined ? product.isAvailable : true) && !(Array.isArray(product.optionGroups) && product.optionGroups.some(g=>g.required===true && (!Array.isArray(g.options)||!g.options.some(o=>o.isAvailable===true)))),
                is_featured: product.isFeatured !== undefined ? product.isFeatured : (globalProduct.isFeatured === true),
                addons: product.optionGroups ?? product.addons ?? [],
                variations: product.variations || [],
                created_at: product.createdAt,
                updated_at: product.updatedAt,
            };
        });
        
        // The optional view shares the published menu's stock and availability checks.
        if (recommendationsView) {
            const activeProducts = productItems.filter(product => !product.isDeleted && !product.deletedAt);
            const firstByProduct = activeMenu.recommendationAvailability?.firstByProduct || {};
            const firstAvailable = new Map(activeProducts.map(product => [
                product.productId,
                Object.hasOwn(firstByProduct, product.productId) ? firstByProduct[product.productId] : undefined,
            ]));
            const offerProducts = recommendationRevision.policy.sections?.includes('deals')
                ? await require('./recommendation-offers').loadPublicOfferProducts({
                    baseUrl: process.env.RECOMMENDATION_STORE_OFFERS_BASE_URL, branchId: businessId,
                })
                : undefined;
            let stats;
            if (recommendationRevision.policy.sections?.some(id => ['popular','trending','picked'].includes(id))) {
                try {
                    const signal = AbortSignal.timeout(300);
                    const read = sk => docClient.send(new lib_dynamodb_1.GetCommand({
                        TableName: process.env.DISCOVERY_TABLE,
                        Key: {pk:'HOME_DISCOVERY', sk}, ConsistentRead: true,
                    }), {abortSignal: signal});
                    const [{Item: marker}, {Item: branch}] = await Promise.all([
                        read('STATS'), read('PRODUCTS#' + businessId),
                    ]);
                    if (branch?.asOf && branch.asOf === marker?.asOf &&
                        Date.parse(branch.expiresAt) > Date.now() &&
                        branch.recommendationOrders?.version === 1 &&
                        branch.recommendationOrders.timezone === 'Asia/Baghdad') {
                        stats = branch.recommendationOrders.counts;
                    }
                } catch (error) {
                    console.warn('recommendation_order_stats_unavailable', error?.name);
                }
            }
            const feed = require('./recommendations').rankStore({
                branchId: businessId, products: products.filter(product => firstAvailable.has(product.productId)),
                policy: {...recommendationRevision.policy, version: recommendationRevision.revision},
                now: Date.now(), firstAvailable, offerProducts, stats,
            });
            if (eventKey && feed) {
                const events = require('./recommendation-events');
                const receipt = events.issueReceipt(feed, events.headerSession(event.headers), eventKey, Date.now());
                if (receipt) feed.eventReceipt = receipt;
            }
            return recommendationsReply(feed);
        }

        // Sort products by name
        products.sort((a, b) => a.name.localeCompare(b.name));
        return {
            statusCode: 200,
            headers,
            body: JSON.stringify({
                success: true,
                products,
                count: products.length,
                menuVersion: activeMenu?.menuVersion,
                publishedVersion,
                classificationVersion: discovery.version
            }),
        };
    }
    catch (error) {
        console.error('Error fetching business products:', error);
        return {
            statusCode: 500,
            headers,
            body: JSON.stringify({
                error: 'Internal server error',
                message: 'خطأ في الخادم الداخلي',
                details: error instanceof Error ? error.message : 'Unknown error'
            }),
        };
    }
};
exports.handler = handler;
