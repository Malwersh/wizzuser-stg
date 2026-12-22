const baghdadOffset = Duration(hours: 3);
const scheduledDeliveryLead = Duration(minutes: 45);
const scheduledDeliveryHorizon = Duration(days: 7);

DateTime baghdadClock(DateTime instant) => instant.toUtc().add(baghdadOffset);

String formatScheduledDelivery(DateTime instant) {
  final time = baghdadClock(instant);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}/${two(time.month)}/${two(time.day)}، '
      '${two(time.hour)}:${two(time.minute)} بتوقيت بغداد';
}
