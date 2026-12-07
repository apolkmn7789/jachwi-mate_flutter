import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'domain.dart';
import 'seed.dart';

class Repository {
  Repository(this.db);
  final Database db;

  static Future<Repository> open({String name = 'jachwi_mate.db'}) async {
    if (kIsWeb) databaseFactory = databaseFactoryFfiWeb;
    return Repository(await openDatabase(name, version: 2,
      onConfigure: (db) async { await db.execute('PRAGMA foreign_keys = ON'); },
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE stock(id INTEGER PRIMARY KEY, name TEXT NOT NULL, qty REAL NOT NULL CHECK(qty >= 0), unit TEXT NOT NULL, location TEXT NOT NULL, expiry TEXT)');
        await db.execute('CREATE TABLE recipes(id INTEGER PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL, steps TEXT NOT NULL, minutes INTEGER NOT NULL, difficulty TEXT NOT NULL, builtin INTEGER NOT NULL, photo TEXT, video TEXT)');
        await db.execute('CREATE TABLE needs(id INTEGER PRIMARY KEY, recipe_id INTEGER NOT NULL REFERENCES recipes(id) ON DELETE CASCADE, name TEXT NOT NULL, qty REAL NOT NULL CHECK(qty > 0), unit TEXT NOT NULL)');
        await db.execute('CREATE TABLE bookmarks(recipe_id INTEGER PRIMARY KEY REFERENCES recipes(id) ON DELETE CASCADE)');
        await db.execute('CREATE TABLE shopping(id INTEGER PRIMARY KEY, name TEXT NOT NULL, qty REAL NOT NULL CHECK(qty > 0), unit TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0)');
        await db.execute('CREATE TABLE cooking(operation TEXT PRIMARY KEY, recipe_id INTEGER REFERENCES recipes(id) ON DELETE SET NULL, completed TEXT NOT NULL)');
        await db.execute('CREATE TABLE chat(id INTEGER PRIMARY KEY, role TEXT NOT NULL, content TEXT NOT NULL)');
        for (final (title, description, minutes, difficulty, ingredients, steps) in starterRecipes) {
          await _writeRecipe(db, Recipe(id: 0, title: title, description: description,
            needs: ingredients.split(',').map((item) {
              final fields = item.split('/');
              return MaterialAmount.input(fields[0], fields[1], fields[2]);
            }).toList(), steps: steps.split('|'), minutes: minutes, difficulty: difficulty, builtIn: true));
        }
      }));
  }

  Future<List<Stock>> stock([DatabaseExecutor? executor]) async =>
      (await (executor ?? db).query('stock', orderBy: 'expiry IS NULL, expiry, id')).map(Stock.fromMap).toList();

  Future<List<Recipe>> recipes() => db.transaction((txn) async {
    final needs = <int, List<MaterialAmount>>{};
    for (final row in await txn.query('needs', orderBy: 'id')) {
      (needs[row['recipe_id'] as int] ??= []).add(MaterialAmount.fromMap(row));
    }
    final saved = (await txn.query('bookmarks')).map((row) => row['recipe_id']).toSet();
    return (await txn.query('recipes', orderBy: 'id DESC')).map((row) {
      final id = row['id'] as int;
      return Recipe(id: id, title: row['title'] as String, description: row['description'] as String,
        needs: needs[id] ?? [], steps: (row['steps'] as String).split('\n'),
        minutes: row['minutes'] as int, difficulty: row['difficulty'] as String,
        builtIn: row['builtin'] == 1, photo: row['photo'] as String?,
        bookmark: saved.contains(id), video: row['video'] as String?);
    }).toList();
  });

  Future<List<ShoppingItem>> shopping() async =>
      (await db.query('shopping', orderBy: 'done, id DESC')).map(ShoppingItem.fromMap).toList();

  static Map<String, Object?> _stockValues(MaterialAmount amount, String location, String? expiry) =>
      {...amount.toMap(), 'location': location, 'expiry': expiry};

  Future<void> saveStock(int? id, MaterialAmount amount, String location, String? expiry) async {
    final values = _stockValues(amount, location, expiry);
    if (id == null) { await db.insert('stock', values); }
    else { await db.update('stock', values, where: 'id = ?', whereArgs: [id]); }
  }
  Future<void> deleteStock(int id) async { await db.delete('stock', where: 'id = ?', whereArgs: [id]); }

  static Future<void> _writeRecipe(DatabaseExecutor txn, Recipe recipe) async {
    final values = <String, Object?>{'title': recipe.title, 'description': recipe.description,
      'steps': recipe.steps.join('\n'), 'minutes': recipe.minutes, 'difficulty': recipe.difficulty,
      'builtin': recipe.builtIn ? 1 : 0, 'photo': recipe.photo, 'video': recipe.video};
    int id = recipe.id;
    if (id == 0) {
      id = await txn.insert('recipes', values);
    } else {
      final changed = await txn.update('recipes', values, where: 'id = ? AND builtin = 0', whereArgs: [id]);
      if (changed == 0) throw StateError('수정할 수 없는 레시피입니다.');
      await txn.delete('needs', where: 'recipe_id = ?', whereArgs: [id]);
    }
    for (final row in recipe.needs) {
      await txn.insert('needs', {...row.toMap(), 'recipe_id': id});
    }
  }

  Future<void> saveRecipe(Recipe recipe) => db.transaction((txn) => _writeRecipe(txn, recipe));
  Future<void> deleteRecipe(int id) async {
    await db.delete('recipes', where: 'id = ? AND builtin = 0', whereArgs: [id]);
  }
  Future<void> setVideo(int id, String? video) async {
    await db.update('recipes', {'video': video}, where: 'id = ?', whereArgs: [id]);
  }
  Future<void> bookmark(int id, bool saved) async {
    if (saved) {
      await db.insert('bookmarks', {'recipe_id': id}, conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await db.delete('bookmarks', where: 'recipe_id = ?', whereArgs: [id]);
    }
  }

  Future<void> addShopping(List<MaterialAmount> rows) => db.transaction((txn) async {
    for (final row in groupAmounts(rows)) {
      final pending = (await txn.query('shopping', where: 'done = 0')).map(ShoppingItem.fromMap);
      final old = pending.where((item) => item.amount.matches(row)).firstOrNull;
      if (old == null) { await txn.insert('shopping', row.toMap()); }
      else if (old.amount.qty < row.qty) {
        await txn.update('shopping', {'qty': row.qty}, where: 'id = ?', whereArgs: [old.id]);
      }
    }
  });

  Future<void> addRecipeShortage(Recipe recipe, Set<(String, String)> selection) =>
      db.transaction((txn) async {
    final result = compareAmounts(recipe.needs, await stock(txn));
    final pending = (await txn.query('shopping', where: 'done = 0')).map(ShoppingItem.fromMap).toList();
    for (final row in result.rows.where((row) => row.missing > 0 && selection.contains((row.need.key, row.need.unit)))) {
      final amount = row.need.withQty(row.missing);
      final old = pending.where((item) => item.amount.matches(amount)).firstOrNull;
      if (old == null) { await txn.insert('shopping', amount.toMap()); }
      else if (old.amount.qty < amount.qty) {
        await txn.update('shopping', {'qty': amount.qty}, where: 'id = ?', whereArgs: [old.id]);
      }
    }
  });

  Future<void> finishShopping(int id, {MaterialAmount? amount, String? location, String? expiry}) =>
      db.transaction((txn) async {
    final changed = await txn.update('shopping', {'done': 1}, where: 'id = ? AND done = 0', whereArgs: [id]);
    if (changed > 0 && amount != null) {
      await txn.insert('stock', _stockValues(amount, location!, expiry));
    }
  });
  Future<void> deleteShopping(int id) async {
    await db.delete('shopping', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> cook(String operation, int recipeId, List<MaterialAmount> used, {DateTime? today}) =>
      db.transaction((txn) async {
    if ((await txn.query('cooking', where: 'operation = ?', whereArgs: [operation])).isNotEmpty) return;
    final needs = groupAmounts(used.where((row) => row.qty > 0));
    if (needs.isEmpty) throw const FormatException('차감할 재료의 사용량을 입력해 주세요.');
    final now = today ?? DateTime.now();
    final available = usableStock(await stock(txn), now);
    final missing = compareAmounts(needs, available, now).rows.where((row) => row.missing > 0).firstOrNull;
    if (missing != null) {
      throw FormatException('${missing.need.name} ${quantity(missing.missing)}${missing.need.unit}이(가) 부족합니다.');
    }
    for (final need in needs) {
      var remaining = need.qty;
      for (final row in available.where((row) => row.amount.matches(need))) {
        final used = math.min(row.amount.qty, remaining);
        await txn.update('stock', {'qty': rounded(row.amount.qty - used)}, where: 'id = ?', whereArgs: [row.id]);
        remaining = rounded(remaining - used);
        if (remaining == 0) break;
      }
    }
    await txn.insert('cooking', {'operation': operation, 'recipe_id': recipeId, 'completed': now.toIso8601String()});
  });

  Future<List<Map<String, Object?>>> chat() => db.query('chat', orderBy: 'id');
  Future<void> appendChat(String question, String answer) => db.transaction((txn) async {
    await txn.insert('chat', {'role': 'user', 'content': question});
    await txn.insert('chat', {'role': 'assistant', 'content': answer});
  });
  Future<void> clearChat() async { await db.delete('chat'); }
}
