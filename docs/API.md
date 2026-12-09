# 자취메이트 API 명세서
**2026-12-07 · Flutter / Java / SQLite**

Flutter는 Java API로 한 가구의 재고를 조회·변경한다. Java는 SQLite에 재고와 조리 차감 요청을 저장하고 음식 챗봇의 Gemini API 요청을 처리한다. 앱의 재료 기반 추천은 Flutter에서 계산한다.

## 1. 현재 재고 API

프로젝트 루트에서 `powershell -ExecutionPolicy Bypass -File .\server\start.ps1`로 실행한다. 기본 주소는 `http://127.0.0.1:8787`, 기본 웹 출처는 `http://localhost:7357`, 기본 DB는 `.server-data/stock.sqlite`이다. `HOST`, `PORT`, `APP_ORIGIN`, `STOCK_DB`로 설정할 수 있다.

| 메서드·경로 | 요청 | 성공 응답 |
|---|---|---|
| GET /api/stock | 없음 | 200 재고 배열. 정수 ID 내림차순 |
| POST /api/stock | `name`, `qty`, `unit`, `location`, `expiry` | 201 생성된 재고 |
| PUT /api/stock/{id} | 등록과 같은 필드 | 200 수정된 재고 |
| DELETE /api/stock/{id} | 정수 ID | 204 |
| POST /api/stock/cook | `operation`, `count`, `name.0`, `qty.0`, `unit.0` 등 | 204 전체 차감 완료 |

본문은 UTF-8 URL 인코딩 폼(`application/x-www-form-urlencoded`)이며 최대 8,192바이트다. 소비기한은 비워둘 수 있으며 응답은 `null`이다. 날짜가 없는 재고는 조리 차감에 사용하되 기한이 등록된 유효 재고부터 먼저 차감한다.

조리 요청은 32자리 소문자 16진수 작업 ID와 1~64개의 사용량을 받는다. 사용량 단위는 g·ml·개이며 필드 번호는 0부터 시작한다. 서버는 한 트랜잭션에서 차감과 작업 ID 기록을 처리한다. 재고가 부족하면 409를 반환하고 모든 수량을 유지한다. 동일한 작업 ID와 동일한 본문을 다시 보내면 204를 반환한다. 같은 ID에 다른 본문을 보내면 422다.

### 현재 장보기와 레시피 경로

| 메서드·경로 | 동작 |
|---|---|
| GET /api/shopping | 장바구니 목록 |
| POST /api/shopping | 선택한 구매 예정 재료 배열을 병합 |
| PUT /api/shopping/{id}/details, DELETE /api/shopping/{id} | 구매 예정 재료 수정·삭제 |
| POST /api/shopping/{id}/complete | 32자리 16진수 `operationId`와 `stock` 전달. 실제 입고 재료 또는 null로 구매만 완료 |
| GET /api/recipes | 개인 레시피 배열과 북마크 ID 배열 반환. 기본 레시피는 앱에 포함 |
| POST /api/recipes | `createToken`, `recipe`와 선택 사진을 전달해 작성 |
| PUT /api/recipes/{id} | 조회한 `version`과 레시피를 전달해 수정. 영상 주소를 비우거나 사진을 해제할 수 있음 |
| DELETE /api/recipes/{id} | 조회한 버전을 따옴표로 감싼 `If-Match` 헤더와 함께 삭제 |
| PUT /api/recipes/{id}/bookmark | `{"saved":true}` 또는 false로 북마크 설정 |
| GET /api/recipes/{id}/photo | 저장된 JPEG 또는 PNG 이미지 조회 |

이후의 `/api/v1` JSON 경로는 장보기와 개인 레시피까지 확장하기 위한 설계 초안이다.

## 2. 공통 계약

- 기준 경로는 `/api/v1`이다. 운영은 HTTPS, JSON은 UTF-8이다. 본문이 있는 JSON 요청에는 `Content-Type: application/json`을 붙인다.
- ID와 `operationId`는 문자열이다. 앱이 생성하는 개인 객체는 UUID를 사용한다. 기본 레시피에는 고정 ID를 쓴다. 아래 예시의 `r-tofu`는 기본 레시피 ID 예다.
- 목록은 `{"items":[...],"nextCursor":null}`이다. `cursor`와 `limit`을 지원한다. 기본 50건, 최대 100건이다. 날짜는 `YYYY-MM-DD`, 처리 시각은 UTC ISO 8601이다. v1에서 소비기한의 ‘오늘’은 한국 시간 기준이다.
- 쓰기 요청은 `Idempotency-Key: <UUID>`를 보낸다. 서버는 키·요청 내용·응답을 함께 기록한다. 동일 요청 재전송은 최초 응답을 돌려준다. 같은 키로 다른 내용을 보내면 409다. 요리·구매 완료에서 키는 본문의 `operationId`와 같아야 한다.
- 변경 가능한 객체 응답에 정수 `version`을 포함한다. 기존 개인 객체 수정·삭제에는 `If-Match: "3"`처럼 조회한 버전을 넣는다. 불일치는 412, 누락은 428이다. 서버는 중복 키를 먼저 확인해 성공 응답을 유실한 요청도 재시도할 수 있게 한다.
- POST 생성은 201, 조회·수정은 200, 본문 없는 삭제는 204다. 아래 표에 따로 쓴 응답이 우선한다.

