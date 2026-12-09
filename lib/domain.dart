import 'dart:math' as math;

const units = ['g', 'kg', 'ml', 'L', '개'];
const locations = ['냉장', '냉동', '실온'];
const commonNames = ['달걀', '두부', '대파', '김치', '밥', '간장', '소금', '양파', '돼지고기', '참치', '감자', '우유'];

String searchText(String value) => value.toLowerCase().replaceAll(RegExp(r'\s+'), '');

String nameKey(String value) {
  final key = searchText(value);
  return const {'계란': '달걀', '파': '대파', '쌀밥': '밥', '참치캔': '참치'}[key] ?? key;
}

double rounded(num value) => (value * 1000).round() / 1000;
String quantity(num value) => value % 1 == 0 ? value.toInt().toString() : rounded(value).toString();
String dateKey(DateTime date) => '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

int? daysLeft(String? expiry, [DateTime? today]) {
  if (expiry == null) return null;
  final end = DateTime.parse(expiry);
  final current = today ?? DateTime.now();
  return DateTime.utc(end.year, end.month, end.day)
      .difference(DateTime.utc(current.year, current.month, current.day)).inDays;
}

String expiryLabel(String? expiry) {
  final days = daysLeft(expiry);
  if (days == null) return '미확인';
  if (days < 0) return '경과 ${-days}일';
  if (days == 0) return 'D-day';
  return days <= 3 ? '임박 D-$days' : 'D-$days';
}

class MaterialAmount {
  const MaterialAmount(this.name, this.qty, this.unit);
  factory MaterialAmount.input(String name, String raw, String unit, {bool allowZero = false}) {
    final value = double.tryParse(raw.trim());
    if (nameKey(name).isEmpty || value == null || !value.isFinite ||
        value < 0 || value > 1000000000 || !units.contains(unit)) {
      throw const FormatException('재료명과 올바른 수량을 입력해 주세요.');
    }
    final base = switch (unit) { 'kg' => 'g', 'L' => 'ml', _ => unit };
    final result = rounded(value * (base == unit ? 1 : 1000));
    if (!allowZero && result == 0) throw const FormatException('수량은 0보다 커야 합니다.');
    return MaterialAmount(name.trim(), result, base);
  }
  final String name;
  final double qty;
  final String unit;
  String get key => nameKey(name);
  String get label => '$name ${quantity(qty)}$unit';
  bool matches(MaterialAmount other) => key == other.key && unit == other.unit;
  MaterialAmount withQty(double value) => MaterialAmount(name, value, unit);
  Map<String, Object?> toMap() => {'name': name, 'qty': qty, 'unit': unit};
  factory MaterialAmount.fromMap(Map map) => MaterialAmount(map['name'] as String, (map['qty'] as num).toDouble(), map['unit'] as String);
}

class Stock {
  const Stock(this.id, this.amount, this.location, this.expiry);
  final int id;
  final MaterialAmount amount;
  final String location;
  final String? expiry;
  factory Stock.fromMap(Map<String, Object?> map) => Stock(map['id'] as int,
      MaterialAmount.fromMap(map), map['location'] as String, map['expiry'] as String?);
}

class ShoppingItem {
  const ShoppingItem(this.id, this.amount, this.done);
  final int id;
  final MaterialAmount amount;
  final bool done;
  factory ShoppingItem.fromMap(Map<String, Object?> map) =>
      ShoppingItem(map['id'] as int, MaterialAmount.fromMap(map), map['done'] == 1);
}

class Recipe {
  const Recipe({required this.id, required this.title, required this.description,
    required this.needs, required this.steps, required this.minutes, required this.difficulty,
    this.builtIn = false, this.photo, this.bookmark = false, this.video,
    this.sourceUrl, this.optionalIngredients = const []});
  final int id;
  final String title, description, difficulty;
  final List<MaterialAmount> needs;
  final List<String> steps;
  final int minutes;
  final bool builtIn, bookmark;
  final String? photo, video, sourceUrl;
  final List<String> optionalIngredients;
}

List<MaterialAmount> groupAmounts(Iterable<MaterialAmount> rows) {
  final grouped = <(String, String), MaterialAmount>{};
  for (final row in rows) {
    final key = (row.key, row.unit);
    grouped[key] = row.withQty(rounded((grouped[key]?.qty ?? 0) + row.qty));
  }
  return grouped.values.toList();
}

int compareStockExpiry(Stock a, Stock b) {
  if ((a.expiry == null) != (b.expiry == null)) return a.expiry == null ? 1 : -1;
  final expiry = (a.expiry ?? '').compareTo(b.expiry ?? '');
  return expiry == 0 ? a.id.compareTo(b.id) : expiry;
}

List<Stock> usableStock(Iterable<Stock> rows, [DateTime? today]) {
  final date = today ?? DateTime.now();
  return rows.where((row) {
    if (row.amount.qty <= 0) return false;
    final remaining = daysLeft(row.expiry, date);
    return remaining == null || remaining >= 0;
  }).toList()..sort(compareStockExpiry);
}

class MatchRow {
  const MatchRow(this.need, this.owned, this.unitMismatch, this.urgent);
  final MaterialAmount need;
  final double owned;
  final bool unitMismatch, urgent;
  double get missing => math.max(0.0, rounded(need.qty - owned));
}

class RecipeMatch {
  RecipeMatch(this.rows);
  final List<MatchRow> rows;
  int get met => rows.where((row) => row.missing == 0).length;
  int get score => rows.isEmpty ? 0 : (100 * met / rows.length).round();
  bool get ready => rows.isNotEmpty && met == rows.length;
  int get urgent => rows.where((row) => row.urgent).length;
}

RecipeMatch compareAmounts(Iterable<MaterialAmount> needs, Iterable<Stock> stock, [DateTime? today]) {
  final date = today ?? DateTime.now();
  final usable = usableStock(stock, date);
  return RecipeMatch(groupAmounts(needs).map((need) {
    final matches = usable.where((row) => row.amount.matches(need));
    return MatchRow(need, rounded(matches.fold<double>(0, (sum, row) => sum + row.amount.qty)),
      usable.any((row) => row.amount.key == need.key && row.amount.unit != need.unit),
      matches.any((row) => row.expiry != null && daysLeft(row.expiry, date)! <= 3));
  }).toList());
}

String? youtubeId(String value) {
  final url = Uri.tryParse(value.trim());
  if (url == null || !['http', 'https'].contains(url.scheme)) return null;
  final parts = url.pathSegments;
  String? video;
  if (url.host == 'youtu.be' && parts.length == 1) video = parts.single;
  if (['youtube.com', 'www.youtube.com', 'm.youtube.com'].contains(url.host)) {
    if (url.path == '/watch') video = url.queryParameters['v'];
    if (parts.length == 2 && ['shorts', 'embed'].contains(parts.first)) video = parts.last;
  }
  return video != null && RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(video) ? video : null;
}
