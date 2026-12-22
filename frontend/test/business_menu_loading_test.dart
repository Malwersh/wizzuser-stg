import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:foodapp_user/services/business_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'a stalled categories request does not hold products with section names',
    () async {
      final categories = Completer<http.Response>();
      try {
        final result = await http
            .runWithClient(
              () => BusinessService.getBusinessCategoriesAndProducts(
                'branch',
                throwOnFailure: true,
              ),
              () => MockClient((request) async {
                if (request.url.path.endsWith('/categories')) {
                  return categories.future;
                }
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'products': [
                      {
                        'id': 'pizza',
                        'categoryId': 'section',
                        'categoryName': 'وجبات رئيسية',
                        'name': 'بيتزا',
                        'price': 4000,
                      },
                    ],
                  }),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'},
                );
              }),
            )
            .timeout(const Duration(seconds: 1));
        expect(result['وجبات رئيسية']?.single.price, 4000);
      } finally {
        categories.complete(http.Response('{}', 503));
      }
    },
  );

  test(
    'a failed menu request propagates to the store and preserves legacy callers',
    () async {
      await http.runWithClient(() async {
        await expectLater(
          BusinessService.getBusinessCategoriesAndProducts(
            'branch',
            throwOnFailure: true,
          ),
          throwsStateError,
        );
        expect(
          await BusinessService.getBusinessCategoriesAndProducts('branch'),
          isEmpty,
        );
      }, () => MockClient((_) async => http.Response('{}', 503)));
    },
  );
}
