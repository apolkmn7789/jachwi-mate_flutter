import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

typedef ChatMessage = ({String text, bool fromUser});

class FoodChatPage extends StatefulWidget {
  const FoodChatPage({
    super.key,
    required this.endpoint,
    required this.messages,
  });

  final Uri endpoint;
  final List<ChatMessage> messages;

  @override
  State<FoodChatPage> createState() => _FoodChatPageState();
}

class _FoodChatPageState extends State<FoodChatPage> {
  final input = TextEditingController();
  final client = http.Client();
  String? pendingQuestion;
  bool get sending => pendingQuestion != null;

  @override
  void dispose() {
    input.dispose();
    client.close();
    super.dispose();
  }

  Future<void> send(String question) async {
    final text = question.trim();
    if (sending || text.isEmpty || text.length > 300) return;
    final messages = widget.messages;
    final historyStart = messages.length > 6 ? messages.length - 6 : 0;
    final turns = [
      for (final message in messages.skip(historyStart))
        {
          'role': message.fromUser ? 'user' : 'model',
          'text': message.text.length > 1200
              ? String.fromCharCodes(message.text.runes.take(600))
              : message.text,
        },
      {'role': 'user', 'text': text},
    ];
    setState(() => pendingQuestion = text);
    input.clear();
    String? reply;
    String error = 'Gemini 답변을 받지 못했어요. 다시 시도해 주세요.';
    try {
      final response = await client
          .post(
            widget.endpoint,
            headers: {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode(turns),
          )
          .timeout(const Duration(seconds: 35));
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Map<String, dynamic>) {
        final answer = data['reply'];
        final message = data['error'];
        if (response.statusCode == 200 &&
            answer is String &&
            answer.isNotEmpty) {
          reply = answer;
        } else if (message is String) {
          error = message;
        }
      }
    } on TimeoutException {
      error = 'Gemini 응답 시간이 초과됐어요. 다시 시도해 주세요.';
    } on http.ClientException {
      error = '백엔드에 연결할 수 없어요. 서버가 켜져 있는지 확인해 주세요.';
    } on FormatException {
      // Keep the generic error if the server returned a non-JSON response.
    }
    final answer = reply;
    if (!mounted) return;
    setState(() {
      pendingQuestion = null;
      if (answer != null) {
        messages.addAll([
          (text: text, fromUser: true),
          (text: answer, fromUser: false),
        ]);
      } else {
        input.text = text;
      }
    });
    if (answer == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = pendingQuestion;
    final messages = [
      ...widget.messages,
      if (pending != null) (text: pending, fromUser: true),
    ];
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
                                  onPressed: sending
                                      ? null
                                      : () => send(example),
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
              if (sending)
                const LinearProgressIndicator(semanticsLabel: 'Gemini 답변 생성 중'),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          enabled: !sending,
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
                        onPressed: sending ? null : () => send(input.text),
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
