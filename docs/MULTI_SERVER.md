# Multi-server sharing (Phase 1–2)

Цель: пользователи поднимают свои сервера, делятся QR, слушатели подключают **несколько** источников и (во 2-й фазе) смотрят объединённый каталог.

**Статус бэкенда Phase 1: готов.**  
**Статус iOS Phase 1: реализовано** (мульти-source клиент, switcher, namespaces, per-source 401). Invite CRUD на телефоне не нужен.

Фаза 3 (дедуп, cross-server radio, глобальные лайки) — **вне scope**.

---

## iOS Phase 1 — что сделано

| Шаг | Статус |
|-----|--------|
| `ServerProfile` + Keychain `bearerToken.<uuid>` + migration | ✅ |
| Parser: `name` / `invite_id` | ✅ |
| Connect = add/upsert + `/api/about` handshake | ✅ |
| Active source → `APIClient` (live из `SettingsRepository`) | ✅ |
| Switcher UI + clear player on switch | ✅ |
| Per-source history / likes / audio+image cache | ✅ |
| Ping `/api/about` + badges | ✅ |
| Disconnect one source + per-source 401 (не wipe all) | ✅ |
| Rescan скрыт для `inv_*` | ✅ |

Ключевые типы/файлы: `ServerProfile.swift`, `ServerProfileStore.swift`, `SourceHandshake.swift`, `SettingsRepository` (multi), Settings → Libraries.

---

## Продуктовая модель

| Роль | Что делает |
|------|------------|
| **Хост** | Музыка на ПК, backend, invite QR из GUI |
| **Слушатель (iOS)** | Сканирует один или много QR, слушает, переключает источники |
| **Клиент** | Список подключений; стрим всегда с конкретного `source` |

```text
sourceId  = UUID профиля на устройстве
trackRef  = { sourceId, trackId }
stream    = baseURL + /api/tracks/{trackId}/stream  (+ Bearer или ?token=)
```

Треки с разных серверов **никогда** не схлопываются по голому `id`.  
`TrackRef` заложить уже в Phase 1 (queue / cache / likes), даже если UI source ещё не показывает.

---

## Контракты бэкенда (готово)

### Auth

```http
Authorization: Bearer <token>
# или
GET /api/...?token=<token>
```

| Token | Library GET / stream / radio / about | `POST /api/rescan` | Invite admin API |
|-------|--------------------------------------|--------------------|------------------|
| admin (`config.token`) | yes | yes | yes |
| invite (`inv_…`) | yes | **403** | **403** |
| invalid / revoked / expired | 401 | 401 | 401 |

Клиент **не различает** admin vs invite для listening — оба валидные bearer.  
Нужно корректно обрабатывать **401** (переподключить этот source) и **403** на rescan (скрыть Rescan для гостя).

Эвристика UX: `token.hasPrefix("inv_")` → не показывать Rescan (без пробного admin-call).

### QR payload

```json
{
  "server": "http://192.0.2.50:8080",
  "token": "inv_… или admin-token",
  "name": "Artem's Library",
  "invite_id": "deadbeef…"
}
```

- `name`, `invite_id` — optional; старый `{server,token}` обязан работать  
- Также: `gomusic://…`, URL `?token=`

### `GET /api/about`

Требует Bearer (admin или invite):

```json
{
  "name": "Artem's Library",
  "version": "dev",
  "library_track_count": 1234,
  "server_time": "2026-08-03T12:00:00Z"
}
```

Использовать как:

1. Health после connect / при активации  
2. Обновление `displayName`, если локальное имя пустое  
3. Phase 2: бейдж «N треков»

Fallback (старый сервер без `/api/about`): `GET /api/tracks?limit=1`.

### Invite admin API

Создание / список / revoke — **только хост (GUI)**. Listener-клиент только принимает QR.

---

## Модели (Phase 1)

```swift
struct ServerProfile: Identifiable, Codable, Equatable {
    let id: UUID                    // стабильный sourceId на устройстве
    var displayName: String
    var baseURL: URL                // нормализованный origin, без trailing slash
    var inviteID: String?           // из QR, опционально
    var createdAt: Date
    var lastUsedAt: Date
    var lastReachableAt: Date?
    var lastError: SourceError?     // .offline / .unauthorized / nil
}

enum SourceError: String, Codable {
    case offline
    case unauthorized   // 401 — нужен новый QR
}

// token НЕ в Codable — только Keychain:
// key = "bearerToken.<sourceId.uuidString>"

struct TrackRef: Hashable, Codable {
    let sourceId: UUID
    let trackId: String
}

struct ServerAbout: Decodable {
    let name: String?
    let version: String?
    let libraryTrackCount: Int?
    let serverTime: Date?
}
```

Нормализация URL для дедупа: lowercase host, убрать default port, trim `/`, scheme как в QR.

---

## Store / DI

| Было | Сделать |
|------|---------|
| один `serverURL` + `bearerToken` | `ServerProfileStore` + `activeSourceId` |
| один `APIClient` | фабрика `APIClient(for: profile)` / `setActive(sourceId)` |
| `LocalHistoryStore`, `VinylLikedStore`, downloads, image cache | namespace ключей `sourceId` |
| `ConnectionSetupView` overwrite | add source; upsert по `normalizedBaseURL` |
| `ConnectionQRCodeParser` | decode `name`, `invite_id` |

**Миграция (один раз):** если есть старый URL+token и store пуст → один `ServerProfile`, token в Keychain, `activeSourceId = id`.

### Минимальные протоколы (Phase 1 → 2)

