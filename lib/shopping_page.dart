import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'domain.dart';
import 'purchase_dialog.dart';

Future<List<MaterialAmount>?> selectShoppingShortages(
  BuildContext context,
  RecipeMatch match,
) {
  final missing = [
    for (final row in match.rows)
      if (row.missing > 0) row.need.withQty(row.missing),
  ];
  final selected = missing.toSet();
  return showDialog<List<MaterialAmount>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('담을 재료 선택'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in missing)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.label),
                value: selected.contains(item),
                onChanged: (checked) => update(() {
                  if (checked == true) {
                    selected.add(item);
                  } else {
                    selected.remove(item);
                  }
                }),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    missing.where(selected.contains).toList(),
                  ),
            child: const Text('선택한 재료 담기'),
          ),
        ],
      ),
    ),
  );
}

Future<void> addToBasket(Uri endpoint, List<MaterialAmount> rows) async {
  final response = await http
      .post(
        endpoint,
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(rows.map((item) => item.toMap()).toList()),
      )
      .timeout(const Duration(seconds: 8));
  if (response.statusCode != 204) throw StateError('장바구니 저장 실패');
}

class ShoppingPage extends StatefulWidget {
  const ShoppingPage({super.key, required this.endpoint, this.onStockChanged});
  final Uri endpoint;
  final Future<void> Function()? onStockChanged;
  @override
  State<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends State<ShoppingPage> {
  late Future<List<ShoppingItem>> rows = read();
  bool saving = false;
  void reload() {
    setState(() {
      rows = read();
    });
  }
  Future<List<ShoppingItem>> read() async {
    final r = await http
        .get(widget.endpoint)
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) throw StateError('장바구니 조회 실패');
    return (jsonDecode(utf8.decode(r.bodyBytes)) as List)
        .map((r) => ShoppingItem.fromMap(Map<String, Object?>.from(r)))
        .toList();
  }

  Future<void> save(Future<void> Function() operation) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await operation();
      if (mounted) reload();
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? error.message
                  : '장바구니를 변경하지 못했어요. 서버 연결을 확인해 주세요.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> manual([ShoppingItem? existing]) async {
    String name = existing?.amount.name ?? '';
    String qty = existing == null ? '1' : quantity(existing.amount.qty);
    String unit = existing?.amount.unit ?? '개';
    String? error;
    final item = await showDialog<MaterialAmount>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(existing == null ? '살 재료 추가' : '살 재료 수정'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                autofocus: true,
                maxLength: 80,
                decoration: const InputDecoration(labelText: '재료명'),
                onChanged: (v) => name = v,
              ),
              TextFormField(
                initialValue: qty,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: '구매 수량'),
                onChanged: (v) => qty = v,
              ),
              DropdownButton<String>(
                value: unit,
                isExpanded: true,
                items: [
                  for (final u in units)
                    DropdownMenuItem(value: u, child: Text(u)),
                ],
                onChanged: (v) => update(() => unit = v!),
              ),
              if (error != null) Text(error!),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  Navigator.pop(ctx, MaterialAmount.input(name, qty, unit));
                } on FormatException catch (e) {
                  update(() => error = e.message);
                }
              },
              child: Text(existing == null ? '담기' : '수정 저장'),
            ),
          ],
        ),
      ),
    );
    if (item == null || !mounted) return;
    await save(() async {
      if (existing == null) return addToBasket(widget.endpoint, [item]);
      final uri = widget.endpoint.replace(
        path: '${widget.endpoint.path}/${existing.id}/details',
      );
      final response = await http
          .put(
            uri,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode(item.toMap()),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 409)
        throw const FormatException('같은 재료가 이미 있거나 목록이 바뀌었어요. 목록을 확인해 주세요.');
      if (response.statusCode != 204) throw StateError('수정 실패');
    });
  }

  Future<void> purchase(ShoppingItem item) async {
    final refreshStock = widget.onStockChanged;
    final received = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PurchaseDialog(
        item: item,
        endpoint: widget.endpoint.replace(
          path: '${widget.endpoint.path}/${item.id}/complete',
        ),
      ),
    );
    if (mounted) reload();
    if (received == true) await refreshStock?.call();
  }

  Future<void> remove(ShoppingItem item) => save(() async {
    final uri = widget.endpoint.replace(
      path: '${widget.endpoint.path}/${item.id}',
    );
    final r = await http.delete(uri).timeout(const Duration(seconds: 8));
    if (r.statusCode != 204) throw StateError('변경 실패');
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<List<ShoppingItem>>(
    future: rows,
    builder: (context, snapshot) {
      final items = snapshot.data ?? [];
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '살 재료',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              FilledButton.icon(
                onPressed: saving ? null : () => manual(),
                icon: const Icon(Icons.add),
                label: const Text('재료 추가'),
              ),
            ],
          ),
          if (snapshot.connectionState != ConnectionState.done)
            const LinearProgressIndicator()
          else if (snapshot.hasError) ...[
            const Text('장바구니를 불러오지 못했어요. 백엔드 연결을 확인해 주세요.'),
            TextButton(
              onPressed: reload,
              child: const Text('다시 불러오기'),
            ),
          ] else if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('살 재료를 직접 추가하거나 요리 탭에서 부족한 재료를 담아 보세요.'),
            ),
          for (final done in [false, true]) ...[
            if (done && items.any((i) => i.done))
              const ListTile(title: Text('구매 완료')),
            for (final item in items.where((i) => i.done == done))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: done
                    ? const Icon(Icons.check_circle)
                    : IconButton(
                        tooltip: '구매 완료',
                        icon: const Icon(Icons.radio_button_unchecked),
                        onPressed: saving ? null : () => purchase(item),
                      ),
                title: Text(
                  item.amount.label,
                  style: done
                      ? const TextStyle(decoration: TextDecoration.lineThrough)
                      : null,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '재료 수정',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: saving ? null : () => manual(item),
                    ),
                    IconButton(
                      tooltip: '목록에서 삭제',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: saving ? null : () => remove(item),
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
    },
  );
}
