import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jachwi_mate/main.dart';
import 'package:jachwi_mate/domain.dart';

const tofuSeasonings = [
  {
    'id': 10,
    'name': '식용유',
    'qty': 8,
    'unit': 'ml',
    'location': '실온',
    'expiry': null,
  },
  {
    'id': 11,
    'name': '설탕',
    'qty': 2,
    'unit': 'g',
    'location': '실온',
    'expiry': null,
  },
  {
    'id': 12,
    'name': '다진 마늘',
    'qty': 2,
    'unit': 'g',
    'location': '실온',
    'expiry': null,
  },
  {
    'id': 13,
    'name': '참기름',
    'qty': 4,
    'unit': 'ml',
    'location': '실온',
    'expiry': null,
  },
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late KitchenApp app;
  setUpAll(() async {
    app = await KitchenApp.load();
  });

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.widgetWithText(NavigationDestination, label));
    await tester.pumpAndSettle();
  }

  Future<void> tofuDetails(WidgetTester tester) async {
    final tile = find.widgetWithText(ListTile, '간장 두부조림');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
  }

  final ingredientField = find.descendant(
    of: find.byKey(const ValueKey('ingredient-select')),
    matching: find.byType(TextField),
  );
  final amountField = find.byKey(const ValueKey('stock-amount'));
  testWidgets('냉장고 검색은 전체 재고에서 부분 이름과 동의어를 찾고 보관 필터와 조합된다', (tester) async {
    final items = [
      for (var i = 0; i < 6; i++)
        {
          'id': i + 1,
          'name': '감자',
          'qty': i + 1,
          'unit': '개',
          'location': '냉장',
          'expiry': null,
        },
      {
        'id': 7,
        'name': '다진 마늘',
        'qty': 15,
        'unit': 'g',
        'location': '냉동',
        'expiry': null,
      },
      {
        'id': 8,
        'name': '달걀',
        'qty': 2,
        'unit': '개',
        'location': '냉장',
        'expiry': null,
      },
    ];
    final client = MockClient(
      (r) async => http.Response.bytes(
        utf8.encode(
          jsonEncode(
            r.url.path == '/api/stock'
                ? items
                : {'recipes': [], 'bookmarks': []},
          ),
        ),
        200,
      ),
    );
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, '냉장고 재료 검색');
      await tester.enterText(field, '진마');
      await tester.pump();
      expect(find.text('다진 마늘 15g'), findsOneWidget);
      expect(find.byTooltip('재고 수정'), findsOneWidget);
      expect(find.byTooltip('재고 삭제'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '냉장'));
      await tester.pumpAndSettle();
      expect(find.text('검색 결과가 없어요.'), findsOneWidget);
      await tester.enterText(field, '계란');
      await tester.pump();
      expect(find.text('달걀 2개'), findsOneWidget);
      await tester.tap(find.byTooltip('검색어 지우기'));
      await tester.pump();
      expect(find.byTooltip('검색어 지우기'), findsNothing);
      expect(find.text('감자 1개'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '냉장'))
            .selected,
        isTrue,
      );
    }, () => client);
  });
  testWidgets('재료 소진에서 기한이 가까운 재료의 사용량을 보고 부족분을 장바구니에 담는다', (tester) async {
    final cart = <Map<String, Object?>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/recipes') {
        return http.Response('{"recipes":[],"bookmarks":[]}', 200);
      }
      if (request.url.path == '/api/stock') {
        final stock = [
          {
            'id': 1,
            'name': '두부',
            'qty': 100,
            'unit': 'g',
            'location': '냉장',
            'expiry': dateKey(DateTime.now()),
          },
        ];
        return http.Response.bytes(utf8.encode(jsonEncode(stock)), 200);
      }
      expect(request.url.path, '/api/shopping');
      if (request.method == 'POST') {
        for (final row in jsonDecode(utf8.decode(request.bodyBytes)) as List) {
          cart.add({
            ...Map<String, Object?>.from(row),
            'id': cart.length + 1,
            'done': 0,
          });
        }
        return http.Response('', 204);
      }
      return http.Response.bytes(utf8.encode(jsonEncode(cart)), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tab(tester, '요리');
      await tester.tap(find.text('재료 소진'));
      await tester.pumpAndSettle();
      expect(find.textContaining('100g 사용 · 전량 소진'), findsWidgets);
      await tester.tap(find.text('전체 레시피'));
      await tester.pumpAndSettle();
      await tofuDetails(tester);
      final add = find.text('부족한 재료 담기');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('선택한 재료 담기'));
      await tester.pumpAndSettle();
      await tab(tester, '장바구니');
      expect(find.text('두부 50g'), findsOneWidget);
    }, () => client);
  });
  testWidgets('재고 등록·수정·삭제가 부족량과 추천 목록에 반영된다', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final today = DateTime.now();
    final stock = <Map<String, Object?>>[
      ...tofuSeasonings,
      {
        'id': 2,
        'name': '대파',
        'qty': 20,
        'unit': 'g',
        'location': '냉동',
        'expiry': dateKey(today),
      },
      {
        'id': 3,
        'name': '간장',
        'qty': 15,
        'unit': 'ml',
        'location': '실온',
        'expiry': dateKey(today),
      },
      {
        'id': 4,
        'name': '두부',
        'qty': 200,
        'unit': 'g',
        'location': '냉장',
        'expiry': dateKey(DateTime(today.year, today.month, today.day - 1)),
      },
    ];
    final client = MockClient((request) async {
      if (request.url.path == '/api/recipes') {
        return http.Response('{"recipes":[],"bookmarks":[]}', 200);
      }
      if (request.method == 'GET') {
        return http.Response.bytes(utf8.encode(jsonEncode(stock)), 200);
      }
      if (request.method == 'DELETE') {
        expect(request.url.path, '/api/stock/1');
        stock.removeWhere((row) => row['id'] == 1);
        return http.Response('', 204);
      }
      final fields = request.bodyFields;
      expect(fields['name'], '두부');
      expect(fields['unit'], 'g');
      expect(fields['expiry'], dateKey(DateTime.now()));
      final row = {...fields, 'id': 1, 'qty': double.parse(fields['qty']!)};
      if (request.method == 'POST') {
        stock.add(row);
      } else {
        expect(request.method, 'PUT');
        expect(request.url.path, '/api/stock/1');
        stock[stock.indexWhere((row) => row['id'] == 1)] = row;
      }
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(find.byTooltip('재고 수정'), findsNWidgets(5));
      await tester.tap(find.text('자세히 보기 (7개)'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('재고 수정'), findsNWidgets(7));
      await tester.tap(find.text('접기'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '냉동'));
      await tester.pumpAndSettle();
      expect(find.text('대파 20g'), findsWidgets);
      expect(find.byTooltip('재고 수정'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '전체'));
      await tester.pumpAndSettle();
      final recommendation = find.widgetWithText(ActionChip, '간장 두부조림');
      expect(recommendation, findsNothing);
      await tester.tap(find.text('재료 등록'));
      await tester.pumpAndSettle();
      await tester.enterText(ingredientField, '두');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, '두부'));
      await tester.pumpAndSettle();
      await tester.enterText(amountField, '100');
      await tester.tap(find.text('소비기한 선택 (선택 사항)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      await tab(tester, '요리');
      await tester.tap(find.text('전체 레시피'));
      await tester.pumpAndSettle();
      await tofuDetails(tester);
      expect(find.text('50g 부족'), findsOneWidget);
      await back(tester);
      expect(recommendation, findsNothing);
      await tab(tester, '냉장고');
      final tofuStock = find.widgetWithText(ListTile, '두부 100g');
      await tester.tap(
        find.descendant(of: tofuStock, matching: find.byTooltip('재고 수정')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(amountField, '150');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      await tab(tester, '요리');
      await tester.drag(
        find.byKey(const PageStorageKey(1)),
        const Offset(0, 1600),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('지금 가능'));
      await tester.pumpAndSettle();
      expect(recommendation, findsOneWidget);
      await tester.tap(find.text('전체 레시피'));
      await tester.pumpAndSettle();
      await tofuDetails(tester);
      expect(find.textContaining('· 조리 가능'), findsOneWidget);
      expect(find.text('유효 재고 150g'), findsOneWidget);
      await back(tester);
      await tester.drag(
        find.byKey(const PageStorageKey(1)),
        const Offset(0, 1600),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('지금 가능'));
      await tester.pumpAndSettle();
      await tester.tap(recommendation);
      await tester.pumpAndSettle();
      expect(find.text('필수 재료'), findsOneWidget);
      expect(find.text('간장 10ml'), findsOneWidget);
      expect(find.text('조리 순서'), findsOneWidget);
      expect(find.text('두부의 물기를 닦고 도톰하게 썹니다.'), findsOneWidget);
      expect(find.text('YouTube에서 보기'), findsOneWidget);
      expect(find.text('레시피 출처'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(recommendation, findsOneWidget);
      await tab(tester, '냉장고');
      final stockAfterEdit = find.ancestor(
        of: find.textContaining('냉장 · 소비기한').last,
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: stockAfterEdit, matching: find.byTooltip('재고 삭제')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('삭제'));
      await tester.pumpAndSettle();
      expect(recommendation, findsNothing);
      await tab(tester, '요리');
      await tester.tap(find.text('전체 레시피'));
      await tester.pumpAndSettle();
      await tofuDetails(tester);
      expect(find.text('유효 재고 0g'), findsOneWidget);
    }, () => client);
  });

  testWidgets('기한을 비운 간장은 D-day 없이 바로 조리 가능 목록에 반영된다', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final expiry = dateKey(DateTime.now());
    final stock = <Map<String, Object?>>[
      ...tofuSeasonings,
      {
        'id': 1,
        'name': '두부',
        'qty': 150,
        'unit': 'g',
        'location': '냉장',
        'expiry': expiry,
      },
      {
        'id': 2,
        'name': '대파',
        'qty': 20,
        'unit': 'g',
        'location': '냉장',
        'expiry': expiry,
      },
      {
        'id': 4,
        'name': '간장',
        'qty': 200,
        'unit': 'g',
        'location': '냉장',
        'expiry': null,
      },
    ];
    final client = MockClient((request) async {
      if (request.url.path == '/api/recipes') {
        return http.Response('{"recipes":[],"bookmarks":[]}', 200);
      }
      if (request.method == 'GET') {
        return http.Response.bytes(utf8.encode(jsonEncode(stock)), 200);
      }
      final fields = request.bodyFields;
      expect(fields['name'], '간장');
      expect(fields['unit'], 'ml');
      expect(fields['expiry'], '');
      expect(request.method, 'POST');
      stock.add({
        ...fields,
        'id': 3,
        'expiry': null,
        'qty': double.parse(fields['qty']!),
      });
      return http.Response('{}', 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      final recommendation = find.widgetWithText(ActionChip, '간장 두부조림');
      expect(recommendation, findsNothing);
      await tab(tester, '요리');
      await tester.tap(find.text('전체 레시피'));
      await tester.pumpAndSettle();
      await tofuDetails(tester);
      expect(find.textContaining('등록 단위 g · 필요 단위 ml'), findsOneWidget);
      await back(tester);
      await tab(tester, '냉장고');
      await tester.tap(find.text('재료 등록'));
      await tester.pumpAndSettle();
      await tester.enterText(ingredientField, '간');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, '간장'));
      await tester.pumpAndSettle();
      await tester.enterText(amountField, '15');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      await tab(tester, '요리');
      await tester.drag(
        find.byKey(const PageStorageKey(1)),
        const Offset(0, 1600),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('지금 가능'));
      await tester.pumpAndSettle();
      expect(recommendation, findsOneWidget);
      await tab(tester, '냉장고');
      final soyStock = find.widgetWithText(ListTile, '간장 15ml').first;
      expect(
        find.descendant(of: soyStock, matching: find.text('냉장 · 소비기한 미설정')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: soyStock, matching: find.textContaining('D-day')),
        findsNothing,
      );
      await tab(tester, '요리');
      await tester.tap(find.text('전체 레시피'));
      await tester.pumpAndSettle();
      await tofuDetails(tester);
      expect(find.text('유효 재고 15ml'), findsOneWidget);
    }, () => client);
  });

  testWidgets('까나리액젓을 검색해 선택하면 ml 단위로 등록된다', (tester) async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/recipes') {
        return http.Response('{"recipes":[],"bookmarks":[]}', 200);
      }
      if (request.method == 'GET') return http.Response('[]', 200);
      expect(request.bodyFields, containsPair('name', '까나리액젓'));
      expect(request.bodyFields, containsPair('qty', '30'));
      expect(request.bodyFields, containsPair('unit', 'ml'));
      expect(request.bodyFields, containsPair('expiry', ''));
      return http.Response('{}', 201);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tester.tap(find.text('재료 등록'));
      await tester.pumpAndSettle();
      await tester.enterText(ingredientField, '액젓');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, '멸치액젓'), findsOneWidget);
      expect(find.widgetWithText(MenuItemButton, '두부'), findsNothing);
      await tester.tap(find.widgetWithText(MenuItemButton, '까나리액젓'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(ingredientField);
      expect(field.controller!.text, '까나리액젓');
      final unit = tester.widget<DropdownButton<String>>(
        find.byKey(const ValueKey('stock-unit')),
      );
      expect(unit.value, 'ml');
      await tester.enterText(amountField, '30');
      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();
      expect(amountField, findsNothing);
    }, () => client);
  });

  testWidgets('간장 달걀밥 조리 확인에서 사용량을 저장하고 냉장고와 챗봇을 갱신한다', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stock = [
      {
        'id': 1,
        'name': '밥',
        'qty': 180,
        'unit': 'g',
        'location': '냉장',
        'expiry': null,
      },
      {
        'id': 2,
        'name': '달걀',
        'qty': 2,
        'unit': '개',
        'location': '냉장',
        'expiry': null,
      },
      {
        'id': 3,
        'name': '간장',
        'qty': 25,
        'unit': 'ml',
        'location': '실온',
        'expiry': null,
      },
    ];
    var cooked = 0;
    var chatRequests = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/api/recipes') {
        return http.Response('{"recipes":[],"bookmarks":[]}', 200);
      }
      if (request.method == 'GET') {
        return http.Response.bytes(utf8.encode(jsonEncode(stock)), 200);
      }
      if (request.url.path == '/api/chat') {
        expect(request.method, 'POST');
        final turns = jsonDecode(utf8.decode(request.bodyBytes)) as List;
        final firstQuestion = {'role': 'user', 'text': '파이썬 코드 작성해 줘'};
        const firstReply = '음식과 요리에 관한 질문만 답할 수 있어요.';
        if (chatRequests++ == 0) {
          expect(turns, [firstQuestion]);
          return http.Response.bytes(
            utf8.encode(jsonEncode({'reply': firstReply})),
            200,
          );
        }
        expect(turns, [
          firstQuestion,
          {'role': 'model', 'text': firstReply},
          {'role': 'user', 'text': '간장 계란밥 만드는 법'},
        ]);
        return http.Response.bytes(
          utf8.encode(jsonEncode({'reply': '부족한 재료는 밥과 간장이에요. 다른 메뉴로 [[바질 파스타]]도 있어요.'})),
          200,
        );
      }
      expect(request.url.path, '/api/stock/cook');
      expect(request.method, 'POST');
      expect(request.bodyFields, containsPair('name.0', '달걀'));
      expect(request.bodyFields, containsPair('qty.0', '1'));
      expect(request.bodyFields, containsPair('count', '3'));
      expect(request.bodyFields['operation'], matches(r'^[0-9a-f]{32}$'));
      cooked++;
      stock[0]['qty'] = 0;
      stock[1]['qty'] = 1;
      stock[2]['qty'] = 0;
      return http.Response('', 204);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tab(tester, '요리');
      await tester.tap(find.widgetWithText(ActionChip, '간장 달걀밥'));
      await tester.pumpAndSettle();
      expect(find.text('필수 재료'), findsOneWidget);
      expect(find.text('선택 재료 예시 · 참기름, 버터, 통깨'), findsOneWidget);
      expect(
        find.textContaining('선택 재료와 넣는 방법은 조리 영상을 참고하세요.'),
        findsOneWidget,
      );
      expect(find.text('충족'), findsNWidgets(3));
      expect(find.textContaining('부족'), findsNothing);
      await tester.tap(find.text('조리하기'));
      await tester.pumpAndSettle();
      final eggInput = find.ancestor(
        of: find.text('달걀 사용량'),
        matching: find.byType(TextField),
      );
      await tester.enterText(eggInput, '1');
      await tester.pump();
      expect(find.text('현재 2개 → 차감 후 1개'), findsOneWidget);
      await tester.tap(find.text('조리 완료·재고 차감'));
      await tester.pumpAndSettle();
      expect(cooked, 1);
      await tab(tester, '냉장고');
      expect(find.widgetWithText(ListTile, '달걀 1개'), findsOneWidget);
      await tab(tester, '요리');
      expect(find.widgetWithText(ActionChip, '간장 달걀밥'), findsNothing);

      await tab(tester, '챗봇');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '파이썬 코드 작성해 줘');
      await tester.tap(find.byTooltip('보내기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('음식과 요리에 관한 질문만'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '간장 계란밥 만드는 법');
      await tester.tap(find.byTooltip('보내기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('부족한 재료'), findsOneWidget);
      expect(find.text('바질 파스타 · YouTube 검색'), findsOneWidget);
      expect(find.textContaining('[['), findsNothing);
      await tester.tap(find.text('간장 달걀밥 · 조리 영상 보기'));
      await tester.pumpAndSettle();
      expect(find.text('조리 영상'), findsOneWidget);
      expect(find.text('간장 달걀밥'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('간장 달걀밥 · 조리 영상 보기'), findsOneWidget);
      expect(chatRequests, 2);
    }, () => client);
  });
}
