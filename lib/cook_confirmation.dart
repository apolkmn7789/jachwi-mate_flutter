import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'domain.dart';

class CookConfirmation extends StatefulWidget {
  const CookConfirmation({
    super.key,
    required this.endpoint,
    required this.rows,
  });

  final Uri endpoint;
  final List<MatchRow> rows;

  @override
  State<CookConfirmation> createState() => _CookConfirmationState();
}

class _CookConfirmationState extends State<CookConfirmation> {
  late final inputs = [
    for (final row in widget.rows)
      TextEditingController(text: quantity(row.need.qty)),
  ];
  Map<String, String>? pending;
  bool saving = false;
  String? error;

  @override
  void dispose() {
    for (final input in inputs) {
      input.dispose();
    }
    super.dispose();
  }

  MaterialAmount? usage(int index) {
    final need = widget.rows[index].need;
    try {
      return MaterialAmount.input(
        need.name,
        inputs[index].text,
        need.unit,
        allowZero: true,
      );
    } on FormatException {
      return null;
    }
  }

  Future<void> confirm() async {
    if (saving) return;
    if (pending == null) {
      final amounts = List.generate(widget.rows.length, usage);
      if (amounts.contains(null)) {
        setState(() => error = '사용량을 숫자로 입력해 주세요.');
        return;
      }
      final used = amounts
          .whereType<MaterialAmount>()
          .where((item) => item.qty > 0)
          .toList();
      if (used.isEmpty) {
        setState(() => error = '차감할 재료의 사용량을 입력해 주세요.');
        return;
      }
      if (amounts.indexed.any(
        (entry) => entry.$2!.qty > widget.rows[entry.$1].owned,
      )) {
        setState(() => error = '보유량을 넘는 재료가 있어요.');
        return;
      }
      final random = Random.secure();
      final operation = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      pending = {
        'operation': operation,
        'count': used.length.toString(),
        for (final (index, item) in used.indexed) ...{
          'name.$index': item.name,
          'qty.$index': quantity(item.qty),
          'unit.$index': item.unit,
        },
      };
    }

    setState(() {
      saving = true;
      error = null;
    });
    try {
      final response = await http
          .post(widget.endpoint, body: pending)
          .timeout(const Duration(seconds: 8));
      if (!mounted) return;
      if (response.statusCode == 204) {
        Navigator.pop(context, true);
        return;
      }
      if (response.statusCode >= 500)
        throw StateError('HTTP ${response.statusCode}');
      final reply = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      setState(() {
        pending = null;
        error = reply['error'] as String? ?? '차감 요청을 확인해 주세요.';
      });
    } catch (_) {
      if (mounted)
        setState(() => error = '차감 결과를 확인하지 못했어요. 같은 요청을 다시 확인할 수 있어요.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        title: const Text('실제 사용량 확인'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('조리를 마친 뒤 확인하면 냉장고 재고가 차감돼요.'),
                for (final (index, row) in widget.rows.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextField(
                      controller: inputs[index],
                      enabled: pending == null,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => setState(() => error = null),
                      decoration: InputDecoration(
                        labelText: '${row.need.name} 사용량',
                        suffixText: row.need.unit,
                        helperText: switch (usage(index)) {
                          final amount? when amount.qty > row.owned =>
                            '보유량을 초과했어요.',
                          final amount? =>
                            '현재 ${quantity(row.owned)}${row.need.unit} → 차감 후 ${quantity(rounded(row.owned - amount.qty))}${row.need.unit}',
                          null => '현재 ${quantity(row.owned)}${row.need.unit}',
                        },
                      ),
                    ),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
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
            onPressed: saving ? null : confirm,
            child: Text(
              saving
                  ? '확인 중'
                  : pending != null
                  ? '다시 확인'
                  : '조리 완료·재고 차감',
            ),
          ),
        ],
      ),
    );
  }
}
