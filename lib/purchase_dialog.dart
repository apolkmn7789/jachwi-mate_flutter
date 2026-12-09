import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'domain.dart';

class PurchaseDialog extends StatefulWidget {
  const PurchaseDialog({super.key, required this.item, required this.endpoint});
  final ShoppingItem item;
  final Uri endpoint;

  @override
  State<PurchaseDialog> createState() => _PurchaseDialogState();
}

class _PurchaseDialogState extends State<PurchaseDialog> {
  late final qty = TextEditingController(
    text: quantity(widget.item.amount.qty),
  );
  late String unit = widget.item.amount.unit;
  String location = '냉장';
  DateTime? expiry;
  bool receive = true;
  String? pendingBody;
  String? error;
  bool saving = false;

  @override
  void dispose() {
    qty.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (saving) return;
    if (pendingBody == null) {
      Map<String, Object?>? stock;
      if (receive) {
        try {
          MaterialAmount.input(widget.item.amount.name, qty.text, unit);
        } on FormatException catch (e) {
          setState(() => error = e.message);
          return;
        }
        stock = {
          'name': widget.item.amount.name,
          'qty': double.parse(qty.text.trim()),
          'unit': unit,
          'location': location,
          'expiry': expiry == null ? null : dateKey(expiry!),
        };
      }
      final random = Random.secure();
      final operation = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      pendingBody = jsonEncode({'operationId': operation, 'stock': stock});
    }
    setState(() {
      error = null;
      saving = true;
    });
    try {
      final r = await http
          .post(
            widget.endpoint,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
            body: pendingBody,
          )
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      if (r.statusCode == 204) {
        Navigator.pop(context, receive);
        return;
      }
      if (r.statusCode >= 500) throw StateError('구매 결과 확인 실패');
      setState(() {
        pendingBody = null;
        error = r.statusCode == 409
            ? '이미 처리되었거나 장바구니가 바뀌었어요. 닫고 목록을 확인해 주세요.'
            : '구매 정보를 확인해 주세요.';
      });
    } catch (_) {
      if (mounted)
        setState(() => error = '구매 결과를 확인하지 못했어요. 같은 요청으로 다시 확인할 수 있어요.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> pickExpiry() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final selected = await showDatePicker(
      context: context,
      initialDate: expiry ?? today,
      firstDate: DateTime(today.year - 5),
      lastDate: DateTime(today.year + 10, 12, 31),
    );
    if (mounted && selected != null) setState(() => expiry = selected);
  }

  @override
  Widget build(BuildContext context) {
    final editable = pendingBody == null && !saving;
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        scrollable: true,
        title: Text('${widget.item.amount.name} 구매 완료'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('냉장고에도 넣기'),
              value: receive,
              onChanged: editable
                  ? (value) => setState(() {
                      receive = value;
                      error = null;
                    })
                  : null,
            ),
            if (receive) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qty,
                      enabled: editable,
                      decoration: const InputDecoration(labelText: '실제 구매 수량'),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: unit,
                    items: [
                      for (final value in units)
                        DropdownMenuItem(value: value, child: Text(value)),
                    ],
                    onChanged: editable
                        ? (value) => setState(() => unit = value!)
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: location,
                decoration: const InputDecoration(labelText: '보관 장소'),
                items: [
                  for (final value in locations)
                    DropdownMenuItem(value: value, child: Text(value)),
                ],
                onChanged: editable
                    ? (value) => setState(() => location = value!)
                    : null,
              ),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: editable ? pickExpiry : null,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        expiry == null ? '소비기한 선택 (선택 사항)' : dateKey(expiry!),
                      ),
                    ),
                  ),
                  if (expiry != null)
                    IconButton(
                      tooltip: '소비기한 지우기',
                      icon: const Icon(Icons.clear),
                      onPressed: editable
                          ? () => setState(() => expiry = null)
                          : null,
                    ),
                ],
              ),
            ],
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: saving
                ? null
                : () => Navigator.pop(context, pendingBody != null && receive),
            child: const Text('닫기'),
          ),
          FilledButton(
            onPressed: saving ? null : submit,
            child: Text(
              saving
                  ? '저장 중'
                  : pendingBody != null
                  ? '다시 확인'
                  : receive
                  ? '입고하고 완료'
                  : '완료만 표시',
            ),
          ),
        ],
      ),
    );
  }
}
