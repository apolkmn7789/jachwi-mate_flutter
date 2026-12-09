import 'package:flutter/services.dart';

import 'domain.dart';
import 'recipe_catalog.dart';

Future<List<Recipe>> loadStarterRecipes() =>
    rootBundle.loadStructuredData(recipeCatalogAsset, (json) async => parseRecipeCatalog(json));

const pantryIngredients = ['마늘', '다진 마늘', '쪽파', '설탕', '고춧가루', '된장', '고추장'];
const liquidIngredients = [
  '간장', '진간장', '국간장', '양조간장',
  '액젓', '까나리액젓', '멸치액젓', '참치액젓', '참치액',
  '식초', '식용유', '참기름', '들기름', '올리브유',
  '우유', '물', '육수', '맛술', '미림', '굴소스',
  '레몬즙', '물엿', '올리고당',
];
