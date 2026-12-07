import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;

import 'domain.dart';
import 'cooking_page.dart';
import 'food_chat.dart';
import 'seed.dart';
import 'shopping_page.dart';
import 'use_up_view.dart';

void main() => runApp(const KitchenApp());

const serverUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:8787',
);

class KitchenApp extends StatelessWidget {
  const KitchenApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '자취메이트',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff23503a)),
    ),
    home: const FridgePage(),
  );
}

class FridgePage extends StatefulWidget {
  const FridgePage({super.key});
  @override
  State<FridgePage> createState() => _FridgePageState();
}

enum CookingMode { ready, useUp, all }

class _FridgePageState extends State<FridgePage> {
  final endpoint = Uri.parse('$serverUrl/api/stock');
  final recipeNeeds = [
    for (final recipe in starterRecipes)
      recipe.$5.split(',').map((line) {
        final fields = line.split('/');
        return MaterialAmount.input(fields[0], fields[1], fields[2]);
      }).toList(),
  ];
  final recipeUnits = <String, Set<String>>{};
  final chatMessages = <ChatMessage>[];
  List<Stock> stock = [];
  String? error;
  String? locationFilter;
  bool busy = true;
  bool showAllStock = false;
  int recipeIndex = 1;
  int tab = 0;
  CookingMode cookingMode = CookingMode.ready;
  bool adding = false;
  Uri get shoppingEndpoint => endpoint.replace(path: '/api/shopping');

