'use strict';
const activeStatuses = new Set([
  'ready', 'ready_for_pickup', 'assigned', 'driver_assigned', 'heading_to_store',
  'arrived_at_store', 'picked_up', 'heading_to_customer', 'arrived_at_customer',
  'on_the_way', 'at_customer', 'returning', 'return_arrived',
]);
function canShowDriverPhoto(order) {
  return activeStatuses.has(order?.status) &&
    !order.deletionRequestId && !order.deletedAt && !order.isDeleted &&
    typeof order.driverId === 'string' && /^[a-zA-Z0-9_-]{1,100}$/.test(order.driverId);
}
function createDriverPhotoSigner(bucket) {
  let s3;
  return async (driverId, driver) => {
    const url = driver?.approvedProfilePhotoUrl;
    if (!bucket || typeof url !== 'string' || driver.deletionRequestId ||
        driver.deletedAt || driver.isDeleted) return undefined;
    const root = 's3://' + bucket + '/';
    const prefix = root + 'drivers/' + driverId + '/profile_selfie/';
    if (!url.startsWith(prefix) || !/^[a-zA-Z0-9._:-]+$/.test(url.slice(prefix.length))) return undefined;
    try {
      const { S3Client, GetObjectCommand } = require('@aws-sdk/client-s3');
      const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
      s3 ??= new S3Client({});
      return await getSignedUrl(s3, new GetObjectCommand({
        Bucket: bucket, Key: url.slice(root.length),
        ResponseCacheControl: 'private, no-store',
      }), { expiresIn: 120 });
    } catch {
      return undefined;
    }
  };
}
module.exports = {canShowDriverPhoto, createDriverPhotoSigner};
