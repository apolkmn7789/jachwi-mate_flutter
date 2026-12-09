import 'dart:convert';

import 'domain.dart';

const recipeCatalogAsset = 'assets/recipes.json';

List<Recipe> parseRecipeCatalog(String json) {
  final rows = jsonDecode(json) as List;
  final ids = <int>{};
  return rows.map((row) {
    final id = row['id'] as int;
    if (id <= 0 || !ids.add(id)) {
      throw FormatException('기본 레시피 ID가 잘못되었거나 중복됩니다: $id');
    }
    final video = 'https://www.youtube.com/watch?v=${row['videoId']}';
    return Recipe(
      id: id,
      title: row['title'] as String,
      description: row['description'] as String,
      minutes: row['minutes'] as int,
      difficulty: row['difficulty'] as String,
      needs: [
        for (final item in row['ingredients'] as List)
          MaterialAmount.input(
            item['name'] as String,
            (item['qty'] as num).toString(),
            item['unit'] as String,
          ),
      ],
      steps: List<String>.from(row['steps'] as List),
      optionalIngredients: List<String>.from(row['optionalIngredients'] ?? []),
      builtIn: true,
      video: video,
      sourceUrl: row['sourceUrl'] as String? ?? video,
    );
  }).toList(growable: false);
}
