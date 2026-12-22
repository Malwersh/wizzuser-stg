import '../models/platform_benefit.dart';
import 'delivery_quote_checkout.dart';
import 'offer_checkout_failures.dart';

/// Compares public offers against the invoice without a goods offer. Each
/// invoice already includes the delivery policy, service charge and cash rules
/// for that option. The selected invoice never serves as checkout consent.
Future<({String? offerId, Map<String, dynamic> invoice})?>
compareCheckoutGoodsOffers({
  required Iterable<String> publicOfferIds,
  required String? previousOfferId,
  required Future<Map<String, dynamic>> Function(String?) preview,
  required bool Function() scopeCurrent,
}) async {
  final ids = (publicOfferIds.toSet().toList()..sort());
  final result = await compareCheckoutInvoices<String?>(
    current: null,
    candidates: ids,
    preferred: previousOfferId,
    preview: preview,
    scopeCurrent: scopeCurrent,
  );
  return result == null
      ? null
      : (offerId: result.choice, invoice: result.invoice);
}

/// The current choice wins ties unless a still-valid previous automatic offer
/// is preferred. Candidates must arrive in stable priority order.
Future<({T choice, Map<String, dynamic> invoice})?> compareCheckoutInvoices<T>({
  required T current,
  required Iterable<T> candidates,
  T? preferred,
  required Future<Map<String, dynamic>> Function(T) preview,
  required bool Function() scopeCurrent,
}) async {
  if (!scopeCurrent()) return null;
  final baseline = await preview(current);
  if (!scopeCurrent()) return null;
  var best = (choice: current, invoice: baseline);
  var bestTotal = baseline['customerTotal']['minorAmount'] as int;
  final options = candidates.toList();
  const parallelPreviews = 4;
  for (var offset = 0; offset < options.length; offset += parallelPreviews) {
    final results = await Future.wait(
      options.skip(offset).take(parallelPreviews).map((choice) async {
        if (choice == current) return null;
        try {
          return (choice: choice, invoice: await preview(choice));
        } on InvoicePreviewUnavailable catch (error) {
          if (isDefinitiveOfferRejection(error.code, error.statusCode ?? 0) ||
              error.statusCode == 409 &&
                  error.code == 'GOODS_CAMPAIGN_BUDGET_EXHAUSTED') {
            return null;
          }
          rethrow;
        }
      }),
    );
    if (!scopeCurrent()) return null;
    for (final result in results.nonNulls) {
      final total = result.invoice['customerTotal']['minorAmount'] as int;
      if (total < bestTotal ||
          total == bestTotal && result.choice == preferred) {
        best = result;
        bestTotal = total;
      }
    }
  }
  return best;
}

typedef PlatformBenefitChoice =
    ({PlatformBenefit? goods, PlatformBenefit? delivery});

Iterable<PlatformBenefitChoice> platformBenefitChoices(
  Iterable<PlatformBenefit> benefits,
  String branch,
) sync* {
  final eligible =
      benefits.where((benefit) => benefit.availableFor(branch)).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  final delivery = eligible.where((benefit) => benefit.isDelivery);
  for (final benefit in eligible) {
    if (benefit.isDelivery) {
      yield (goods: null, delivery: benefit);
    } else {
      yield (goods: benefit, delivery: null);
      if (benefit.allowGoodsStacking) {
        for (final companion in delivery.where((b) => b.allowGoodsStacking)) {
          yield (goods: benefit, delivery: companion);
        }
      }
    }
  }
}
