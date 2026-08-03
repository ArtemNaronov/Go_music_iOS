# Multi-server sharing (Phase 1–2)

Цель: пользователи поднимают свои сервера, делятся QR, слушатели подключают **несколько** источников и (во 2-й фазе) смотрят объединённый каталог.

Фаза 3 (дедуп, cross-server radio, глобальные лайки) — **вне scope**.

---

## Продуктовая модель

| Роль | Что делает |
|------|------------|
| **Хост** | Кладёт музыку на свой ПК, поднимает backend, выдаёт invite QR друзьям |
| **Слушатель** | Сканирует один или много QR, слушает библиотеки друзей |
| **Клиент** | Хранит список подключений; стримит всегда с конкретного `source` |

Ключевое правило идентичности:

```text
sourceId  = стабильный id профиля на устройстве (UUID)
trackRef  = { sourceId, trackId }   // trackId остаётся id с того backend
streamURL = source.baseURL + /api/tracks/{trackId}/stream?token=...
```

Треки/альбомы с разных серверов **никогда** не схлопываются по голому `id`.

---

## Phase 1 — Несколько подключений + переключатель

Ценность: «добавил друга → переключился → слушаю его библиотеку». Объединения каталога ещё нет.

### Клиент (iOS)

1. **Модель `ServerProfile`**
   - `id: UUID`
   - `displayName` (из QR / ручной ввод / hostname)
   - `baseURL`
   - `token` (Keychain, namespaced по `id`)
   - `createdAt`, `lastUsedAt`
   - `isActive` / отдельное поле `activeSourceId`

2. **`ServerProfileStore`**
   - Список профилей в UserDefaults / файле
   - Токены только в Keychain (`bearerToken.<sourceId>`)
   - Миграция текущего одиночного `serverURL` + `bearerToken` → один профиль

3. **Connect UX**
   - QR / ручной ввод **добавляет** источник, не затирает остальные
   - Дубликат по нормализованному `baseURL` → обновить токен / имя, не плодить клоны
   - Опционально: имя «Машина Артёма» при добавлении

4. **Source switcher**
   - В Settings или шапке Collection: список серверов + «сделать активным»
   - На активный сервер переводится весь текущий стек: `APIClient`, repos, radio, CarPlay
   - При смене источника: остановить/очистить очередь плеера (или явно спросить), сбросить in-memory VM state

5. **Данные per-source**
   - `LocalHistoryStore` → ключи с `sourceId`
   - `VinylLikedStore` / downloads / stream pin → namespace по `sourceId`
   - Image/audio cache keys включать `sourceId` (или origin host), чтобы не смешивать обложки

6. **Статус источника**
   - При активации / pull-to-refresh: лёгкий ping (`GET /api/tracks?limit=1` или новый health)
   - Offline / 401 → бейдж «недоступен» / «нужен новый код»; остальные источники живы

7. **Disconnect**
   - Удалить один профиль + его token + локальные likes/history/downloads этого source
   - «Disconnect all» — опционально

8. **QR payload (совместимость)**
   - Поддержать текущие форматы (`gomusic://`, JSON `{server,token}`, URL`?token=`)
   - Расширить опциональными полями: `name`, `invite_id` (когда появится на бэке)

### Backend (Phase 1)

Можно стартовать Phase 1 клиента на **текущем shared token**, но для безопасного шаринга с друзьями бэкенду желательно:

| # | Доработка | Зачем |
|---|-----------|--------|
| B1 | **Invites / share tokens** (отдельно от admin token) | Не светить главный `config.token` друзьям |
| B2 | `POST /api/invites` (admin) → `{ id, token, qr_payload, expires_at?, max_uses? }` | Хост создаёт код для друга |
| B3 | `GET /api/invites` + `DELETE /api/invites/{id}` (admin) | Список и revoke |
| B4 | Auth middleware: принимать **admin token или активный invite token** | Друг слушает без admin-секрета |
| B5 | Права invite: **read-only** (GET library/stream/cover/search/radio/stations/llm health); **запрет** `POST /api/rescan` и будущих admin-ручек | Гость не трогает сервер |
| B6 | Расширить QR JSON: `{ "server", "token", "name?", "invite_id?" }` | Красивое имя в клиенте |
| B7 | `GET /api/server` или `/api/about` → `{ name, version }` (можно без auth или с любым валидным token) | Подпись источника в UI, ping |
| B8 | Аудит (опционально): last_used_at на invite | Понять, каким кодом пользуются |

Минимум, без которого шаринг «для друзей» остаётся хрупким: **B1–B5**.  
B6–B7 сильно улучшают UX; B8 — по желанию.

Обратная совместимость: admin `token` из `config.yaml` продолжает работать как сейчас.

### Критерии готовности Phase 1

- [ ] Можно добавить ≥2 сервера сканом QR
- [ ] Переключатель меняет активную библиотеку end-to-end (полки, поиск, плеер, stream)
- [ ] Лайки/история/кэш не протекают между источниками
- [ ] 401/offline на одном источнике не выкидывает остальные
- [ ] Миграция со старого одиночного подключения бесшовная

---

## Phase 2 — Объединённый каталог

Ценность: не переключаться вручную — полки и поиск собирают треки со **всех online** источников; плеер знает, откуда стримить.

### Клиент (iOS)

1. **`SourceAware` модели в UI-слое**
   - Обёртки или поля: `sourceId`, `sourceName` рядом с `Track` / `Album` / `Artist`
   - Везде для playback/navigation использовать `(sourceId, id)`, не голый `id`

2. **Routing API**
   - `APIClient` / thin `MultiSourceMusicRepository`: метод принимает `sourceId` **или** fan-out по активным online sources
   - Для каждого source — свой baseURL + token (пул клиентов или параметров на запрос)