### 주요 데이터 형식

| 이름 | 필드와 검증 |
|---|---|
| Amount | `name` 공백 제외 1~80자, `qty` 양의 JSON 숫자, `unit`은 g·kg·ml·L·개 중 하나. Flutter는 재료를 검색해 선택한 뒤 수량과 단위를 받는다. |
| Stock | `id, name, qty, unit, location, expiry, version`. 보관은 냉장·냉동·실온. 소비기한 미확인은 명시적 null. 경과일 등록은 경고 후 허용. 차감 후 잔량은 0이 될 수 있다. |
| Recipe | `id, title, description, needs: Amount[], steps: string[], minutes, difficulty, photoId, builtIn, bookmarked, video, version`. 작성 시 제목·필요 재료 1개 이상·단계 1개 이상·양의 정수 분·난이도 필수. 설명 기본값은 빈 문자열, 사진·영상 기본값은 null. |
| ShoppingItem | `id, name, qty, unit, done, version`. 미완료 목록에서 동일 표준명·단위는 한 항목으로 관리한다. |
| Match | `recipeId, ready, score, met, total, urgent, rows[]`. 행은 `name, unit, required, owned, missing, unitMismatch`. urgent는 0~3일 남은 유효 재고를 사용할 수 있는 필요 재료 종류 수다. |
| Video | `videoId, title, channel, source, refreshedAt`. 메타데이터 확인 전에는 제목·채널·갱신 시각이 null일 수 있다. |
| 오류 | `{"error":{"code":"INVALID_FIELD","message":"수량은 0보다 커야 합니다.","field":"qty"}}`. field와 details는 해당할 때만 반환한다. |

## 3. 서버 API 목록

아래 경로 앞에는 모두 `/api/v1`이 붙는다. 쓰기 본문의 필드 중 서버 계산값인 점수, 부족량, 기본 레시피 여부는 클라이언트가 지정할 수 없다.

### 냉장고와 레시피

| 메서드·경로 | 입력 | 성공 응답과 동작 |
|---|---|---|
| GET /stock | 선택 쿼리 location | Stock 목록. 소비기한 오름차순, 미확인 마지막, 동률은 ID 순 |
| POST /stock | id, name, qty, unit, location, expiry | 201 Stock. 동일 재료도 입고 건별 생성 |
| GET /stock/{id} | 경로 ID | 200 Stock |
| PUT /stock/{id} | name, qty, unit, location, expiry | 200 수정된 Stock |
| DELETE /stock/{id} | 경로 ID | 204 |
| GET /recipes | q, mine, bookmarked 선택 | 200 Recipe 목록. q는 제목·재료 검색, mine과 bookmarked는 불리언. 마이페이지에서도 사용 |
| POST /recipes | id, title, needs, steps, minutes, difficulty 및 선택 description, photoId | 201 개인 Recipe |
| GET /recipes/{id} | 경로 ID | 200 Recipe |
| PUT /recipes/{id} | 생성 본문의 편집 필드 전체, id 제외 | 200 수정된 Recipe. 필요 재료 교체도 같은 트랜잭션 |
| DELETE /recipes/{id} | 경로 ID | 204. 필요 재료·북마크·영상 연결 정리, 과거 차감 기록 유지 |
| PUT /recipes/{id}/bookmark | {"saved":true} 또는 false | 200 {"saved":true}. 기본 레시피도 저장 가능 |
| POST /photos | multipart/form-data의 file, JPEG 또는 PNG. v1 제안 상한 5 MiB | 201 {id}. 서버가 실제 이미지 형식을 확인. 앱은 반환한 ID를 레시피에 사용 |
| GET /photos/{id} | 경로 ID | 200 이미지 바이너리 |

