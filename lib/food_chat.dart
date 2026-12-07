import 'package:flutter/material.dart';

import 'domain.dart';

typedef ChatMessage = ({String text, bool fromUser});

class FoodChatPage extends StatefulWidget {
  const FoodChatPage({
    super.key,
    required this.stock,
    required this.recipes,
    required this.messages,
  });

  final List<Stock> stock;
  final List<Recipe> recipes;
  final List<ChatMessage> messages;

  @override
  State<FoodChatPage> createState() => _FoodChatPageState();
}

class _FoodChatPageState extends State<FoodChatPage> {
  final input = TextEditingController();

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void send(String question) {
    final text = question.trim();
    if (text.isEmpty || text.length > 300) return;
    final answer = foodReply(text, widget.recipes, widget.stock);
    setState(
      () => widget.messages.addAll([
        (text: text, fromUser: true),
        (text: answer, fromUser: false),
      ]),
    );
    input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.messages;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('음식 챗봇')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            children: [
              Expanded(
                child: messages.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          const Text('음식과 요리에 관한 질문을 해 보세요.'),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final example in [
                                '내 재료로 뭐 만들 수 있어?',
                                '간장 달걀밥 만드는 법',
                                '대파 대신 뭐 넣어?',
                              ])
                                ActionChip(
                                  label: Text(example),
                                  onPressed: () => send(example),
                                ),
                            ],
                          ),
                        ],
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: messages.length,
                        itemBuilder: (_, index) {
                          final message = messages[messages.length - 1 - index];
                          return Align(
                            alignment: message.fromUser
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 500),
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: message.fromUser
                                    ? theme.colorScheme.primaryContainer
                                    : theme.colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: SelectableText(message.text),
                            ),
                          );
                        },
                      ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          maxLength: 300,
                          textInputAction: TextInputAction.send,
                          onSubmitted: send,
                          decoration: const InputDecoration(
                            labelText: '음식 질문',
                            counterText: '',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: () => send(input.text),
                        icon: const Icon(Icons.send),
                        tooltip: '보내기',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String foodReply(String question, List<Recipe> recipes, List<Stock> stock) {
  final query = question
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('계란', '달걀');
  const foodOnly = '음식과 요리에 관한 질문만 답할 수 있어요. 메뉴 추천, 레시피, 재료 대체, 냉장고 재고를 물어보세요.';
  if (RegExp(r'파이썬|javascript|프로그래밍|코딩|코드작성|주식|투자|정치|숙제|수학').hasMatch(query))
    return foodOnly;
  final namedRecipe = recipes
      .where((recipe) => query.contains(nameKey(recipe.title)))
      .firstOrNull;
  final ingredientNames = <String, String>{
    for (final recipe in recipes)
      for (final item in recipe.needs) item.key: item.name,
    for (final item in stock) item.amount.key: item.amount.name,
  };
  final namedIngredient = ingredientNames.keys
      .where((key) => query.contains(key))
      .firstOrNull;

  if (query.contains('대신') || query.contains('대체')) {
    const substitutes = {
      '대파': '대파 대신 쪽파를 넣을 수 있어요. 향이 더 순해요.',
      '양파': '양파 대신 대파 흰 부분을 조금 써 보세요. 같은 단맛을 내려면 중불에서 충분히 볶아 주세요.',
      '버터': '팬에 두르는 용도라면 버터 대신 식용유를 써도 돼요. 버터 향은 줄어들어요.',
      '설탕': '볶음이나 조림에서 단맛을 낼 때는 설탕 대신 올리고당을 조금씩 넣고 간을 보세요.',
      '간장': '간장이 없으면 소금을 조금씩 넣어 짠맛을 맞출 수 있어요. 간장 향은 달라져요.',
    };
    final replaced = substitutes.keys
        .where(
          (name) => RegExp(
            '${RegExp.escape(name)}(?:을|를|은|는|이|가)?(?:대신|대체)',
          ).hasMatch(query),
        )
        .firstOrNull;
    if (namedIngredient == null && replaced == null) return foodOnly;
    return substitutes[replaced ?? namedIngredient] ??
        '어떤 재료를 어느 요리에 쓰는지 알려 주세요. 예를 들어 “달걀말이에 대파 대신 뭐 넣어?”처럼요.';
  }

  if (namedRecipe != null) {
    final match = compareAmounts(namedRecipe.needs, stock);
    final missing = match.rows.where((row) => row.missing > 0);
    return [
      '${namedRecipe.title} · 약 ${namedRecipe.minutes}분',
      '필수 재료: ${namedRecipe.needs.map((item) => item.label).join(', ')}',
      for (final (index, step) in namedRecipe.steps.indexed)
        '${index + 1}. $step',
      '',
      if (match.ready)
        '지금 등록된 재고로 만들 수 있어요.'
      else
        '부족한 재료: ${missing.map((row) => '${row.need.name} ${quantity(row.missing)}${row.need.unit}').join(', ')}',
    ].join('\n');
  }

  if (RegExp(
    r'뭐.{0,6}(먹|만들|해먹|요리)|메뉴추천|요리추천|음식추천|만들수|레시피추천|냉장고재고',
  ).hasMatch(query)) {
    final candidates = [
      for (final recipe in recipes)
        if (namedIngredient == null ||
            recipe.needs.any((item) => item.key == namedIngredient))
          (recipe: recipe, match: compareAmounts(recipe.needs, stock)),
    ]..sort((a, b) => b.match.score.compareTo(a.match.score));
    final ready = candidates.where((row) => row.match.ready).take(3).toList();
    if (ready.isNotEmpty)
      return '지금 만들 수 있는 요리는 ${ready.map((row) => row.recipe.title).join(', ')}예요. 메뉴 이름을 입력하면 조리 순서를 알려 드릴게요.';
    final closest = candidates.firstOrNull;
    if (closest != null && closest.match.score > 0) {
      final missing = closest.match.rows.where((row) => row.missing > 0);
      return '현재 재고로 가장 가까운 메뉴는 ${closest.recipe.title}이에요. 부족한 재료는 ${missing.map((row) => '${row.need.name} ${quantity(row.missing)}${row.need.unit}').join(', ')}입니다.';
    }
    return '등록한 재고만으로 바로 만들 수 있는 메뉴가 없어요. 냉장고에 있는 재료를 등록하면 다시 찾아볼 수 있어요.';
  }

  if (namedIngredient != null && RegExp(r'재고|얼마|있어|보관|기한').hasMatch(query)) {
    final items = stock
        .where(
          (item) => item.amount.key == namedIngredient && item.amount.qty > 0,
        )
        .toList();
    if (items.isEmpty)
      return '${ingredientNames[namedIngredient]} 재고가 등록되어 있지 않아요.';
    return items
        .map(
          (item) =>
              '${item.amount.label} · ${item.location} · 소비기한 ${item.expiry ?? '미설정'}',
        )
        .join('\n');
  }
  return foodOnly;
}
