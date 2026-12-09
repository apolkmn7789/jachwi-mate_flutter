import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'domain.dart';
import 'recipe_editor.dart';

class RecipeLibrary extends ChangeNotifier {
  RecipeLibrary(this.endpoint);
  final Uri endpoint;
  List<Recipe> personal = [];
  Set<int> bookmarks = {};
  final Map<int, int> _versions = {};
  final Set<int> _savingBookmarks = {};
  bool loading = false;
  bool _started = false;
  bool _closed = false;
  int _request = 0;
  String? error;

  Uri _item(int id, [String suffix = '']) =>
      endpoint.replace(path: '${endpoint.path}/$id$suffix');

  Future<void> ensureLoaded() async {
    if (!_started) await load();
  }

  Future<void> load() async {
    final request = ++_request;
    _started = true;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final response = await http
          .get(endpoint)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) throw const FormatException();
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final versions = <int, int>{};
      final recipes = <Recipe>[];
      for (final row in body['recipes'] as List) {
        final data = row['recipe'] as Map;
        final id = row['id'] as int;
        final version = row['version'] as int;
        versions[id] = version;
        recipes.add(
          Recipe(
            id: id,
            title: data['title'],
            description: data['description'],
            minutes: data['minutes'],
            difficulty: data['difficulty'],
            needs: [for (final n in data['needs']) MaterialAmount.fromMap(n)],
            steps: List<String>.from(data['steps']),
            video: data['video'],
            photo: row['hasPhoto'] == true
                ? _item(
                    id,
                    '/photo',
                  ).replace(queryParameters: {'v': '$version'}).toString()
                : null,
          ),
        );
      }
      if (_closed || request != _request) return;
      personal = recipes;
      bookmarks = Set<int>.from(body['bookmarks']);
      _versions
        ..clear()
        ..addAll(versions);
    } catch (_) {
      if (!_closed && request == _request) error = '내 레시피와 북마크를 불러오지 못했어요.';
    } finally {
      if (!_closed && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> toggleBookmark(Recipe recipe) async {
    if (!_savingBookmarks.add(recipe.id)) return;
    notifyListeners();
    try {
      final saved = !bookmarks.contains(recipe.id);
      final r = await http
          .put(
            _item(recipe.id, '/bookmark'),
            headers: {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode({'saved': saved}),
          )
          .timeout(const Duration(seconds: 12));
      if (r.statusCode != 204) throw const FormatException('북마크를 변경하지 못했어요.');
      await load();
    } finally {
      _savingBookmarks.remove(recipe.id);
      if (!_closed) notifyListeners();
    }
  }

  int versionOf(int id) => _versions[id] ?? 0;

  Future<void> save(
    Recipe recipe, {
    required String token,
    required int version,
    Uint8List? photo,
    required bool removePhoto,
  }) async {
    final payload = jsonEncode({
      'createToken': token,
      'version': version,
      'recipe': {
        'title': recipe.title,
        'description': recipe.description,
        'minutes': recipe.minutes,
        'difficulty': recipe.difficulty,
        'needs': recipe.needs.map((n) => n.toMap()).toList(),
        'steps': recipe.steps,
        'video': recipe.video,
      },
      if (photo != null) 'photo': base64Encode(photo),
      'removePhoto': removePhoto,
    });
    const headers = {'Content-Type': 'application/json; charset=utf-8'};
    final r =
        await (recipe.id == 0
                ? http.post(endpoint, headers: headers, body: payload)
                : http.put(_item(recipe.id), headers: headers, body: payload))
            .timeout(const Duration(seconds: 30));
    if (r.statusCode == 409)
      throw const FormatException('다른 곳에서 레시피가 바뀌었어요. 최신 내용을 열어 다시 수정해 주세요.');
    if (r.statusCode == 413)
      throw const FormatException('5MB 이하의 사진을 선택해 주세요.');
    if (r.statusCode != 201 && r.statusCode != 204)
      throw const FormatException('레시피를 저장하지 못했어요. 입력한 내용을 확인해 주세요.');
    await load();
  }

  Future<void> delete(Recipe recipe, int version) async {
    final r = await http
        .delete(_item(recipe.id), headers: {'If-Match': '"$version"'})
        .timeout(const Duration(seconds: 12));
    if (r.statusCode == 409) {
      await load();
      throw const FormatException('다른 곳에서 레시피가 바뀌었어요. 목록을 확인해 주세요.');
    }
    if (r.statusCode != 204) throw const FormatException('레시피를 삭제하지 못했어요.');
    await load();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

class RecipePhoto extends StatelessWidget {
  const RecipePhoto({super.key, required this.photo, this.height = 180});
  final String photo;
  final double height;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Image.network(
      photo,
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const Padding(
        padding: EdgeInsets.all(16),
        child: Text('사진을 불러오지 못했어요.'),
      ),
    ),
  );
}

class RecipeBookmarkButton extends StatelessWidget {
  const RecipeBookmarkButton({
    super.key,
    required this.library,
    required this.recipe,
  });
  final RecipeLibrary library;
  final Recipe recipe;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final marked = library.bookmarks.contains(recipe.id);
      return IconButton(
        tooltip: marked ? '북마크 해제' : '북마크 저장',
        icon: Icon(marked ? Icons.bookmark : Icons.bookmark_outline),
        onPressed:
            library.loading ||
                library.error != null ||
                library._savingBookmarks.contains(recipe.id)
            ? null
            : () async {
                try {
                  await library.toggleBookmark(recipe);
                } catch (_) {
                  if (context.mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('북마크를 변경하지 못했어요. 다시 시도해 주세요.'),
                      ),
                    );
                }
              },
      );
    },
  );
}

