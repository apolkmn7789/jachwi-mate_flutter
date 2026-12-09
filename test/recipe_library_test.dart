import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jachwi_mate/main.dart';
import 'package:jachwi_mate/domain.dart';
import 'package:jachwi_mate/recipe_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late KitchenApp app;
  setUpAll(() async {
    app = await KitchenApp.load();
  });

  testWidgets('개인 레시피 편집에서 재료와 조리 순서를 보존하고 영상 링크를 해제한다', (tester) async {
    const original = Recipe(
      id: -1,
      title: '두부찜',
      description: '',
      minutes: 8,
      difficulty: '쉬움',
      needs: [MaterialAmount('두부', 100, 'g')],
      steps: ['찐다'],
      video: 'https://youtu.be/ctvX3rKqHhA',
    );
    Recipe? stored;
    await tester.pumpWidget(
      MaterialApp(
        home: RecipeEditorPage(
          recipe: original,
          version: 3,
          onSave:
              (
                recipe, {
                required token,
                required version,
                photo,
                required removePhoto,
              }) async {
                expect(version, 3);
                stored = recipe;
              },
        ),
      ),
    );
    final video = find.widgetWithText(TextFormField, 'YouTube 영상 주소 (선택)');
    await tester.scrollUntilVisible(
      video,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(video, '');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(stored?.video, isNull);
    expect(stored?.needs.single.label, '두부 100g');
    expect(stored?.steps, ['찐다']);
  });
  testWidgets('개인 레시피를 재료로 찾고 북마크한 뒤 마이페이지와 지금 가능에서 연다', (tester) async {
    final saved = <int>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/recipes/-1/bookmark') {
        expect(jsonDecode(request.body)['saved'], true);
        saved.add(-1);
        return http.Response('', 204);
      }
      final Object data;
      if (path == '/api/stock') {
        data = [
          {
            'id': 1,
            'name': '감자',
            'qty': 100,
            'unit': 'g',
            'location': '냉장',
            'expiry': null,
          },
        ];
      } else {
        expect(path, '/api/recipes');
        data = {
          'bookmarks': saved,
          'recipes': [
            {
              'id': -1,
              'version': 1,
              'hasPhoto': false,
              'recipe': {
                'title': '나만의 한 접시',
                'description': '',
                'needs': [
                  {'name': '감자', 'qty': 50, 'unit': 'g'},
                ],
                'steps': ['잘라서 찐다'],
                'minutes': 10,
                'difficulty': '쉬움',
                'video': null,
              },
            },
          ],
        };
      }
      return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
    });
    await http.runWithClient(() async {
      Future<void> tapText(String text) async {
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      await tapText('요리');
      expect(find.widgetWithText(ActionChip, '나만의 한 접시'), findsOneWidget);
      await tapText('전체 레시피');
      await tester.enterText(find.byType(TextField), '감자');
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(ListTile, '나만의 한 접시');
      await tester.ensureVisible(tile);
      await tester.tap(
        find.descendant(of: tile, matching: find.byTooltip('북마크 저장')),
      );
      await tester.pumpAndSettle();
      await tapText('마이페이지');
      await tapText('북마크');
      expect(tile, findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('잘라서 찐다'), findsOneWidget);
      expect(find.byTooltip('북마크 해제'), findsOneWidget);
    }, () => client);
  });
}
