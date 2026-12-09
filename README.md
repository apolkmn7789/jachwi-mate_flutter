# 자취메이트 실행

프로젝트 루트에서 터미널 두 개를 엽니다. 서버에는 JDK 21, 웹 앱에는 Flutter SDK와 Chrome이 필요합니다.

음식 챗봇은 Gemini API를 사용합니다. 첫 번째 터미널에서 아래 명령으로 발급받은 키를 입력한 다음 서버를 시작합니다. 기존 서버가 실행 중이면 `Ctrl+C`로 종료한 뒤 다시 시작합니다.

```powershell
$env:GEMINI_API_KEY = [System.Net.NetworkCredential]::new('', (Read-Host 'Gemini API key' -AsSecureString)).Password
```

키는 현재 터미널에 저장되고 Java 서버에 전달됩니다. 모델은 `gemini-3.1-flash-lite`이며 사용량은 Google AI Studio 프로젝트의 한도를 따릅니다.

첫 번째 터미널에서 Java 재고 서버를 시작합니다.

```powershell
.\server\start.ps1
```

Android Studio에서 에뮬레이터를 켠 뒤 두 번째 터미널에서 앱을 실행합니다.

```powershell
flutter pub get
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8787
```

Chrome에서 실행하려면 다음 명령을 사용합니다.

```powershell
flutter pub get
flutter run -d chrome --web-hostname localhost --web-port 7357
```

이 프로젝트에 포함된 개발용 SDK를 사용할 때는 위의 `flutter` 대신 `.\.tooling\flutter\bin\flutter.bat`를 사용합니다.

Windows에서 한글 폴더명 때문에 Flutter 셰이더 컴파일에 실패하면, 비어 있는 드라이브 문자로 프로젝트 경로를 연결한 뒤 같은 SDK를 실행합니다. 다음 예시는 J 드라이브가 비어 있을 때 사용합니다.

```powershell
subst J: (Get-Location).Path
Push-Location J:\
.\.tooling\flutter\bin\flutter.bat pub get
.\.tooling\flutter\bin\flutter.bat run -d chrome --web-hostname localhost --web-port 7357
Pop-Location
subst J: /D
```

이미 빌드된 화면은 첫 번째 터미널의 재고 서버를 켠 상태에서 두 번째 터미널에 다음 명령을 입력해 다시 열 수 있습니다. 브라우저 주소는 `http://localhost:7357/`입니다.

```powershell
java -m jdk.httpserver -p 7357 -d (Resolve-Path build/web).Path
```

**화면 확인** — ‘재료 등록’에서 `두부 100g`을 입력하고 오늘 이후의 소비기한을 선택해 저장합니다. ‘간장 두부조림’의 두부 항목에 50g 부족이 표시됩니다. 연필 버튼으로 같은 재고를 `두부 150`으로 수정하면 두부 항목이 충족으로 바뀝니다. 조리 가능 여부에는 대파와 간장도 반영됩니다.

**저장소** — 재고, 장바구니, 구매 입고, 개인 레시피·사진, 북마크와 조리 차감 요청은 `.server-data/stock.sqlite`에 저장됩니다. 처음 실행할 때 같은 폴더의 기존 `stock.xml`이 있으면 재고를 한 번 가져옵니다. 시작 스크립트는 SQLite JDBC 드라이버를 처음에 내려받고 해시를 확인합니다.

**서버 설정** — 기본 주소는 `http://127.0.0.1:8787/api/stock`입니다. Java는 `HOST`, `PORT`, `STOCK_DB`, `APP_ORIGIN` 환경 변수를 읽습니다. Flutter는 `--dart-define=API_BASE_URL=http://서버주소:포트`로 API 주소를 바꿀 수 있습니다.

서버 진입점은 `server/src/jachwimate/Server.java`입니다. 같은 폴더의 `stock/`은 재고 API와 SQLite, `chat/`은 챗봇 API와 Gemini 호출, `http/`는 공통 HTTP 처리를 담당합니다.

**기본 레시피**는 [assets/recipes.json](assets/recipes.json)에서 관리합니다. 메뉴를 추가할 때는 새 양의 정수 `id`를 부여합니다. 기존 즐겨찾기가 이 번호를 사용하므로 메뉴 이름이나 정렬 순서를 바꿔도 같은 번호를 유지합니다. `videoId`는 조리 영상의 YouTube ID이며, 별도 원문이 있으면 `sourceUrl`을 지정합니다. 변경 후 `dart tool/check.dart`로 데이터를 검사하고 앱을 다시 빌드하면 반영됩니다.
