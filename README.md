# 자취메이트

[GitHub 저장소](https://github.com/apolkmn7789/jachwi-mate_flutter) · Flutter / Dart · Java · SQLite

자취메이트는 혼자 장을 보고 요리하는 사람이 **지금 가진 재료로 무엇을 만들 수 있는지, 얼마나 더 사야 하는지** 확인하는 앱입니다. 두부조림에 두부 150g이 필요하고 냉장고에 100g이 있다면 부족한 50g만 장바구니에 담을 수 있습니다. 실제로 300g 한 팩을 사고 150g을 쓰면 다음 요리에 쓸 수 있는 두부는 250g입니다.

## 핵심 기능

| 화면 | 할 수 있는 일 |
| --- | --- |
| 냉장고 | 재료의 수량·단위·보관 장소와 선택 사항인 소비기한을 등록하거나 수정·삭제합니다. 재료명으로 검색하고 냉장·냉동·실온별로 조회합니다. |
| 요리 | 기본 레시피 30개와 직접 작성한 레시피를 검색합니다. **지금 가능**에서는 필수 재료가 충분한 요리를, **재료 소진**에서는 특정 재료를 쓸 수 있는 요리와 예상 잔량을 확인합니다. |
| 레시피 상세 | 재료별 필요량과 부족량, 조리 순서와 영상을 확인합니다. 조리 후 실제 사용량을 입력하면 소비기한이 빠른 재고부터 차감합니다. |
| 장바구니 | 부족한 재료를 골라 담거나 직접 추가합니다. 구매 후 실제 수량을 냉장고에 넣거나 구매 완료만 표시합니다. |
| 마이페이지 | 사진, 재료, 조리 순서, 시간, 난이도와 영상 링크를 담은 개인 레시피를 관리하고 북마크한 요리를 모아 봅니다. |
| 챗봇 | 현재 재고를 바탕으로 조리법이나 대체 재료를 질문합니다. 이 기능에만 Gemini API 키가 필요합니다. |

Flutter가 소비기한이 지났거나 수량이 0인 재고를 제외하고 필요량과 보유량을 비교합니다. 킬로그램은 그램으로, 리터는 밀리리터로 환산하며 개수와 무게는 따로 계산합니다. Java 서버는 한 가구의 데이터를 SQLite에 저장합니다. 같은 구매 또는 조리 요청을 다시 전송해도 재고는 한 번만 바뀝니다.

## 실행 환경

Windows PowerShell 기준입니다. Git, JDK 21 이상(`java`, `javac`), Flutter SDK와 Chrome을 준비합니다. 저장소의 [잠금 파일](pubspec.lock) 기준으로 Flutter 3.47.0 이상과 Dart 3.13.0 이상 4.0 미만이 필요합니다. Android에서 실행할 때는 Android SDK와 에뮬레이터도 준비합니다.

```powershell
git clone https://github.com/apolkmn7789/jachwi-mate_flutter.git
Set-Location jachwi-mate_flutter
java -version
javac -version
flutter doctor
flutter pub get
```

이미 내려받은 프로젝트라면 프로젝트 루트에서 `java -version`부터 실행합니다. 첫 실행에는 Flutter 패키지와 Java 라이브러리를 받기 위해 인터넷 연결이 필요합니다.

### 1. 첫 번째 터미널에서 서버 실행

프로젝트 루트에서 다음 명령을 실행합니다. 시연용 재고를 준비하려면 [5분 시연](#5분-시연)으로 바로 이동하세요. 챗봇을 사용하려면 서버를 시작하기 전에 [모델과 환경 설정](#모델과-환경-설정)에서 API 키를 설정하세요.

```powershell
.\server\start.ps1
```

시작 스크립트가 SQLite JDBC와 Gson을 내려받아 SHA-256 해시를 확인하고 Java 코드를 컴파일합니다. `Stock and chat API listening on`이 표시되면 서버 창을 열어 둡니다. 별도 DB 설치는 필요 없습니다.

### 2. 두 번째 터미널에서 앱 실행

같은 프로젝트 루트에서 서버 응답을 확인한 뒤 Chrome을 실행합니다. 새 DB라면 첫 명령의 결과는 `[]`입니다.

```powershell
(Invoke-WebRequest -UseBasicParsing -Uri http://127.0.0.1:8787/api/stock).Content
flutter run -d chrome --web-hostname localhost --web-port 7357
```

웹 주소는 [http://localhost:7357](http://localhost:7357)입니다. 종료할 때는 Flutter 터미널에서 `q`를 누르고 서버 터미널에서 `Ctrl+C`를 누릅니다.

**Android 에뮬레이터**에서는 Android Studio에서 가상 기기를 켜고 Chrome 실행 명령 대신 아래 명령을 사용합니다. `emulator-5554`는 `flutter devices`에 표시된 기기 ID로 바꿉니다. `10.0.2.2`는 Android 에뮬레이터에서 개발 PC에 접속하는 주소입니다.

```powershell
flutter devices
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8787
```

## 모델과 환경 설정

음식 챗봇은 Java 서버에서 `gemini-3.1-flash-lite`를 호출합니다. 로컬 모델 설치는 필요 없습니다. 질문을 보내면 사용 가능한 재고와 최근 대화가 Gemini로 전송됩니다. 챗봇을 사용하려면 서버 실행 **전**에 첫 번째 터미널에서 발급받은 키를 입력합니다. 서버가 이미 켜져 있으면 종료한 뒤 키를 설정하고 다시 실행합니다.

```powershell
$env:GEMINI_API_KEY = [System.Net.NetworkCredential]::new('', (Read-Host 'Gemini API key' -AsSecureString)).Password
```

키는 현재 터미널의 환경 변수로만 전달합니다. 소스 코드, Flutter 빌드 옵션, Git 저장소에 키를 넣지 마세요. Google AI Studio 프로젝트의 사용 한도가 적용됩니다.

| 설정 | 기본값 | 적용 위치 |
| --- | --- | --- |
| `HOST` / `PORT` | `127.0.0.1` / `8787` | Java 서버가 연결을 받을 주소와 포트 |
| `APP_ORIGIN` | `http://localhost:7357` | Java 서버가 허용하는 웹 앱의 출처 |
| `STOCK_DB` | `.server-data/stock.sqlite` | 서버의 SQLite 파일 경로 |
| `GEMINI_API_KEY` | 미설정 | Java 서버의 챗봇 인증 키 |
| `API_BASE_URL` | `http://127.0.0.1:8787` | Flutter 실행 시 `--dart-define=API_BASE_URL=주소`로 지정하는 서버 주소 |

서버 설정은 첫 번째 터미널에서 바꾼 뒤 서버를 다시 시작합니다. 서버 포트를 바꾸면 Flutter의 `API_BASE_URL`도 맞추고, 웹 주소나 포트를 바꾸면 `APP_ORIGIN`도 맞춥니다. 이 앱은 한 가구가 같은 재고를 쓰는 로컬 실행을 전제로 합니다.

## 5분 시연

일상 재고를 그대로 두고 **간장 두부조림**을 시연합니다. 기존 Flutter 실행을 종료한 뒤 프로젝트 루트에서 새 PowerShell 창 두 개를 엽니다. 시연에는 챗봇 키가 필요 없습니다.

**첫 번째 창**에서 별도 포트와 새 DB 파일로 서버를 시작합니다. 명령을 다시 실행할 때마다 새 파일이 생깁니다.

```powershell
$env:PORT = '18787'
$env:STOCK_DB = ".server-data/demo-$([guid]::NewGuid()).sqlite"
.\server\start.ps1
```

**두 번째 창**에서 서버가 시작된 것을 확인한 뒤 아래 명령으로 두부를 제외한 필수 재료 6종을 한 번에 등록하고 앱을 엽니다. 각 재료의 마지막 숫자는 오늘부터 소비기한까지 남은 일수입니다.

```powershell
$stockUrl = 'http://127.0.0.1:18787/api/stock'
$items = @(
    @('대파', 55, 'g', '냉장', 2),
    @('간장', 40, 'ml', '실온', 90),
    @('식용유', 200, 'ml', '실온', 120),
    @('설탕', 100, 'g', '실온', 150),
    @('다진 마늘', 30, 'g', '냉장', 5),
    @('참기름', 100, 'ml', '실온', 100)
)
if ((Invoke-WebRequest -UseBasicParsing -Uri $stockUrl -ErrorAction Stop).Content -eq '[]') {
    foreach ($item in $items) {
        $form = @{
            name = $item[0]
            qty = $item[1]
            unit = $item[2]
            location = $item[3]
            expiry = (Get-Date).AddDays($item[4]).ToString('yyyy-MM-dd')
        }
        Invoke-RestMethod -Method Post -Uri $stockUrl -Body $form -ErrorAction Stop | Out-Null
    }
    flutter run -d chrome --web-hostname localhost --web-port 7357 --dart-define=API_BASE_URL=http://127.0.0.1:18787
} else {
    throw '재고가 있는 서버입니다. 새 시연용 서버를 확인하세요.'
}
```

| 순서 | 조작 | 확인할 결과 |
| --- | --- | --- |
| 1 | **냉장고 → 재료 등록**에서 두부를 선택하고 100g, 냉장, 소비기한 내일로 저장합니다. | 두부에 D-1이 표시됩니다. |
| 2 | **요리 → 전체 레시피**에서 ‘간장 두부조림’을 검색해 엽니다. | 7종 중 6종은 충족하고 두부는 150g 중 100g만 있어 **50g 부족**으로 표시됩니다. |
| 3 | **부족한 재료 담기 → 선택한 재료 담기**를 누릅니다. | 장바구니에 두부 50g만 들어갑니다. |
| 4 | 두부의 **구매 완료**를 누르고 **냉장고에도 넣기**를 켠 채 실제 구매 수량을 300g으로 바꿉니다. 소비기한은 비우고 **입고하고 완료**를 누릅니다. | 두부가 총 400g이 되고 **요리 → 지금 가능**에 간장 두부조림이 나타납니다. |
| 5 | 간장 두부조림의 **조리하기**에서 두부 사용량을 450g으로 바꿔 본 뒤 150g으로 되돌립니다. | 보유량 초과 안내가 사라지고 차감 후 예상량이 250g으로 바뀝니다. |
| 6 | **조리 완료·재고 차감**을 누르고 냉장고에서 ‘두부’를 검색합니다. | 기존 100g을 먼저 쓰고 새로 산 두부에서 50g을 사용해 **250g**이 남습니다. |

## 테스트와 문제 해결

프로젝트 루트에서 아래 검사를 실행합니다. 재료 계산 및 화면 테스트에는 별도 서버나 Gemini 키가 필요 없습니다.

```powershell
dart tool/check.dart
flutter test
```

- `dart tool/check.dart`는 단위 환산, 소비기한, 동의어, 부족량과 기본 레시피 데이터를 검사합니다. Windows에서 `테스트.cmd`를 열면 두부 보유량을 직접 입력해 볼 수도 있습니다.
- `flutter test`는 테스트용 HTTP 응답으로 재고 검색·변경, 구매 재시도, 조리 차감, 개인 레시피와 북마크 등 화면 동작을 검사합니다.
- **재고를 불러오지 못하면** 서버의 실행 상태와 주소를 먼저 확인합니다. 웹에서 HTTP 403이 나오면 브라우저의 주소와 `APP_ORIGIN`을 일치시킨 뒤 서버를 다시 시작하고 앱에서 새로고침합니다.
- **구매·조리 결과를 확인하지 못하면** 열린 창에서 **다시 확인**을 누릅니다. 앱이 같은 요청 ID를 사용하므로 중복 입고나 차감을 피할 수 있습니다.
- **챗봇만 응답하지 않으면** API 키 설정과 서버 재시작 여부를 확인합니다. 요청 한도에 도달했다면 잠시 후 다시 시도합니다.

<details>
<summary>Windows 경로 문제와 빌드한 웹 앱 다시 열기</summary>

한글 경로에서 Flutter 셰이더 컴파일에 실패하면 비어 있는 드라이브 문자에 프로젝트를 연결합니다. 아래 예시는 J 드라이브가 비어 있을 때만 사용합니다. 개발용 SDK를 별도로 내려받아 둔 경우 `flutter` 대신 `.\.tooling\flutter\bin\flutter.bat`를 사용할 수 있습니다.

```powershell
subst J: (Get-Location).Path
Push-Location J:\
flutter pub get
flutter run -d chrome --web-hostname localhost --web-port 7357
Pop-Location
subst J: /D
```

기본 서버를 실행해 둔 상태에서 아래 명령으로 웹 앱을 빌드하고 [http://localhost:7357](http://localhost:7357)에서 엽니다. 이미 빌드한 앱은 두 번째 명령만 실행해도 됩니다.

```powershell
flutter build web
java -m jdk.httpserver -b 127.0.0.1 -p 7357 -d (Resolve-Path build/web).Path
```

</details>

## 코드와 데이터

- [Flutter 진입점](lib/main.dart)에서 화면과 서버 연결을 관리하고 [재료 비교 로직](lib/domain.dart)에서 유효 재고와 부족량을 계산합니다.
- [Java 진입점](server/src/jachwimate/Server.java)은 재고, 장바구니, 개인 레시피, 챗봇 요청을 처리할 API를 연결합니다. [API 명세서](docs/API.md)의 1절에 현재 경로가 있습니다. 이후 `/api/v1` 경로는 설계 초안입니다.
- SQLite에는 재고, 장바구니, 구매·조리 요청, 개인 레시피·사진과 북마크를 저장합니다. 기본 DB를 처음 만들 때 같은 폴더에 기존 `stock.xml`이 있으면 재고를 한 번 가져옵니다.
- [기본 레시피](assets/recipes.json)를 추가할 때는 겹치지 않는 양의 정수 `id`를 사용합니다. 북마크가 이 번호를 참조하므로 기존 ID는 유지합니다. `videoId`에 YouTube 영상 ID를, `sourceUrl`에 원문 주소를 넣은 뒤 `dart tool/check.dart`로 검사하고 앱을 다시 빌드합니다.
