'use strict';

const {moneyFromMinor}=require('./quote-runtime/money');

function commercialPreview(commercial,{quoteId,requestId,referenceDeliveryFee,goodsSubtotal,discount,
 deliveryFee,tip,discountLines}){
 return {
  schemaVersion:commercial.deliveryFunding?(commercial.deliveryAgreement?3:2):1,
  ...(commercial.deliveryAgreement?{deliveryAgreement:commercial.deliveryAgreement}:{}),
  ...(commercial.deliveryFunding?{referenceDeliveryFee:moneyFromMinor(referenceDeliveryFee)}:{}),
  quoteId,requestId,digest:commercial.digest,expiresAt:commercial.expiresAt,
  customerTotal:commercial.calculation.customerTotal,goodsGross:moneyFromMinor(goodsSubtotal),
  ...(commercial.merchantGift?{merchantGift:commercial.merchantGift.line}:{}),
  discountLines:discountLines??[],serviceFee:commercial.calculation.serviceFee.amount,
  discount:moneyFromMinor(discount),deliveryFee:moneyFromMinor(deliveryFee),driverTip:moneyFromMinor(tip),
 };
}

function requireCommercialConsent(commercial,consent){
 if(consent?.digest!==commercial.digest||
    consent?.customerTotalMinor!==commercial.calculation.customerTotal.minorAmount)
  throw Object.assign(Error('COMMERCIAL_CONSENT_REQUIRED'),{statusCode:409});
}

module.exports={commercialPreview,requireCommercialConsent};
