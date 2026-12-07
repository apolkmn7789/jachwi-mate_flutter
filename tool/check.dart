import 'dart:convert';
import 'dart:io';

import '../lib/domain.dart';
import '../lib/seed.dart';

void main(List<String> args) {
  final day = DateTime(2026, 12, 7);
  const tofu = MaterialAmount('두부', 150, 'g');
  const rows = [
    Stock(1, MaterialAmount('두부', 100, 'g'), '냉장', '2026-12-09'),
    Stock(2, MaterialAmount('두부', 200, 'g'), '냉장', '2026-12-06'),
    Stock(3, MaterialAmount('간장', 5, 'ml'), '실온', null),
    Stock(4, MaterialAmount('두부', 1, '개'), '냉장', '2026-12-10'),
    Stock(5, MaterialAmount('대파', 50, 'g'), '냉장', '2026-12-07'),
  ];
  final match = compareAmounts([tofu, const MaterialAmount('파', 20, 'g'),
    const MaterialAmount('간장', 15, 'ml')], rows, day);
  var passed = 0;
  void check(String label, bool result) {
    if (!result) throw StateError('실패 · $label');
    stdout.writeln('통과 · $label');
    passed++;
  }
  check('두부 150g 필요, 유효 재고 100g → 50g 부족', match.rows.first.missing == 50);
  check('기한 경과 재고 제외, 미설정 간장은 임박 표시 없이 합산',
      usableStock(rows, day).length == 4 &&
      match.rows[2].owned == 5 && !match.rows[2].urgent);
  check('개 단위 두부를 g에 합산하지 않음', match.rows.first.unitMismatch && match.rows.first.owned == 100);
  check('대파와 파를 같은 재료로 인식', match.rows[1].owned == 50);
  check('세 재료 중 한 종류 충족 → 일치율 33%, 조리 불가', match.score == 33 && !match.ready);
  check('1kg을 1000g으로 환산', MaterialAmount.input('두부', '1', 'kg').qty == 1000);
  check('소비기한이 오늘인 대파부터 사용', usableStock(rows, day).first.id == 5);
  check('유튜브 짧은 링크 인식', youtubeId('https://youtu.be/abcdefghijk') == 'abcdefghijk');
  check('기본 레시피 20개와 재료 데이터 읽기', starterRecipes.length == 20 &&
      starterRecipes.every((recipe) => recipe.$5.split(',').every((line) {
        final fields = line.split('/');
        return fields.length == 3 && MaterialAmount.input(fields[0], fields[1], fields[2]).qty > 0;
      })));
  check('기본 레시피 20개에 원문 출처와 조리 영상 연결',
      starterRecipes.every((recipe) =>
          Uri.tryParse(starterRecipeSources[recipe.$1] ?? '')?.isScheme('https') == true &&
          youtubeId('https://youtu.be/${starterCookingVideos[recipe.$1]}') != null));
  final friedRice = starterRecipes.singleWhere((recipe) => recipe.$1 == '참치 김치볶음밥');
  final friedRiceNeeds = friedRice.$5.split(',').map((line) {
    final fields = line.split('/');
    return MaterialAmount.input(fields[0], fields[1], fields[2]);
  }).toList();
  final baseStock = [
    const Stock(1, MaterialAmount('참치', 80, 'g'), '실온', null),
    const Stock(2, MaterialAmount('김치', 70, 'g'), '냉장', null),
    const Stock(3, MaterialAmount('밥', 180, 'g'), '냉장', null),
  ];
  final withoutSeasonings = compareAmounts(friedRiceNeeds, baseStock, day);
  check('참치 김치볶음밥은 주요 양념까지 있어야 조리 가능',
      !withoutSeasonings.ready && withoutSeasonings.score == 50 &&
      withoutSeasonings.rows.where((row) => row.missing > 0).map((row) => row.need.name).join(',') == '설탕,간장,고춧가루' &&
      compareAmounts(friedRiceNeeds, [
        ...baseStock,
        const Stock(4, MaterialAmount('설탕', 12, 'g'), '실온', null),
        const Stock(5, MaterialAmount('간장', 15, 'ml'), '실온', null),
        const Stock(6, MaterialAmount('고춧가루', 3, 'g'), '실온', null),
      ], day).ready);
  stdout.writeln('\n자동 테스트 $passed개 통과');
  if (!args.contains('--interactive')) return;
  final tofuPrefix = RegExp(r'^두부\s*');
  final gramSuffix = RegExp(r'\s*g$', caseSensitive: false);
  while (true) {
    stdout.write('\n두부조림에 두부 150g이 필요합니다. 보유량(g)을 입력하세요. 예: 200, 200g, 두부 150g. 종료는 Enter > ');
    final raw = stdin.readLineSync(encoding: utf8);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final grams = raw.trim().replaceFirst(tofuPrefix, '').replaceFirst(gramSuffix, '');
      final stock = MaterialAmount.input('두부', grams, 'g', allowZero: true);
      final result = compareAmounts([tofu], [Stock(1, stock, '냉장', dateKey(day))], day);
      stdout.writeln(result.ready ? '두부 필요량 충족' : '두부 ${quantity(result.rows.single.missing)}g 부족');
    } on FormatException {
      stdout.writeln('두부 보유량을 g 단위로 입력해 주세요. 예: 200g');
    }
  }
}
