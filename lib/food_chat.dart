import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'domain.dart';

typedef ChatMessage = ({String text, bool fromUser});

final _dishMarker = RegExp(r'\[\[([^\[\]\r\n]{1,60})\]\]');
String _dishKey(String text) => searchText(text).replaceAll('계란', '달걀');

Map<String, Recipe?> _relatedDishes(
  List<Recipe> recipes,
  String question,
  String answer,
) {
  final catalog = {
    for (final recipe in recipes) _dishKey(recipe.title): recipe,
  };
  final matches = <String, Recipe?>{};
  void add(String name) {
    final key = _dishKey(name);
    if (key.isEmpty || matches.length >= 3) return;
    final recipe = catalog[key];
    matches[recipe?.title ?? name] = recipe;
  }

  for (final marker in _dishMarker.allMatches(answer)) {
    add(marker.group(1)!.trim());
  }
  for (final text in [answer, question]) {
    final normalized = _dishKey(text);
    for (final recipe in recipes) {
      if (normalized.contains(_dishKey(recipe.title))) add(recipe.title);
    }
  }
  return matches;
}

class FoodChatPage extends StatefulWidget {
  const FoodChatPage({
    super.key,
    required this.endpoint,
    required this.messages,
    required this.recipes,
    required this.onOpenRecipe,
  });

  final Uri endpoint;
  final List<ChatMessage> messages;
  final List<Recipe> recipes;
  final ValueChanged<Recipe> onOpenRecipe;

  @override
  State<FoodChatPage> createState() => _FoodChatPageState();
}

class _FoodChatPageState extends State<FoodChatPage> {
  final input = TextEditingController();
  final client = http.Client();
  String? pendingQuestion;
  bool get sending => pendingQuestion != null;

  Future<void> searchVideo(String dish) async {
    final url = Uri.https('www.youtube.com', '/results', {
      'search_query': '$dish 만드는 법',
    });
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // A device without a URL handler can reject this request.
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('YouTube를 열지 못했어요.')));
    }
  }

  Widget replyBubble(List<ChatMessage> messages, int index) {
    final answer = messages[index].text;
    final question = index > 0 ? messages[index - 1].text : '';
    var dishes = _relatedDishes(widget.recipes, question, answer);
    if (dishes.isEmpty &&
        index >= 3 &&
        RegExp(r'^(그|이|위|해당|조리|요리|유튜브|영상|동영상)').hasMatch(question) &&
        RegExp(r'영상|유튜브').hasMatch(question)) {
      dishes = _relatedDishes(
        widget.recipes,
        messages[index - 3].text,
        messages[index - 2].text,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SelectableText(
          answer.replaceAllMapped(_dishMarker, (m) => m.group(1)!),
        ),
        if (dishes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final entry in dishes.entries)
                ActionChip(
                  avatar: Icon(
                    entry.value == null
                        ? Icons.open_in_new
                        : Icons.menu_book_outlined,
                    size: 18,
                  ),
                  label: Text(
                    entry.value == null
                        ? '${entry.key} · YouTube 검색'
                        : entry.value!.video != null
                        ? '${entry.key} · 조리 영상 보기'
                        : '${entry.key} · 레시피 보기',
                  ),
                  onPressed: () {
                    final recipe = entry.value;
                    if (recipe == null) {
                      searchVideo(entry.key);
                    } else {
                      widget.onOpenRecipe(recipe);
                    }
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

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
                          final position = messages.length - 1 - index;
                          final message = messages[position];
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
                              child: message.fromUser
                                  ? SelectableText(message.text)
                                  : replyBubble(messages, position),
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
