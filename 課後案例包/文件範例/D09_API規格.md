# D09 API 規格：介面契約

[回文件索引](../04_常見文件完整範例.md) · [共同案例與條件](00_共同案例與條件.md)

> 虛構場地借用教學範例，未經校方核定；實際系統、API、資料庫與驗收均未執行。引用的 DEMO 條件請見共同案例。

文件名稱：場地借用 API 契約｜讀者：前後端、測試及介接工程師。狀態：技術示意，沒有可呼叫服務。機器可讀來源：[OpenAPI JSON](場地借用_API.openapi.json)，採 [OpenAPI 3.1.1](https://spec.openapis.org/oas/v3.1.1.html)。文件中的虛構伺服器 `https://training.invalid` 不提供服務。

## 1 端點與操作

| 方法與路徑 | 輸入 | 成功 | 主要權責及錯誤 |
|---|---|---|---|
| GET `/api/v1/room-bookings` | status、roomId、fromDate、toDate、page、pageSize | 200 分頁清單。 | 已登入；先套本人／授權場地範圍。 |
| POST `/api/v1/room-bookings` | CreateBooking、Idempotency-Key | 首次 201；同鍵同內容重送 200。 | 400 欄位；409 衝突／同鍵換內容；503 依賴或鎖失敗。 |
| GET `/api/v1/room-bookings/{id}` | UUID | 200 BookingDetail，含歷程、退回原因及 ETag。 | 無權或不存在均 404；歷程不擴大案件權限。 |
| POST `/{id}/approve` | If-Match，無 body | 200 新狀態與 ETag。 | 403 不得自審；404 不可見或不存在；409 狀態／時段；412 版本；503 鎖。 |
| POST `/{id}/return` | If-Match、reason | 200 已退回與 ETag。 | 400 空原因；403 自審；404 不可見或不存在；409 狀態；412 版本。 |
| POST `/{id}/resubmit` | If-Match、CreateBooking | 200 待審核與 ETag。 | 本人已退回；400 輸入、403 可見但非本人、404 不可見或不存在、409 衝突或狀態、412 版本。 |
| POST `/{id}/cancel` | If-Match，無 body | 200 已取消與 ETag。 | 本人、開始前、允許狀態；403 可見但非本人、404 不可見或不存在、409 邊界、412 版本。 |

短路徑皆接在 `/api/v1/room-bookings` 後。伺服器依下列順序檢查，前一步不通過就停下回覆，不用錯誤訊息透露他人案件內容：

1. 沒登入或憑證無效：回 401。
2. 缺必要 header 或格式不對：回 400。
3. 案件不存在，或不在本人／授權場地的查看範圍：一律回 404，不透露案件是否存在。
4. 看得到案件，但沒有這個動作的權責，例如自審、非本人重送或取消：回 403。
5. 前面都通過，才比對版本：版本不符回 412。
6. 最後判斷狀態、時間與占用：衝突回 409；欄位內容不合法回 400。

## 2 完整建立請求範例

```http
POST /api/v1/room-bookings
Authorization: Bearer <教學測試憑證>
Content-Type: application/json
Idempotency-Key: 55555555-5555-4555-8555-555555555555
```

```json
{
  "roomId": "11111111-1111-4111-8111-111111111111",
  "startsAt": "2026-12-09T11:15:00+08:00",
  "endsAt": "2026-12-09T12:00:00+08:00",
  "purpose": "課程討論"
}
```

首次成功回 201、Location 與 ETag；以下是假資料，不是 API 執行結果。

```json
{
  "id": "66666666-6666-4666-8666-666666666666",
  "roomId": "11111111-1111-4111-8111-111111111111",
  "roomName": "多功能教室 A",
  "requesterId": "33333333-3333-4333-8333-333333333333",
  "startsAt": "2026-12-09T11:15:00+08:00",
  "endsAt": "2026-12-09T12:00:00+08:00",
  "occupiedUntil": "2026-12-09T12:15:00+08:00",
  "purpose": "課程討論",
  "status": "pending",
  "statusName": "待審核",
  "version": "AAAAAAAAAAE="
}
```

後續異動帶 `If-Match: "AAAAAAAAAAE="`。真正版本值由資料庫產生，不可在程式寫死範例值。

## 2.1 完整明細回應範例

`GET /api/v1/room-bookings/66666666-6666-4666-8666-666666666666` 在核准後回 BookingDetail；下面仍是構造的教學回應，顯示建立與核准兩個事件。退回時另有 `action=return`、非空白 reason；歷次原因不被新事件覆蓋。

```json
{
  "id": "66666666-6666-4666-8666-666666666666",
  "roomId": "11111111-1111-4111-8111-111111111111",
  "roomName": "多功能教室 A",
  "requesterId": "33333333-3333-4333-8333-333333333333",
  "startsAt": "2026-12-09T11:15:00+08:00",
  "endsAt": "2026-12-09T12:00:00+08:00",
  "occupiedUntil": "2026-12-09T12:15:00+08:00",
  "purpose": "課程討論",
  "status": "approved",
  "statusName": "已核准",
  "version": "AAAAAAAAAAI=",
  "history": [
    {
      "id": 1,
      "actorId": "33333333-3333-4333-8333-333333333333",
      "actorRole": "requester",
      "occurredAtUtc": "2026-12-01T01:00:00Z",
      "action": "create",
      "fromStatus": null,
      "toStatus": "pending",
      "reason": null
    },
    {
      "id": 2,
      "actorId": "44444444-4444-4444-8444-444444444444",
      "actorRole": "room_manager",
      "occurredAtUtc": "2026-12-01T01:02:00Z",
      "action": "approve",
      "fromStatus": "pending",
      "toStatus": "approved",
      "reason": null
    }
  ]
}
```

歷程依 occurredAtUtc、id 升冪。操作當下角色需獨立保存，未來換主管或角色異動不能改寫舊事件；一般介面將 actorRole、action、狀態轉成對應中文，不直接當使用者標籤。

## 3 錯誤與客戶端處理

| code | HTTP | 使用者／客戶端行為 |
|---|---|---|
| VALIDATION_FAILED | 400 | 保留表單，依 errors 修正；不直接反覆重送。 |
| BOOKING_TIME_CONFLICT | 409 | 調整時間，或管理者保持待審核再決定退回。 |
| BOOKING_STATE_CONFLICT | 409 | 重讀明細，依目前狀態處理。 |
| SELF_REVIEW_FORBIDDEN | 403 | 改由其他授權管理者處理，不放寬權限。 |
| VERSION_MISMATCH | 412 | 重讀資料，使用者確認後以新版本再操作。 |
| IDEMPOTENCY_CONFLICT | 409 | 同鍵換內容被拒；確認原案件結果後才以新鍵交新需求。 |
| DEPENDENCY_UNAVAILABLE | 503 | 保留輸入、帶 traceId 求助；不要假定未成立而無條件再建單。 |

```json
{
  "code": "BOOKING_TIME_CONFLICT",
  "message": "此時段含清場與既有核准活動重疊，請調整時間。",
  "traceId": "demo-trace-0001",
  "errors": []
}
```

API JSON 是契約來源；本章是教學解讀，不在此另維護第二套 Schema。權限判斷、交易鎖、重複鍵與實際回應仍須程式與測試驗證。

[回文件索引](../04_常見文件完整範例.md) · [共同案例與條件](00_共同案例與條件.md)