기본 제공 레시피의 본문 수정·삭제는 403이다. 같은 재료에서 kg→g, L→ml는 1,000배 환산하며 서버는 표준 단위로 응답한다. 양은 소수점 셋째 자리까지 반올림하고 등록량이 0이 되면 거절한다. 개↔g와 g↔ml는 환산하지 않는다.

### 추천, 부족량, 장보기, 요리 완료

| 메서드·경로 | 입력 | 성공 응답과 동작 |
|---|---|---|
| GET /recommendations | 목록 쿼리 | 200 Match 목록. 조리 가능 우선 → 일치율 내림차순 → 임박 종류 수 내림차순 → 조리 시간 오름차순 → 레시피 ID 순 |
| GET /recipes/{id}/match | 경로 ID | 200 단일 Match. 요청 시점의 본인 재고로 계산 |
| GET /shopping | done 선택 | 200 ShoppingItem 목록 |
| POST /shopping | {"items":[Amount,...]} | 200 {"items":[영향받은 ShoppingItem]}. 확인된 구매 예정량을 병합 |
| POST /recipes/{id}/shopping | {"selected":[{"name":"두부","unit":"g"}]} | 200 {"items":[영향받은 ShoppingItem]}. 선택 재료의 현재 부족량을 서버가 다시 계산 |
| DELETE /shopping/{id} | 경로 ID | 204 |
| POST /shopping/{id}/complete | operationId, stock 또는 null. stock은 새 Stock의 id·name·qty·unit·location·expiry | 200 {item,stock}. 실제 구매량으로 입고하고 완료를 한 번에 기록. null이면 완료만 기록 |
| POST /recipes/{id}/cook-preview | {"used":[Amount,...]} | 200 {canCook,changes,shortages}. changes 행은 stockId, before, after, unit. 부족하면 changes는 빈 배열 |
| POST /recipes/{id}/cook | operationId, used | 201 {operationId,recipeId,completedAt,changes}. 사용자가 확인한 실제 사용량을 기준으로 차감. 부족 시 409 |

**계산 규칙.** 재료명은 공백·대소문자를 정규화하고 ‘파/대파’, ‘계란/달걀’ 등 동의어를 통합한다. 표준명과 호환 단위로 필요량을 묶고, 소비기한이 비어 있거나 오늘 이후(오늘 포함)인 양수 재고를 합산한다. 부족량은 max(0, 필요량−보유량), 일치율은 충족한 종류 수÷필요한 종류 수×100을 정수 반올림한다. 모든 종류가 충족돼야 조리 가능하다.

**수량 변경 규칙.** 사용자가 확인한 뒤 미구매 항목을 병합할 때 기존 예정량과 새 부족량 중 큰 값을 쓴다. 구매 완료된 행은 새 구매와 구분한다. 요리 완료는 최신 재고를 잠근 뒤 소비기한이 빠른 순서로 사용한다. 날짜가 없는 재고는 마지막에 사용하며, 동률이면 ID 순으로 차감한다. 한 재료라도 부족하면 모든 변경을 롤백한다. 구매 완료와 입고도 하나의 트랜잭션이며 다른 키로 이미 완료된 구매를 다시 처리하면 409다.

## 4. Flutter 연동 예시 — 간장 두부조림

대파 50g이 이미 있고 간장은 없는 상태에서 두부를 등록한다. 아래 예시는 유효한 소비기한을 가진 재고를 기준으로 한다.

**① 재고 등록** · `POST /api/v1/stock`

```json
{"id":"b08789d2-4dfa-4257-ae7f-9cee50f03099","name":"두부","qty":100,"unit":"g","location":"냉장","expiry":"2026-12-09"}
```

201 응답은 요청 필드에 `"version":1`을 더한 Stock이다.

**② 레시피 상세** · `GET /api/v1/recipes/r-tofu/match` · 2026-12-07 기준, 대파 소비기한은 당일이다.

```json
{
  "recipeId":"r-tofu","ready":false,"score":33,"met":1,"total":3,"urgent":1,
  "rows":[
    {"name":"두부","unit":"g","required":150,"owned":100,"missing":50,"unitMismatch":false},
    {"name":"대파","unit":"g","required":20,"owned":50,"missing":0,"unitMismatch":false},
    {"name":"간장","unit":"ml","required":15,"owned":0,"missing":15,"unitMismatch":false}
  ]
}
```

**③ 부족량 구매 및 입고** · 두부와 간장을 선택해 `POST /recipes/r-tofu/shopping`을 호출하면 구매 예정량은 두부 50g, 간장 15ml다. 실제 두부를 100g 구매했다면 해당 장보기 항목에 아래 본문을 보낸다.