```swift
protocol MusicServing {
    var sourceId: UUID { get }
    func about() async throws -> ServerAbout
    // существующие: artists, albums, tracks, search, radio, streamURL(trackId), …
}

protocol MultiSourceCatalog {
    var active: MusicServing { get }
    func setActive(_ id: UUID) async
    // Phase 2:
    // func onlineSources() -> [MusicServing]
    // func mergedSearch(_ q: String) async -> [SourceTagged<SearchHit>]
}
```

Phase 1: `AppDependencies` держит один `active: MusicServing` и умеет его сменить.

---

## Connect flow

1. Parse QR → `(server, token, name?, invite_id?)`  
2. Handshake: `GET {server}/api/about` с Bearer  
   - **200** → `displayName = qr.name ?? about.name ?? host`  
   - **401** → «Неверный или отозванный код» (не сохранять / не обновлять token)  
   - network fail → сохранить с `lastError = .offline` или спросить пользователя  
3. Upsert по нормализованному `baseURL`: обновить token / name / inviteID; **тот же UUID**, если URL совпал  
4. Не затирать другие профили  
5. Опционально сразу `setActive`

**Disconnect одного source:** профиль + Keychain token + likes / history / downloads / cache **только этого** `sourceId`.

---

## Source switcher

`setActive(sourceId)`:

1. Stop player / clear queue (или confirm)  
2. `activeSourceId = sourceId`; `lastUsedAt = now`  
3. Rebuild `APIClient` + repos с baseURL+token  
4. Reset Collection / Search / Radio VMs  
5. Ping `/api/about` → обновить `lastError` / `displayName`

CarPlay Phase 1: только **active** source (как сейчас, от выбранного профиля).

Rescan в Settings: скрыть, если `token.hasPrefix("inv_")` (или на 403 — hide / ignore).

---

## Ошибки (критично)

| Ситуация | UI |
|----------|-----|
| offline / timeout | бейдж «недоступен» на **этом** source; остальные живы |
| 401 на API | «Нужен новый код» + CTA пересканировать QR (upsert token того же profile) |
| 403 на rescan | тихо ignore / hide control |
| 401 mid-stream | stop + banner для этого source |

**Нельзя:** один 401 → wipe всего Keychain / «disconnected» для всех sources.  
Текущий `AppNotification.unauthorized` → полный logout нужно сузить до **per-source unauthorized**.

---

## Phase 1 — порядок работ на iOS

1. `ServerProfile` + Keychain namespace + migration  
2. Parser: `name` / `invite_id`  
3. Connect = add / upsert + `/api/about` handshake  
4. Active source → весь `APIClient` stack  
5. Switcher UI + clear player on switch  
6. Per-source history / likes / cache keys (+ `TrackRef` в queue)  
7. Ping `/api/about` + badges  
8. Disconnect one source + fix 401 (не глобальный wipe)

### DoD Phase 1

- [ ] ≥2 сервера через QR  
- [ ] Switcher e2e: collection, search, play, stream  
- [ ] Нет утечки likes / history / cache между sources  
- [ ] Offline / 401 локальны одному source  
- [ ] Миграция со старого одиночного подключения бесшовная  
- [ ] Invite-токен: Rescan скрыт; listening работает  

---

## Phase 2 — после ship Phase 1

Бэкенд для merge почти не нужен (`/api/about` уже есть).

На клиенте:

- UI-модели с `sourceId` / `sourceName`  
- Fan-out GET по online sources: merge Recently Played / Added / Liked / Search  
- Queue items = `TrackRef`; `PlayerService` резолвит client по `sourceId`  
- Radio / Mood — только **primary / active** (кросс-сервер = Phase 3)  
- Фильтр All vs one source  
- CarPlay: sources list → библиотека **или** полки с префиксом имени  

### DoD Phase 2

- [ ] Merged shelves / search с подписью источника  
- [ ] Play всегда с правильного сервера  
- [ ] Like / download per-source  
- [ ] Один offline source не ломает остальных  

---

## Что iOS делать не должен

- Создавать / revoke invites  
- Дедуп альбомов между серверами  
- Кросс-серверный radio  
- Глобальные лайки «между серверами»  

---

## Checklist файлов (Phase 1)

| Область | Файлы / точки |
|---------|----------------|
| Модели | новый `ServerProfile.swift`, `TrackRef`, `ServerAbout`; расширить `ConnectionSettings` или заменить |
| Store | новый `ServerProfileStore`; Keychain keys `bearerToken.<uuid>` |
| Миграция | `SettingsRepository` / `SettingsService` → один профиль |
| QR | `ConnectionQRCodeParser` — `name`, `invite_id` |
| Connect UI | `ConnectionSetupView`, `ConnectionSetupViewModel` — add/upsert |
| DI | `AppDependencies`, `AppServices` — active `MusicServing` / recreate clients |
| API | `APIClient`, `APIEndpoint` — `about`; factory per profile |
| 401 | `APIClient` + `AppNotification` + `RootViewModel` — per-source, не wipe all |
| Switcher | Settings и/или Collection header |
| Player | `PlayerService` queue / stream с `sourceId` (= active в Phase 1) |
| History / likes | `LocalHistoryStore`, `VinylLikedStore`, `LikedLibraryService`, `StreamCacheService`, `ImageLoader` |
| Settings | Rescan hide for `inv_`; Disconnect → remove one / manage sources |
| CarPlay | брать active profile из store |

Порядок PR (рекомендуемый):

1. Models + store + Keychain + migration (без UI)  
2. Parser + about endpoint + connect upsert  
3. Active source wiring в DI / repos  
4. Switcher + player clear + 401 fix  
5. Per-source persistence namespaces  
6. Badges + disconnect one  

---

## Вне scope (Phase 3+)

- Дедуп контента между хостами  
- Единый Mood / Go Radio по всем библиотекам  
- Глобальные лайки / cloud sync  
- Центральные аккаунты слушателей  
- Discovery без QR  