  Future<bool> addMissing(RecipeMatch match) async {
    if (adding) return false;
    setState(() => adding = true);
    try {
      await addToBasket(shoppingEndpoint, [
        for (final row in match.rows)
          if (row.missing > 0) row.need.withQty(row.missing),
      ]);
      if (!mounted) return false;
      setState(() => tab = 2);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('부족한 재료를 장바구니에 담았어요.')));
      return true;
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('장바구니에 담지 못했어요. 다시 시도해 주세요.')),
        );
      return false;
    } finally {
      if (mounted) setState(() => adding = false);
    }
  }

  @override
  void initState() {
    super.initState();
    for (final amount in recipeNeeds.expand((needs) => needs)) {
      (recipeUnits[amount.key] ??= {}).add(amount.unit);
    }
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final response = await http
          .get(endpoint)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200)
        throw StateError('HTTP ${response.statusCode}');
      final rows = jsonDecode(utf8.decode(response.bodyBytes)) as List;
      final loaded = rows
          .map((row) => Stock.fromMap(Map<String, Object?>.from(row)))
          .toList();
      if (mounted) setState(() => stock = loaded);
    } catch (_) {
      if (mounted) setState(() => error = '재고를 불러오지 못했어요. 서버 연결을 확인해 주세요.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Stock? item]) async {
    final ingredientNames = <String>{
      ...commonNames,
      ...pantryIngredients,
      ...liquidIngredients,
      for (final needs in recipeNeeds)
        for (final amount in needs) amount.name,
      for (final row in stock) row.amount.name,
    }.toList()..sort();
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => StockEditor(
        endpoint: endpoint,
        item: item,
        recipeUnits: recipeUnits,
        ingredientNames: ingredientNames,
      ),
    );
    if (saved == true && mounted) await load();
  }

  Recipe recipeAt(int index) {
    final (title, description, minutes, difficulty, _, steps) =
        starterRecipes[index];
    final videoId = starterCookingVideos[title];
    return Recipe(
      id: index + 1,
      title: title,
      description: description,
      minutes: minutes,
      difficulty: difficulty,
      needs: recipeNeeds[index],
      steps: steps.split('|'),
      builtIn: true,
      video: videoId == null
          ? null
          : 'https://www.youtube.com/watch?v=$videoId',
    );
  }

  Future<void> openRecipe(int index, RecipeMatch match) async {
    setState(() => recipeIndex = index);
    final recipe = recipeAt(index);
    final completed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CookingPage(
          onAddMissing: () => addMissing(match),
          recipe: recipe,
          match: match,
          recipeSource: starterRecipeSources[recipe.title],
          optionalIngredients:
              starterOptionalIngredients[recipe.title] ?? const [],
          cookEndpoint: endpoint.replace(path: '${endpoint.path}/cook'),
        ),
      ),
    );
    if (completed == true && mounted) {
      await load();
      if (mounted && error == null)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('사용한 재료를 냉장고에서 차감했어요.')));
    }
  }

  Future<void> deleteStock(Stock item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('재고 삭제'),
        content: Text('${item.amount.label} 재고를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => busy = true);
    try {
      final response = await http
          .delete(endpoint.replace(path: '${endpoint.path}/${item.id}'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 204 && response.statusCode != 404) {
        throw StateError('HTTP ${response.statusCode}');
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('삭제 결과를 확인하지 못했어요.')));
    }
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final recipe = starterRecipes[recipeIndex];
    final normalized = stock
        .map(
          (s) => Stock(
            s.id,
            MaterialAmount.input(
              s.amount.name,
              s.amount.qty.toString(),
              s.amount.unit,
              allowZero: true,
            ),
            s.location,
            s.expiry,
          ),
        )
        .toList();
    final today = DateTime.now();
    final matches = [
      for (final needs in recipeNeeds) compareAmounts(needs, normalized, today),
    ];
    final match = matches[recipeIndex];
    final ranked = List.generate(matches.length, (index) => index)
      ..sort((a, b) {
        final first = matches[a];
        final second = matches[b];
        if (first.ready != second.ready) return first.ready ? -1 : 1;
        final byScore = second.score.compareTo(first.score);
        if (byScore != 0) return byScore;
        final byUrgency = second.urgent.compareTo(first.urgent);
        if (byUrgency != 0) return byUrgency;
        final byTime = starterRecipes[a].$3.compareTo(starterRecipes[b].$3);
        return byTime == 0 ? a.compareTo(b) : byTime;
      });
    final ready = ranked.where((index) => matches[index].ready).toList();
    final visibleStock =
        stock
            .where(
              (item) =>
                  item.amount.qty > 0 &&
                  (locationFilter == null || item.location == locationFilter),
            )
            .toList()
          ..sort(compareStockExpiry);
    const previewLimit = 5;
    final displayedStock = showAllStock
        ? visibleStock
        : visibleStock.take(previewLimit);
    return Scaffold(
      appBar: tab == 3
          ? null
          : AppBar(
              title: Text(['자취메이트', '요리', '장바구니'][tab]),
              actions: [
                if (tab != 2)
                  IconButton(
                    onPressed: busy ? null : load,
                    tooltip: '새로고침',
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          ScaffoldMessenger.of(context).removeCurrentSnackBar();
          setState(() => tab = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.kitchen_outlined),
            label: '냉장고',
          ),
          NavigationDestination(icon: Icon(Icons.restaurant_menu), label: '요리'),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            label: '장바구니',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            label: '챗봇',
          ),
        ],
      ),
      body: IndexedStack(
        index: tab == 3 ? 1 : 0,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: tab == 2
                  ? ShoppingPage(endpoint: shoppingEndpoint)
                  : busy
                  ? const Center(child: CircularProgressIndicator())
                  : error != null
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error!),
                        TextButton(onPressed: load, child: const Text('다시 연결')),
                      ],
                    )
                  : ListView(
                      key: PageStorageKey(tab),
                      padding: const EdgeInsets.all(20),
                      children: [
                        if (tab == 0) ...[
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '내 냉장고',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                              ),
                              FilledButton.icon(
                                onPressed: () => edit(),
                                icon: const Icon(Icons.add),
                                label: const Text('재료 등록'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final location in [null, ...locations])
                                ChoiceChip(
                                  label: Text(location ?? '전체'),
                                  selected: locationFilter == location,
                                  onSelected: (_) => setState(() {
                                    locationFilter = location;
                                    showAllStock = false;
                                  }),
                                ),
                            ],
                          ),
                          if (visibleStock.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Text('등록한 재료가 아직 없어요.'),
                            ),
                          for (final s in displayedStock)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(s.amount.label),
                              subtitle: Text(
                                '${s.location} · ${s.expiry == null ? '소비기한 미설정' : '소비기한 ${s.expiry} · ${expiryLabel(s.expiry)}'}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () => edit(s),
                                    tooltip: '재고 수정',
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    onPressed: () => deleteStock(s),
                                    tooltip: '재고 삭제',
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                          if (visibleStock.length > previewLimit)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () => setState(
                                  () => showAllStock = !showAllStock,
                                ),
                                icon: Icon(
                                  showAllStock
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                ),
                                label: Text(
                                  showAllStock
                                      ? '접기'
                                      : '자세히 보기 (${visibleStock.length}개)',
                                ),
                              ),
                            ),
                        ] else ...[
                          SegmentedButton<CookingMode>(
                            segments: const [
                              ButtonSegment(
                                value: CookingMode.ready,
                                label: Text('지금 가능'),
                              ),
                              ButtonSegment(
                                value: CookingMode.useUp,
                                label: Text('재료 소진'),
                              ),
                              ButtonSegment(
                                value: CookingMode.all,
                                label: Text('전체 레시피'),
                              ),
                            ],
                            showSelectedIcon: false,
                            selected: {cookingMode},
                            onSelectionChanged: (v) =>
                                setState(() => cookingMode = v.single),
                          ),
                          const SizedBox(height: 20),
                          if (cookingMode == CookingMode.useUp)
                            UseUpView(
                              stock: normalized,
                              recipes: List.generate(matches.length, recipeAt),
                              onOpen: (i) => openRecipe(i, matches[i]),
                            )
                          else if (cookingMode == CookingMode.ready) ...[
                            Text(
                              '지금 만들 수 있는 요리',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 8),
                            if (ready.isEmpty)
                              const Text('현재 재고로 바로 만들 수 있는 요리가 없어요.')
                            else
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  for (final index in ready)
                                    ActionChip(
                                      avatar: const Icon(
                                        Icons.restaurant_menu_outlined,
                                      ),
                                      label: Text(starterRecipes[index].$1),
                                      onPressed: () =>
                                          openRecipe(index, matches[index]),
                                    ),
                                ],
                              ),
                          ] else ...[
                            DropdownButton<int>(
                              isExpanded: true,
                              value: recipeIndex,
                              items: [
                                for (final index in ranked)
                                  DropdownMenuItem(
                                    value: index,
                                    child: Text(
                                      '${starterRecipes[index].$1} · ${matches[index].score}%',
                                    ),
                                  ),
                              ],
                              onChanged: (i) {
                                if (i != null) setState(() => recipeIndex = i);
                              },
                            ),
                            Text(
                              '${recipe.$3}분 · ${recipe.$4} · 재료 일치율 ${match.score}%',
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                icon: const Icon(Icons.menu_book_outlined),
                                label: const Text('레시피·영상 보기'),
                                onPressed: () => openRecipe(recipeIndex, match),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              match.ready ? '조리 가능' : '부족한 재료가 있어요',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (!match.ready)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton.icon(
                                  onPressed: adding
                                      ? null
                                      : () => addMissing(match),
                                  icon: const Icon(Icons.add_shopping_cart),
                                  label: const Text('부족한 재료 담기'),
                                ),
                              ),
                            for (final row in match.rows)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(row.need.label),
                                subtitle: Text(
                                  _stockMatchLabel(row, normalized),
                                ),
                                trailing: Text(
                                  row.missing == 0
                                      ? '충족'
                                      : '${quantity(row.missing)}${row.need.unit} 부족',
                                ),
                              ),
                          ],
                        ],
                      ],
                    ),
            ),
          ),
          FoodChatPage(
            endpoint: endpoint.replace(path: '/api/chat'),
            messages: chatMessages,
          ),
        ],
      ),
    );
  }
}

