# GoMusic — iOS-клиент

Нативный музыкальный плеер на SwiftUI для личного Go-бэкенда: [Go_music_backend](https://github.com/ArtemNaronov/Go_music_backend).

## Требования

- Xcode 16+
- iOS 18+
- Swift 6

## Запуск

```bash
open GoMusic.xcodeproj
```

Выберите Development Team в Signing & Capabilities и запустите на устройстве или симуляторе.

## Возможности

| Раздел | Что есть |
|--------|----------|
| **Подключение** | URL сервера + bearer-токен; настройка по QR; хранение в Keychain |
| **Collection** | Полки: Recently Played / Added, Liked Songs, Go Radio, Mood, Stations |
| **Search** | Жанры и настроения сеткой; результаты album-first |
| **Artists** | Пагинированный список → альбомы → карточка альбома |
| **Альбом** | SIDE A / SIDE B, нумерация A1…B1…, обложка, метаданные |
| **Liked Songs** | Локальный плейлист (UserDefaults) + явные offline-загрузки; unlike снимает лайк и файл |
| **Плеер** | Винил: тонарм, scrub диском, жесты queue/lyrics/album, like, Floating Dock с mini-disc |
| **Offline** | `NetworkReachability`; радио из скачанных лайков; пин кэша для downloads |
| **Кэш** | Диск для стримов (LRU ~2 ГБ, pinned likes не вытесняются) + обложки (память LRU + диск ~200 МБ) |
| **CarPlay** | Radio, Stations, Artists/Albums с Load More, Now Playing |
| **Settings** | Подключение, rescan, очистка кэшей, debug-лог |

Альбомы и треки открываются через **Search** или **Artists** — отдельных вкладок Albums/Tracks нет.  
Liked Songs открываются с полки Collection (не отдельной вкладкой).

## Архитектура

```
Presentation (Views + ViewModels)
        ↓
    Repositories
        ↓
Services / APIClient / Player
        ↓
     Backend API
```

| Слой | Ответственность |
|------|-----------------|
| **Views** | Только SwiftUI; тема винила в `Design/` |
| **ViewModels** | UI-состояние, `@Observable`, `@MainActor` |
| **Repositories** | Доступ к данным (`MusicRepository`, `SettingsRepository`) |
| **Services** | Keychain, настройки, `ImageLoader`, `StreamCacheService`, `LocalHistoryStore`, `LikedLibraryService`, `VinylLikedStore`, `NetworkReachability` |
| **Networking** | `APIClient`, `APIEndpoint`, `AppURLSessions` (раздельные URLSession для API / images / audio), ошибки (не на MainActor) |
| **Player** | `PlayerService`, AVPlayer, Now Playing, radio, offline fallback |

### Внедрение зависимостей

`AppDependencies` — composition root, прокидывается через SwiftUI `Environment`.  
`PlayerService` помечен `@ObservationIgnored`, чтобы тики плеера не перерисовывали всё приложение.  
`PlayerState` инжектится через `.environment(playerService.state)` из `MainTabView`.

## Структура проекта

```
GoMusic/
├── App/                 # Точка входа, DI, AppDelegate (сцены CarPlay), AppNotifications
├── Core/
│   ├── Networking/      # APIClient, endpoints, AppURLSessions, ошибки
│   ├── Models/          # Artist, Album, Track, Station, …
│   ├── Services/        # Keychain, ImageLoader, кэш, history, likes, reachability
│   ├── Repositories/
│   └── Debug/
├── Design/              # VinylTheme, VinylSideLayout
├── ViewModels/
├── Views/
│   ├── Main/            # MainTabView, FloatingDockView
│   ├── Home/            # Collection shelves
│   ├── Player/Vinyl/    # Turntable UI
│   ├── Tracks/          # LikedSongsView
│   ├── Search/, Artists/, Albums/, Stations/, Connection/, Root/
├── Components/
├── Player/              # PlayerService, AV engine, Now Playing
├── CarPlay/
├── Settings/
├── Extensions/
└── Utils/
```

## Вкладки

`Collection` · `Search` · `Artists` · `Settings`  
+ Floating Dock с вращающимся мини-винилом в центре → полноэкранный Vinyl Player.

Stations / Mood Radio / Liked Songs живут внутри Collection, а не отдельными вкладками.  
Повторный тап по активной вкладке сбрасывает её `NavigationStack` к корню.

## Плеер и медиа

- **AVPlayer** с `automaticallyWaitsToMinimizeStalling = false` (ранний старт).
- **Stream URL** с `?token=` — Range-запросы без проблем с заголовком Authorization.
- **Обложки / JSON API** — `Authorization: Bearer …` (не query-токен).
- **Фоновое аудио**, remote commands (play/pause/next/previous/seek), обложка на Lock Screen.
- **Кэш стрима:** miss → стрим + фоновая загрузка → переход на файл; LRU eviction; pinned downloads (liked) не удаляются при `Clear All Cache` / eviction.
- **ImageLoader:** dedup in-flight, LRU в памяти (~120), LRU на диске (~200 МБ); даунсэмпл через ImageIO.
- **AppURLSessions:** отдельные сессии для API / images / audio, чтобы не делить `URLCache.shared` и не держать аудио в RAM-кэше URLSession.
- **Vinyl Player:** scrub по диску, тонарм, боковые панели queue / lyrics / album, like; matched-geometry с mini-disc в dock.

## Liked Songs и offline

Лайки пока **только на устройстве** (`VinylLikedStore` → UserDefaults с полными `Track`), пока на бэкенде нет likes API.

| Действие | Поведение |
|----------|-----------|
| Like | Добавляет трек в плейлист; **не** качает файл |
| Download (Liked Songs) | Явная загрузка в stream cache + pin |
| Unlike | Убирает из плейлиста, unpin и удаляет локальный файл |
| Offline | Список показывает скачанное; Go Radio падает на shuffled downloads |

`LikedLibraryService` — фасад поверх store + cache. Событие `AppNotification.likedTracksDidChange` обновляет полки Collection.

## Метаданные альбома

Бэкенд может обогащать альбомы асинхронно (`metadata_status`: `pending` → `success` / `failed` / `skipped`).

Поля `Album` (все enrichment-поля опциональны):

| Поле | JSON | UI |
|------|------|-----|
| `coverURL` | `cover_url` | относительный путь, напр. `/api/albums/{id}/cover` |
| `genres` | `genres` | чипы на экране альбома / подсказка в сетке |
| `description` | `description` | экран альбома |
| `musicBrainzID` | `musicbrainz_id` | хранится, не показывается |
| `metadataStatus` | `metadata_status` | pending → spinner / polling |

При открытии альбома: `GET /api/albums/{id}` + треки; пока `pending` — опрос раз в ~5 с (до ~2 мин). Клиент не ходит в MusicBrainz напрямую.

## API

| Endpoint | Примечания |
|----------|------------|
| `GET /api/artists` | Пагинация; `page`, `limit`, `search` |
| `GET /api/albums` | Пагинация; `artist_id`, `search` |
| `GET /api/albums/{id}` | Один альбом (обновление метаданных) |
| `GET /api/albums/{id}/tracks` | JSON-**массив** треков |
| `GET /api/albums/{id}/cover` | JPEG — Bearer (или относительный `cover_url`) |
| `GET /api/tracks` | Пагинация; `sort`, `album_id`, `artist_id`, `search` |
| `GET /api/tracks/{id}` | Один трек |
| `GET /api/tracks/{id}/stream` | Аудио — `?token=` для AVPlayer |
| `GET /api/tracks/{id}/cover` | JPEG — Bearer |
| `GET /api/search` | `q`, `limit` |
| `GET /api/stations` | `{ items: [...] }` |
| `GET /api/radio` | `limit`, `exclude`, `artist_id`, `station`, `seed`, **`mood`** (LLM) |
| `GET /api/llm/health` | доступность локальной LLM (Ollama) |
| `POST /api/rescan` | `{ tracks_found, duration }` |

Mood-радио: `GET /api/radio?mood=спокойный вечер&limit=20` — в ответе могут быть `"source":"llm"` и `"mood":"..."`.

- `duration` — в **секундах**.
- Ошибки: `{ "error": true, "message": "..." }` при HTTP 401/4xx/5xx.
- JSON: `snake_case`. Даты: ISO-8601 с дробными секундами.

## Home: история, likes и Mood Radio

- **Recently Played** — локально в `UserDefaults` (`LocalHistoryStore`), пишется при старте трека в плеере.
- **Liked Songs** — полка + See all → `LikedSongsView` (download / unlike / offline empty state).
- **Recently Added** — `GET /api/tracks?sort=-modified_at`.
- **Go Radio** — hero; offline → очередь из скачанных likes.
- **Mood Radio** — поле + чипы (последние mood + пресеты). Секция видна только если `GET /api/llm/health` OK; ответ кэшируется ~5 мин (pull-to-refresh сбрасывает).
- **Stations** — в блоке Listen рядом с Mood.
- Модель (Ollama) настраивается на бэкенде — приложение только вызывает API.

## Авторизация (401)

Сейчас при HTTP 401 сессия сбрасывается (`AppNotification.unauthorized`) и открывается Connect. На экране настройки соединения 401 не выкидывает наружу.

После multi-source (Phase 1) 401 должен быть **локален одному источнику** («нужен новый QR»), без wipe остальных подключений. Подробности: [docs/MULTI_SERVER.md](docs/MULTI_SERVER.md).

## CarPlay

Entitlement: `GoMusic-CarPlay.entitlements` (`carplay-audio`).

Шаблоны: **Radio**, **Stations**, **Artists** (с пагинацией), **Albums** (с пагинацией), **Now Playing**.  
Если CarPlay показывает «подключитесь на iPhone» — сначала настройте соединение в приложении на телефоне.

`CarPlay.framework` — **system framework**: только Link, без Embed. Embed копирует неполный бандл и падает с «did not contain an Info.plist».

## Авторизация и хранение

| Данные | Где хранятся |
|--------|--------------|
| Bearer-токен | Keychain (кэш в памяти в `SettingsRepository`; Phase 1 → `bearerToken.<sourceId>`) |
| URL сервера | UserDefaults (Phase 1 → список `ServerProfile`) |
| Recently Played / mood history | UserDefaults (`LocalHistoryStore`; Phase 1 → per source) |
| Liked tracks (метаданные) | UserDefaults (`VinylLikedStore`; Phase 1 → per source) |
| Аудиокэш / pinned downloads | Caches/`AudioCache` |
| Кэш обложек | Caches/`ImageCache` |

## Соглашения

- Во ViewModels — **generation tokens** для поиска/пагинации, чтобы не применять устаревшие ответы.
- Модели (`Artist`, `Album`, `Track`, `Station`) — **Equatable/Hashable по `id`**.
- Очередь плеера — `@ObservationIgnored`; строки списков подписаны только на now-playing chrome, не на `currentTime`.

## Multi-server sharing (план)

Шаринг библиотек между личными серверами друзей: [docs/MULTI_SERVER.md](docs/MULTI_SERVER.md).

- **Backend Phase 1 готов** (invites, `/api/about`, QR с `name` / `invite_id`).  
- **iOS:** мульти-source клиент + switcher; invite CRUD на телефоне не нужен.  
- Фаза 3 (дедуп / cross-server radio) вне scope.

## Git

См. `.gitignore`: Xcode / `DerivedData` / `.derivedData`, userdata, секреты, шум IDE.
