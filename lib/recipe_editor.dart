import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'domain.dart';

typedef SaveRecipe =
    Future<void> Function(
      Recipe recipe, {
      required String token,
      required int version,
      Uint8List? photo,
      required bool removePhoto,
    });

class RecipeEditorPage extends StatefulWidget {
  const RecipeEditorPage({
    super.key,
    this.recipe,
    required this.version,
    required this.onSave,
  });
  final Recipe? recipe;
  final int version;
  final SaveRecipe onSave;
  @override
  State<RecipeEditorPage> createState() => _RecipeEditorPageState();
}

class _IngredientInput {
  _IngredientInput([MaterialAmount? n])
    : name = n?.name ?? '',
      qty = n == null ? '' : quantity(n.qty),
      unit = n?.unit ?? 'g';
  String name, qty, unit;
}

class _RecipeEditorPageState extends State<RecipeEditorPage> {
  late String title = widget.recipe?.title ?? '';
  late String description = widget.recipe?.description ?? '';
  late String minutes = widget.recipe?.minutes.toString() ?? '15';
  late String difficulty = widget.recipe?.difficulty ?? '쉬움';
  late String steps = widget.recipe?.steps.join('\n') ?? '';
  late String video = widget.recipe?.video ?? '';
  late final ingredients = widget.recipe == null
      ? [_IngredientInput()]
      : [for (final n in widget.recipe!.needs) _IngredientInput(n)];
  final token = base64Url.encode(
    List.generate(20, (_) => Random.secure().nextInt(256)),
  );
  Uint8List? photo;
  bool removePhoto = false;
  bool saving = false;
  String? error;
  Future<void> pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (file == null) return;
      if (await file.length() > 5 * 1024 * 1024)
        throw const FormatException('5MB 이하의 JPEG 또는 PNG 사진을 선택해 주세요.');
      final bytes = await file.readAsBytes();
      final jpeg =
          bytes.length >= 3 &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[2] == 255;
      const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
      final png =
          bytes.length >= 8 &&
          Iterable<int>.generate(8).every((i) => bytes[i] == pngSignature[i]);
      if (!jpeg && !png)
        throw const FormatException('JPEG 또는 PNG 사진을 선택해 주세요.');
      if (mounted)
        setState(() {
          photo = bytes;
          removePhoto = false;
          error = null;
        });
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is FormatException ? e.message : '사진을 열지 못했어요.',
        );
    }
  }

  Future<void> save() async {
    if (saving) return;
    try {
      final duration = int.tryParse(minutes.trim());
      if (title.trim().isEmpty) throw const FormatException('레시피 제목을 입력해 주세요.');
      if (duration == null || duration < 1 || duration > 10080)
        throw const FormatException('조리 시간을 1~10080분으로 입력해 주세요.');
      final needs = [
        for (final row in ingredients)
          MaterialAmount.input(row.name, row.qty, row.unit),
      ];
      final lines = steps
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (lines.isEmpty ||
          lines.length > 100 ||
          lines.any((line) => line.length > 2000))
        throw const FormatException('한 줄에 한 단계씩 조리 순서를 입력해 주세요. 최대 100단계예요.');
      final raw = video.trim();
      final id = youtubeId(raw);
      if (raw.isNotEmpty && id == null)
        throw const FormatException('올바른 YouTube 영상 주소를 입력해 주세요.');
      final recipe = Recipe(
        id: widget.recipe?.id ?? 0,
        title: title.trim(),
        description: description.trim(),
        minutes: duration,
        difficulty: difficulty,
        needs: needs,
        steps: lines,
        video: id == null ? null : 'https://www.youtube.com/watch?v=$id',
      );
      setState(() {
        saving = true;
        error = null;
      });
      await widget.onSave(
        recipe,
        token: token,
        version: widget.version,
        photo: photo,
        removePhoto: removePhoto,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          error = e is FormatException
              ? e.message
              : '서버에 연결하지 못했어요. 다시 저장해 주세요.';
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = removePhoto ? null : widget.recipe?.photo;
    return Scaffold(
      appBar: AppBar(title: Text(widget.recipe == null ? '레시피 작성' : '레시피 수정')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: saving ? null : save,
                  child: Text(saving ? '저장 중…' : '저장'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: AbsorbPointer(
        absorbing: saving,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  initialValue: title,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: '레시피 제목'),
                  onChanged: (v) => title = v,
                ),
                TextFormField(
                  initialValue: description,
                  maxLength: 2000,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(labelText: '설명 (선택)'),
                  onChanged: (v) => description = v,
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: minutes,
                        decoration: const InputDecoration(
                          labelText: '조리 시간 (분)',
                        ),
                        keyboardType: TextInputType.number,
                        onChanged: (v) => minutes = v,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: difficulty,
                        decoration: const InputDecoration(labelText: '난이도'),
                        items: [
                          for (final d in ['쉬움', '보통', '어려움'])
                            DropdownMenuItem(value: d, child: Text(d)),
                        ],
                        onChanged: (v) => difficulty = v!,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  '필수 재료 · 1인분',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final row in ingredients)
                  Row(
                    key: ObjectKey(row),
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          initialValue: row.name,
                          maxLength: 80,
                          decoration: const InputDecoration(
                            labelText: '재료명',
                            counterText: '',
                          ),
                          onChanged: (v) => row.name = v,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          initialValue: row.qty,
                          decoration: const InputDecoration(labelText: '수량'),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (v) => row.qty = v,
                        ),
                      ),
                      const SizedBox(width: 6),
                      DropdownButton<String>(
                        value: row.unit,
                        items: [
                          for (final unit in units)
                            DropdownMenuItem(value: unit, child: Text(unit)),
                        ],
                        onChanged: (v) => setState(() => row.unit = v!),
                      ),
                      IconButton(
                        tooltip: '재료 제외',
                        onPressed: ingredients.length == 1
                            ? null
                            : () => setState(() => ingredients.remove(row)),
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: ingredients.length >= 100
                        ? null
                        : () => setState(
                            () => ingredients.add(_IngredientInput()),
                          ),
                    icon: const Icon(Icons.add),
                    label: const Text('재료 추가'),
                  ),
                ),
                TextFormField(
                  initialValue: steps,
                  minLines: 3,
                  maxLines: 9,
                  decoration: const InputDecoration(
                    labelText: '조리 순서',
                    hintText: '한 줄에 한 단계씩 입력하세요.',
                  ),
                  onChanged: (v) => steps = v,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: video,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'YouTube 영상 주소 (선택)',
                    helperText: '주소를 비우고 저장하면 영상 연결을 해제해요.',
                  ),
                  onChanged: (v) => video = v,
                ),
                const SizedBox(height: 12),
                if (photo != null)
                  Image.memory(photo!, height: 160, fit: BoxFit.contain)
                else if (existing != null)
                  Image.network(
                    existing,
                    height: 160,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Text('사진을 열지 못했어요.'),
                  ),
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: pickPhoto,
                      icon: const Icon(Icons.photo_outlined),
                      label: Text(
                        photo != null || existing != null ? '사진 변경' : '사진 추가',
                      ),
                    ),
                    if (photo != null || existing != null)
                      TextButton(
                        onPressed: () => setState(() {
                          photo = null;
                          removePhoto = true;
                        }),
                        child: const Text('사진 제거'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