String _stockMatchLabel(MatchRow row, List<Stock> stock) {
  final available = '유효 재고 ${quantity(row.owned)}${row.need.unit}';
  if (row.missing == 0) return available;
  final matchingName = stock.where(
    (item) => item.amount.key == row.need.key && item.amount.qty > 0,
  );
  final otherUnits = matchingName
      .map((item) => item.amount.unit)
      .where((unit) => unit != row.need.unit)
      .toSet();
  if (otherUnits.isEmpty) return available;
  return '$available\n등록 단위 ${otherUnits.join(', ')} · 필요 단위 ${row.need.unit}';
}

class StockEditor extends StatefulWidget {
  const StockEditor({
    super.key,
    required this.endpoint,
    required this.recipeUnits,
    required this.ingredientNames,
    this.item,
  });
  final Uri endpoint;
  final Map<String, Set<String>> recipeUnits;
  final List<String> ingredientNames;
  final Stock? item;
  @override
  State<StockEditor> createState() => _StockEditorState();
}

class _StockEditorState extends State<StockEditor> {
  late final ingredient = TextEditingController(text: widget.item?.amount.name);
  late final amount = TextEditingController(
    text: widget.item == null ? '' : quantity(widget.item!.amount.qty),
  );
  final amountFocus = FocusNode();
  late final choices = [
    for (final name in widget.ingredientNames)
      DropdownMenuEntry(value: name, label: name),
  ];
  late String unit = widget.item?.amount.unit ?? 'g';
  late String ingredientKey;
  late String location = widget.item?.location ?? '냉장';
  late String? expiry = widget.item?.expiry;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    ingredientKey = nameKey(ingredient.text);
    ingredient.addListener(updateSuggestedUnit);
  }

  void updateSuggestedUnit() {
    final key = nameKey(ingredient.text);
    if (key == ingredientKey) return;
    ingredientKey = key;
    final suggested = widget.recipeUnits[key];
    setState(() {
      if (liquidIngredients.any((name) => nameKey(name) == key)) {
        unit = 'ml';
      } else {
        unit = suggested?.length == 1 ? suggested!.single : 'g';
      }
    });
  }

  @override
  void dispose() {
    ingredient.dispose();
    amount.dispose();
    amountFocus.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final name = ingredient.text.trim();
    final raw = amount.text.trim();
    try {
      MaterialAmount.input(name, raw, unit);
    } on FormatException catch (failure) {
      setState(() => error = failure.message);
      return;
    }
    final body = {
      'name': name,
      'qty': raw,
      'unit': unit,
      'location': location,
      'expiry': expiry ?? '',
    };
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final item = widget.item;
      final request = item == null
          ? http.post(widget.endpoint, body: body)
          : http.put(Uri.parse('${widget.endpoint}/${item.id}'), body: body);
      final response = await request.timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (response.statusCode ~/ 100 == 2) {
        Navigator.pop(context, true);
      } else {
        setState(
          () => error =
              jsonDecode(utf8.decode(response.bodyBytes))['error'] ??
              '저장에 실패했어요.',
        );
      }
    } catch (_) {
      if (mounted)
        setState(() => error = '저장 결과를 확인할 수 없어요. 창을 닫고 재고를 새로고침해 주세요.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(widget.item == null ? '재료 등록' : '재고 수정'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownMenu<String>(
                key: const ValueKey('ingredient-select'),
                controller: ingredient,
                enabled: !saving,
                requestFocusOnTap: true,
                enableFilter: true,
                expandedInsets: EdgeInsets.zero,
                menuHeight: 232,
                label: const Text('재료 검색·선택'),
                hintText: '간장, 두부, 마늘, 파',
                helperText: '목록에 없으면 이름을 직접 입력하세요.',
                dropdownMenuEntries: choices,
                filterCallback: (entries, text) {
                  final key = nameKey(text);
                  return entries
                      .where((entry) => nameKey(entry.value).contains(key))
                      .toList();
                },
                onSelected: (name) {
                  if (name != null) amountFocus.requestFocus();
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('stock-amount'),
                      controller: amount,
                      focusNode: amountFocus,
                      enabled: !saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: '보유량',
                        hintText: '예시 150',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Semantics(
                    label: '단위',
                    child: DropdownButton<String>(
                      key: const ValueKey('stock-unit'),
                      value: unit,
                      items: [
                        for (final option in units)
                          DropdownMenuItem(value: option, child: Text(option)),
                      ],
                      onChanged: saving
                          ? null
                          : (value) => setState(() => unit = value!),
                    ),
                  ),
                ],
              ),
              DropdownButton<String>(
                value: location,
                items: [
                  for (final l in locations)
                    DropdownMenuItem(value: l, child: Text(l)),
                ],
                onChanged: saving ? null : (v) => setState(() => location = v!),
              ),
              TextButton.icon(
                icon: const Icon(Icons.calendar_month_outlined),
                label: Text(
                  expiry == null ? '소비기한 선택 (선택 사항)' : '소비기한 $expiry',
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final date = await showDatePicker(
                          context: context,
                          initialDate:
                              DateTime.tryParse(expiry ?? '') ?? DateTime.now(),
                          firstDate: DateTime(1),
                          lastDate: DateTime(9999, 12, 31),
                        );
                        if (mounted && date != null) {
                          setState(() => expiry = dateKey(date));
                        }
                      },
              ),
              if (expiry != null)
                TextButton(
                  onPressed: saving
                      ? null
                      : () => setState(() => expiry = null),
                  child: const Text('소비기한 지우기'),
                ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('닫기'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(saving ? '저장 중' : '저장'),
        ),
      ],
    ),
  );
}
