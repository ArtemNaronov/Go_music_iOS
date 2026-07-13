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
| **Home** | Размер библиотеки, Go Radio |
| **Stations** | Станции по тегам → radio станции |
| **Search** | Артисты, альбомы, треки (с debounce); radio «похожие» |
| **Artists** | Пагинированный список → альбомы → карточка альбома |
| **Альбом** | Обложка, жанры, описание, опрос обогащения метаданных |
| **Плеер** | Очередь, shuffle/repeat, scrubber, Lock Screen / Control Center |
| **Кэш** | Диск для стримов (LRU ~2 ГБ) + обложки (память LRU + диск ~200 МБ) |
| **CarPlay** | Radio, Stations, Artists/Albums с Load More, Now Playing |
| **Settings** | Подключение, rescan, очистка кэшей, debug-лог |

Альбомы и треки открываются через **Search** или **Artists** — отдельных вкладок Albums/Tracks нет.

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
| **Views** | Только SwiftUI |
| **ViewModels** | UI-состояние, `@Observable`, `@MainActor` |
| **Repositories** | Доступ к данным (`MusicRepository`, `SettingsRepository`) |
| **Services** | Keychain, настройки, `ImageLoader`, `StreamCacheService` |
| **Networking** | `APIClient`, `APIEndpoint`, ошибки (не на MainActor) |
| **Player** | `PlayerService`, AVPlayer, Now Playing, radio |

### Внедрение зависимостей

`AppDependencies` — composition root, прокидывается через SwiftUI `Environment`.  
`PlayerService` помечен `@ObservationIgnored`, чтобы тики плеера не перерисовывали всё приложение.  
`PlayerState` инжектится через `.environment(playerService.state)` из `MainTabView`.

## Структура проекта

```
GoMusic/
├── App/              # Точка входа, DI, AppDelegate (сцены CarPlay)
├── Core/
│   ├── Networking/   # APIClient, endpoints, ошибки
│   ├── Models/       # Artist, Album, Track, Station, …
│   ├── Services/     # Keychain, настройки, ImageLoader, кэш стримов
│   ├── Repositories/
│   └── Debug/
├── ViewModels/
├── Views/            # Home, Stations, Search, Artists, Albums (detail), …
├── Components/
├── Player/           # PlayerService, AV engine, Now Playing
├── CarPlay/
├── Settings/
├── Extensions/
└── Utils/
```

## Вкладки

`Home` · `Stations` · `Search` · `Artists` · `Settings`

Плюс постоянный мини-плеер и sheet Now Playing.

## Плеер и медиа

- **AVPlayer** с `automaticallyWaitsToMinimizeStalling = false` (ранний старт).
- **Stream URL** с `?token=` — Range-запросы без проблем с заголовком Authorization.
- **Обложки / JSON API** — `Authorization: Bearer …` (не query-токен).
- **Фоновое аудио**, remote commands (play/pause/next/previous/seek), обложка на Lock Screen.
- **Кэш стрима:** miss → стрим + фоновая загрузка → переход на файл; LRU eviction.
- **ImageLoader:** dedup in-flight, LRU в памяти (~120), LRU на диске (~200 МБ); даунсэмпл через ImageIO.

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
| `GET /api/radio` | `limit`, `exclude`, `artist_id`, `station`, `seed` |
| `POST /api/rescan` | `{ tracks_found, duration }` |

- `duration` — в **секундах**.
- Ошибки: `{ "error": true, "message": "..." }` при HTTP 401/4xx/5xx.
- JSON: `snake_case`. Даты: ISO-8601 с дробными секундами.

## CarPlay

Entitlement: `GoMusic-CarPlay.entitlements` (`carplay-audio`).

Шаблоны: **Radio**, **Stations**, **Artists** (с пагинацией), **Albums** (с пагинацией), **Now Playing**.  
Если CarPlay показывает «подключитесь на iPhone» — сначала настройте соединение в приложении на телефоне.

## Авторизация и хранение

| Данные | Где хранятся |
|--------|--------------|
| Bearer-токен | Keychain (кэш в памяти в `SettingsRepository`) |
| URL сервера | UserDefaults |
| Аудиокэш | Caches/`AudioCache` |
| Кэш обложек | Caches/`ImageCache` |

## Соглашения

- Во ViewModels — **generation tokens** для поиска/пагинации, чтобы не применять устаревшие ответы.
- Модели (`Artist`, `Album`, `Track`, `Station`) — **Equatable/Hashable по `id`**.
- Очередь плеера — `@ObservationIgnored`; строки списков подписаны только на now-playing chrome, не на `currentTime`.

## Git

См. `.gitignore`: Xcode / `DerivedData` / `.derivedData`, userdata, секреты, шум IDE.
