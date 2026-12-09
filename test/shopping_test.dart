import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jachwi_mate/domain.dart';
import 'package:jachwi_mate/shopping_page.dart';

void main() {
  testWidgets('부족분 중 선택한 재료와 부족한 수량만 반환한다', (tester) async {
    final match = compareAmounts(
      [
        const MaterialAmount('두부', 150, 'g'),
        const MaterialAmount('간장', 10, 'ml'),
      ],
      [const Stock(1, MaterialAmount('두부', 100, 'g'), '냉장', null)],
    );
    List<MaterialAmount>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await selectShoppingShortages(context, match);
              },
              child: const Text('선택'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('선택'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('간장 10ml'));
    await tester.tap(find.text('선택한 재료 담기'));
    await tester.pumpAndSettle();
    expect(result!.single.label, '두부 50g');
  });

  testWidgets('실제 구매 수량으로 입고하고 응답 유실 시 동일한 구매 요청을 재시도한다', (tester) async {
    final requests = <String>[];
    var refreshes = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode([
              {
                'id': 5,
                'name': '두부',
                'qty': 50,
                'unit': 'g',
                'done': requests.length >= 2 ? 1 : 0,
              },
            ]),
          ),
          200,
        );
      }
      expect(request.url.path, '/api/shopping/5/complete');
      requests.add(request.body);
      if (requests.length == 1) throw http.ClientException('연결 끊김');
      return http.Response('', 204);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShoppingPage(
              endpoint: Uri.parse('http://localhost/api/shopping'),
              onStockChanged: () async {
                refreshes++;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('구매 완료'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '200');
      await tester.tap(find.text('입고하고 완료'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('다시 확인'));
      await tester.pumpAndSettle();
      expect(requests.length, 2);
      expect(requests.first, requests.last);
      expect(jsonDecode(requests.first)['stock'], {
        'name': '두부',
        'qty': 200,
        'unit': 'g',
        'location': '냉장',
        'expiry': null,
      });
      expect(refreshes, 1);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    }, () => client);
  });
}
