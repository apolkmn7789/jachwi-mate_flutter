import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import 'domain.dart';
import 'cook_confirmation.dart';
import 'recipe_library.dart';
import 'android_recipe_video.dart';

class CookingPage extends StatefulWidget {
  const CookingPage({
    super.key,
    required this.recipe,
    required this.onAddMissing,
    required this.match,
    required this.stocks,
    required this.bookmarkAction,
    this.recipeSource,
    this.optionalIngredients = const [],
    required this.cookEndpoint,
  });

  final Future<bool> Function() onAddMissing;
  final Recipe recipe;
  final List<Stock> stocks;
  final Widget bookmarkAction;
  final RecipeMatch match;
  final String? recipeSource;
  final List<String> optionalIngredients;
  final Uri cookEndpoint;

  @override
  State<CookingPage> createState() => _CookingPageState();
}

class _CookingPageState extends State<CookingPage> {
  bool adding = false;
  bool showingAndroidVideo = false;
  YoutubePlayerController? player;
  late final videoId = youtubeId(widget.recipe.video ?? '');

  @override
  void dispose() {
    player?.close();
    super.dispose();
  }

  Future<void> openYouTube() {
    final id = videoId;
    final url = id == null
        ? Uri.https('www.youtube.com', '/results', {
            'search_query': '${widget.recipe.title} 만드는 법',
          })
        : Uri.https('www.youtube.com', '/watch', {'v': id});
    return openExternal(url, 'YouTube를 열지 못했어요.');
  }

  Future<void> openExternal(Uri url, String failureMessage) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The browser or device can decline to open a new window.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(failureMessage)));
  }

  Future<void> confirmCooking() async {
    final completed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CookConfirmation(
        endpoint: widget.cookEndpoint,
        rows: widget.match.rows,
      ),
    );
    if (mounted && completed == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    final match = widget.match;
    final theme = Theme.of(context);
    final id = videoId;
    final source = widget.recipeSource;
    final sourceIsVideo =
        source != null && id != null && youtubeId(source) == id;
    final controller = player;
    final inAppPlayback =
        kIsWeb ||
        switch (defaultTargetPlatform) {
          TargetPlatform.android ||
          TargetPlatform.iOS ||
          TargetPlatform.macOS => true,
          _ => false,
        };
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(recipe.title),
        actions: [
          widget.bookmarkAction,
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: match.ready ? confirmCooking : null,
              child: const Text('조리하기'),
            ),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (recipe.photo != null)
                  RecipePhoto(photo: recipe.photo!, height: 180),
                if (recipe.description.isNotEmpty) Text(recipe.description),
                const SizedBox(height: 6),
                Text(
                  '${recipe.minutes}분 · ${recipe.difficulty} · 1인분${match.ready ? ' · 조리 가능' : ''}',
                ),
                const SizedBox(height: 24),
                Text('조리 영상', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                if (controller != null)
                  YoutubePlayer(controller: controller, keepAlive: true),
                if (showingAndroidVideo && id != null)
                  AndroidRecipeVideo(key: ValueKey(id), videoId: id),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (id != null &&
                        controller == null &&
                        !showingAndroidVideo &&
                        inAppPlayback)
                      FilledButton.icon(
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('앱에서 영상 보기'),
                        onPressed: () => setState(() {
                          if (!kIsWeb &&
                              defaultTargetPlatform == TargetPlatform.android) {
                            showingAndroidVideo = true;
                            return;
                          }
                          player = YoutubePlayerController.fromVideoId(
                            videoId: id,
                            params: const YoutubePlayerParams(
                              showControls: true,
                            ),
                          );
                        }),
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: Text(
                        id == null
                            ? 'YouTube에서 조리 영상 찾기'
                            : sourceIsVideo
                            ? 'YouTube 원본 레시피 보기'
                            : 'YouTube에서 보기',
                      ),
                      onPressed: openYouTube,
                    ),
                    if (source != null && !sourceIsVideo)
                      TextButton.icon(
                        icon: const Icon(Icons.menu_book_outlined),
                        label: const Text('레시피 출처'),
                        onPressed: () =>
                            openExternal(Uri.parse(source), '레시피 출처를 열지 못했어요.'),
                      ),
                  ],
                ),
                if (source != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      sourceIsVideo
                          ? '영상 설명의 레시피를 앱의 1인분 분량으로 정리했어요.'
                          : '공개 레시피를 바탕으로 1인분 분량을 정리했어요. 영상은 같은 메뉴의 조리 예시예요.',
                    ),
                  ),
                const SizedBox(height: 20),
                Text('필수 재료', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  '조리 가능 여부는 아래 필수 재료로 판단해요. 선택 재료와 넣는 방법은 조리 영상을 참고하세요.',
                ),
                if (widget.optionalIngredients.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '선택 재료 예시 · ${widget.optionalIngredients.join(', ')}',
                    ),
                  ),
                if (!match.ready)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_shopping_cart),
                    label: const Text('부족한 재료 담기'),
                    onPressed: adding
                        ? null
                        : () async {
                            setState(() => adding = true);
                            final added = await widget.onAddMissing();
                            if (!mounted) return;
                            setState(() => adding = false);
                            if (added &&
                                ModalRoute.of(context)?.isCurrent == true)
                              Navigator.pop(context);
                          },
                  ),
                for (final row in match.rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(row.need.label),
                    subtitle: Text(_stockMatchLabel(row, widget.stocks)),
                    trailing: Text(
                      row.missing == 0
                          ? '충족'
                          : '${quantity(row.missing)}${row.need.unit} 부족',
                    ),
                  ),
                const Divider(height: 32),
                Text('조리 순서', style: theme.textTheme.titleLarge),
                for (final (index, instruction) in recipe.steps.indexed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      radius: 15,
                      child: Text('${index + 1}'),
                    ),
                    title: Text(instruction),
                  ),
              ],
            ),
          ),
        ),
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