class RecipeLibraryPage extends StatefulWidget {
  const RecipeLibraryPage({
    super.key,
    required this.library,
    required this.builtIns,
    required this.myPage,
    required this.onOpen,
    this.matchFor,
  });
  final RecipeLibrary library;
  final List<Recipe> builtIns;
  final bool myPage;
  final ValueChanged<Recipe> onOpen;
  final RecipeMatch Function(Recipe)? matchFor;
  @override
  State<RecipeLibraryPage> createState() => _RecipeLibraryPageState();
}

class _RecipeLibraryPageState extends State<RecipeLibraryPage> {
  bool bookmarkedOnly = false;
  String query = '';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.library.ensureLoaded();
    });
  }

  Future<void> edit([Recipe? recipe]) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RecipeEditorPage(
          recipe: recipe,
          version: widget.library.versionOf(recipe?.id ?? 0),
          onSave: widget.library.save,
        ),
      ),
    );
  }

  Future<void> remove(Recipe recipe) async {
    final version = widget.library.versionOf(recipe.id);
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('레시피 삭제'),
        content: Text('${recipe.title} 레시피를 삭제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await widget.library.delete(recipe, version);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e is FormatException ? e.message : '레시피를 삭제하지 못했어요.'),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.library,
    builder: (context, _) {
      final library = widget.library;
      final key = nameKey(query);
      final all = [...library.personal, ...widget.builtIns];
      final visible = all.where((r) {
        if (widget.myPage &&
            (bookmarkedOnly ? !library.bookmarks.contains(r.id) : r.builtIn))
          return false;
        return key.isEmpty ||
            nameKey(r.title).contains(key) ||
            r.needs.any((n) => n.key.contains(key));
      }).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.myPage) ...[
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: () => edit(),
                icon: const Icon(Icons.add),
                label: const Text('레시피 작성'),
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('내 레시피')),
                ButtonSegment(value: true, label: Text('북마크')),
              ],
              selected: {bookmarkedOnly},
              onSelectionChanged: (s) =>
                  setState(() => bookmarkedOnly = s.single),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: '제목 또는 재료 검색',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => query = v),
          ),
          const SizedBox(height: 8),
          if (library.loading) const LinearProgressIndicator(),
          if (library.error != null)
            Row(
              children: [
                Expanded(child: Text(library.error!)),
                TextButton(onPressed: library.load, child: const Text('다시 시도')),
              ],
            ),
          if (visible.isEmpty && !library.loading && library.error == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                key.isNotEmpty
                    ? '검색 결과가 없어요.'
                    : bookmarkedOnly
                    ? '북마크한 레시피가 없어요.'
                    : '작성한 레시피가 없어요.',
              ),
            ),
          for (final recipe in visible) _tile(recipe),
        ],
      );
    },
  );

  Widget _tile(Recipe recipe) {
    final match = widget.matchFor?.call(recipe);
    final missing = match?.rows.where((row) => row.missing > 0).length;
    return Card(
      child: ListTile(
        title: Text(recipe.title),
        subtitle: Text(
          '${recipe.minutes}분 · ${recipe.difficulty}${missing == null
              ? ''
              : missing == 0
              ? ' · 지금 가능'
              : ' · 부족한 재료 $missing종'}',
        ),
        onTap: () => widget.onOpen(recipe),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            RecipeBookmarkButton(library: widget.library, recipe: recipe),
            if (!recipe.builtIn && widget.myPage)
              PopupMenuButton<String>(
                tooltip: '레시피 관리',
                onSelected: (action) =>
                    action == 'edit' ? edit(recipe) : remove(recipe),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('수정')),
                  PopupMenuItem(value: 'delete', child: Text('삭제')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