```json
{"operationId":"ab2f2fc7-1107-4444-8464-ed758942af8a","stock":{"id":"da78755d-a9bf-4dbc-a0c3-8c061ff68317","name":"두부","qty":100,"unit":"g","location":"냉장","expiry":"2026-12-12"}}
```

**④ 조리 확정** · 간장 15ml도 입고한 뒤 `POST /recipes/r-tofu/cook`에 보낸다.

```json
{"operationId":"70dc6994-b52b-4271-a96e-2f99cf2995bb","used":[{"name":"두부","qty":150,"unit":"g"},{"name":"대파","qty":20,"unit":"g"},{"name":"간장","qty":15,"unit":"ml"}]}
```

성공하면 두부 두 건의 잔량은 각각 0g·50g, 대파는 30g, 간장은 0ml다. 간장을 입고하기 전에 같은 차감을 요청했다면 409와 아래 본문을 반환하며 두부·대파 수량도 그대로 유지한다.

```json
{"error":{"code":"INSUFFICIENT_STOCK","message":"간장 15ml가 부족합니다.","details":{"shortages":[{"name":"간장","unit":"ml","missing":15}]}}}
```

## 5. 영상과 음식 챗봇

| 메서드·경로 | 입력 | 성공 응답과 동작 |
|---|---|---|
| PUT /recipes/{id}/video | {"url":"https://youtu.be/abcdefghijk"} | 200 Video. watch·짧은 링크·shorts에서 ID를 추출. 기본 레시피에 사용자가 연결한 영상은 개인 설정으로 저장 |
| DELETE /recipes/{id}/video | 경로 ID | 204. 개인 연결 해제 |
| GET /videos/search | q 필수, cursor 선택 | 200 Video 목록. 선택 구현. 실패하면 URL 붙여넣기로 진행 |

기본 영상도 Recipe.video로 조회한다. 재생과 외부 열기는 Flutter에서 처리한다. 메타데이터는 계획서 기준 30일 이내 갱신 또는 삭제한다.

음식 챗봇은 `POST /api/chat`에 `{"role":"user","text":"내 재료로 뭐 만들 수 있어?"}` 같은 항목을 배열로 보낸다. 이전 대화는 `user`와 `model`이 번갈아 나오며, 마지막 항목은 현재 질문이다. Java는 사용 가능한 재고와 최근 대화를 Gemini에 보내고 `{"reply":"..."}`를 반환한다. 오류 응답에는 `error`가 포함되며, Gemini 요청 한도는 429, API 키 미설정은 503을 반환한다. 대화는 앱이 열린 동안 유지한다.

## 6. 오류와 인수 기준

| 상태 | 코드 예 | Flutter 처리 |
|---|---|---|
| 400 / 422 | INVALID_JSON / INVALID_FIELD | JSON 오류 또는 입력 필드 오류 표시 |
| 403 | READ_ONLY_RECIPE | 수정 제한 표시 |
| 404 | NOT_FOUND | 삭제되었거나 존재하지 않는 항목. 목록 새로고침 |
| 409 | INSUFFICIENT_STOCK, KEY_REUSED, ALREADY_COMPLETED | 잔량·처리 결과 재조회. 부족 재료를 표시 |
| 412 / 428 | VERSION_CONFLICT / VERSION_REQUIRED | 현재 객체를 다시 읽고 수정 내용 확인 |
| 413 / 415 | TOO_LARGE / UNSUPPORTED_MEDIA | 파일 크기·형식 확인 |
| 429 / 503 | RATE_LIMITED / SERVICE_UNAVAILABLE | 외부 호출 한도·일시 장애 안내. 핵심 기능 계속 이용 |

| 인수 테스트 | 통과 기준 |
|---|---|
| 두부 100g·대파 50g으로 예시 레시피 조회 | 33%, 두부 50g·간장 15ml 부족 |
| 오늘·어제·기한 미확인 재고와 개 단위 두부 혼재 | 오늘·미설정 재고 유효, 개 단위는 g 합산 제외, unitMismatch 표시 |
| 구매 완료 요청 재전송 | 같은 성공 결과, 입고 한 건 |
| 두 요청이 마지막 150g을 동시에 차감 | 한 요청만 성공. 다른 요청은 409, 음수 재고 없음 |
| 조리 성공 뒤 통신 단절 후 같은 키로 재전송 | 같은 조리 기록과 한 번의 차감 |
| 챗봇에 음식과 무관한 질문 | 답변 범위 안내, 재고 변경 없음 |