3. **Merged Collection**
   - Recently Played — merge локальных историй всех sources, sort by time, показать бейдж источника
   - Recently Added — parallel fetch `sort=-modified_at` по sources, merge + tag
   - Liked Songs — concat per-source likes (без дедупа)
   - Go Radio / Mood / Stations — **остаются на выбранном «radio source»** или на активном primary (не кросс-серверный mix; это фаза 3)

4. **Merged Search / Artists**
   - Параллельные запросы, секции или плоский список с подписью источника
   - Пагинация: per-source cursors/pages, UI «Load more» либо догрузка по source

5. **Album / playback**
   - Открытие альбома всегда в контексте `sourceId`
   - Queue items несут `sourceId`; `PlayerService` резолвит stream/cover через нужный клиент

6. **UX статусов**
   - Частичный offline: показать доступные sources, тихий skip упавших
   - Фильтр «только: Artem / Masha / All»

7. **CarPlay (минимум Phase 2)**
   - Либо список sources → библиотека выбранного
   - Либо плоские топ-полки с префиксом имени источника  
   Полноценный merge в CarPlay можно упростить относительно телефона.

### Backend (Phase 2)

Каталог уже отдаёт всё нужное **по одному серверу**. Для merge на клиенте дополнительно желательно:

| # | Доработка | Зачем |
|---|-----------|--------|
| B9 | Стабильные **opaque ids** треков/альбомов/артистов (уже есть — зафиксировать в контракте: id не переиспользуются после rescan) | Иначе `trackRef` на клиенте протухает |
| B10 | `GET /api/about` с `name`, `library_track_count`, `server_time` | Быстрый статус в merged UI |
| B11 | Корректные `Cache-Control` / ETag на list endpoints (опционально) | Дешевле параллельный refresh многих sources |
| B12 | Invite token: rate limit на stream/API | Защита хоста от жадного гостя |
| B13 | Опционально header `X-GoMusic-Client` / request id в логах | Дебаг мультиклиентского доступа |

Не требуется на бэке в Phase 2:

- federation protocol между серверами;
- глобальный поиск по чужим инстансам;
- общая учётка слушателя;
- дедуп контента между хостами.

### Критерии готовности Phase 2

- [ ] Collection/Search показывают материалы нескольких online sources с подписью «чей»
- [ ] Тап по треку играет **с правильного** сервера (проверять разными токенами)
- [ ] Like/download остаются per-source
- [ ] Один offline source не ломает ленту остальных
- [ ] Переключатель/фильтр «All vs one» работает

---

## Порядок работ (рекомендуемый)

```text
Backend:  B1–B5 (invites)  →  B6–B7 (QR name + about)
Client:   migrations + ServerProfileStore + switcher (Phase 1)
Client:   per-source history/likes/cache
─── ship Phase 1 ───
Client:   trackRef + multi APIClient + merged shelves/search (Phase 2)
Backend:  B9–B12 по мере необходимости
─── ship Phase 2 ───
```

Параллелить можно: invites на бэке и `ServerProfileStore` на клиенте (Phase 1 сначала принимает и admin token, и invite token).

---

## Контракт QR (целевой)

Обратная совместимость с текущим парсером обязательна.

```json
{
  "server": "http://192.0.2.50:8080",
  "token": "inv_...",
  "name": "Artem's Library",
  "invite_id": "01H..."
}
```

Deep link (опционально позже):

```text
gomusic://connect?url=http://192.0.2.50:8080&token=inv_...&name=Artem%27s%20Library
```

---

## Черновик API invites (бэкенд)

Админские ручки — только admin `config.token`.

### `POST /api/invites`

```json
// request (всё опционально кроме, возможно, name)
{
  "name": "For Masha",
  "expires_in_hours": 168,
  "max_uses": null
}

// response
{
  "id": "01HXYZ...",
  "name": "For Masha",
  "token": "inv_...",
  "created_at": "2026-08-03T12:00:00Z",
  "expires_at": "2026-08-10T12:00:00Z",
  "max_uses": null,
  "use_count": 0,
  "qr": {
    "server": "http://192.0.2.50:8080",
    "token": "inv_...",
    "name": "Artem's Library",
    "invite_id": "01HXYZ..."
  }
}
```

### `GET /api/invites`

Список invite metadata **без** повторной выдачи raw token после create (или показывать один раз — зафиксировать политику).

### `DELETE /api/invites/{id}`

Revoke: дальнейшие запросы с этим token → `401`.

### Auth behavior

| Token type | Library GET / stream | `POST /api/rescan` | Invite admin API |
|------------|----------------------|--------------------|------------------|
| Admin (`config.token`) | yes | yes | yes |
| Invite | yes | **no** (403) | **no** (403) |
| Invalid / expired / revoked | 401 | 401 | 401 |

---

## Вне scope (Phase 3+)

- Дедуп одного альбома у двух друзей
- Единый Mood/Go Radio по всем библиотекам
- Глобальные лайки «между серверами»
- Центральные аккаунты слушателей / cloud sync
- Discovery чужих серверов без QR

---

## Связанные места в iOS сейчас

| Сейчас (один сервер) | Менять в Phase 1–2 |
|----------------------|--------------------|
| `SettingsRepository` / Keychain single token | multi profile + namespaced tokens |
| `ConnectionSetupView` overwrite connect | add-source flow |
| `AppDependencies` один `APIClient` | active source + (Phase 2) multi clients |
| `LocalHistoryStore` / `VinylLikedStore` | keys per `sourceId` |
| `PlayerService` stream URL | resolve via `sourceId` on queue item |
| `ConnectionQRCodeParser` | optional `name` / `invite_id` |
