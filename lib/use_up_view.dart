import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'domain.dart';

class UseUpView extends StatefulWidget {
  const UseUpView({
    super.key,
    required this.stock,
    required this.recipes,
    required this.onOpen,
  });
  final List<Stock> stock;
  final List<Recipe> recipes;
  final ValueChanged<int> onOpen;
  @override
  State<UseUpView> createState() => _UseUpViewState();
}

class _UseUpViewState extends State<UseUpView> {
  int? selectedId;
  @override
  Widget build(BuildContext context) {
    final lots = usableStock(widget.stock);
    if (lots.isEmpty) return const Text('소진할 재료가 없어요. 냉장고에 재료를 등록해 주세요.');
    final selected =
        lots.where((s) => s.id == selectedId).firstOrNull ?? lots.first;
    final options = <({int index, double used})>[];
    for (final (index, recipe) in widget.recipes.indexed) {
      final need = groupAmounts(
        recipe.needs,
      ).where((n) => n.matches(selected.amount)).firstOrNull;
      if (need != null)
        options.add((
          index: index,
          used: math.min(need.qty, selected.amount.qty),
        ));
    }
    options.sort((a, b) {
      final amount = b.used.compareTo(a.used);
      return amount != 0
          ? amount
          : widget.recipes[a.index].minutes.compareTo(
              widget.recipes[b.index].minutes,
            );
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('먼저 쓸 재료', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        DropdownButton<int>(
          value: selected.id,
          isExpanded: true,
          items: [
            for (final s in lots)
              DropdownMenuItem(
                value: s.id,
                child: Text(
                  '${s.amount.label} · ${s.expiry == null ? s.location : expiryLabel(s.expiry)}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => selectedId = v),
        ),
        const SizedBox(height: 12),
        if (options.isEmpty) Text('${selected.amount.name}을 사용하는 등록 레시피가 없어요.'),
        for (final option in options)
          Card(
            child: ListTile(
              title: Text(widget.recipes[option.index].title),
              subtitle: Text(
                '1인분 · ${quantity(option.used)}${selected.amount.unit} 사용 · ${option.used == selected.amount.qty ? '전량 소진' : '남는 양 ${quantity(selected.amount.qty - option.used)}${selected.amount.unit}'}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onOpen(option.index),
            ),
          ),
      ],
    );
  }
}
