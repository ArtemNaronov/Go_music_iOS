# GoMusic — iOS Client

Native SwiftUI music player for a personal Go backend: [Go_music_backend](https://github.com/ArtemNaronov/Go_music_backend).

## Requirements

- Xcode 16+
- iOS 18+
- Swift 6

## Open

```bash
open GoMusic.xcodeproj
```

Select your Development Team in Signing & Capabilities, then run on a device or simulator.

## Features

| Area | What’s included |
|------|-----------------|
| **Connect** | Server URL + bearer token; QR setup; Keychain storage |
| **Home** | Library size, Go Radio |
| **Stations** | Tagged stations → station radio |
| **Search** | Artists, albums, tracks (debounced); similar-track radio |
| **Artists** | Paginated list → albums → album detail |
| **Album detail** | Cover, genres, description, metadata enrichment polling |
| **Player** | Queue, shuffle/repeat, scrubber, Lock Screen / Control Center |
| **Cache** | Disk stream cache (LRU ~2 GB) + image cache (memory LRU + disk ~200 MB) |
| **CarPlay** | Radio, Stations, Artists/Albums with Load More, Now Playing |
| **Settings** | Connection, rescan, clear caches, debug log |

Albums and tracks are reached via **Search** or **Artists** — there are no dedicated Albums/Tracks tabs.

## Architecture

```
Presentation (Views + ViewModels)
        ↓
    Repositories
        ↓
Services / APIClient / Player
        ↓
     Backend API
```

| Layer | Responsibility |
|-------|----------------|
| **Views** | SwiftUI only |
| **ViewModels** | UI state, `@Observable`, `@MainActor` |
| **Repositories** | Data access (`MusicRepository`, `SettingsRepository`) |
| **Services** | Keychain, settings, `ImageLoader`, `StreamCacheService` |
| **Networking** | `APIClient`, `APIEndpoint`, errors (off MainActor) |
| **Player** | `PlayerService`, AVPlayer engine, Now Playing, radio |

### Dependency injection

`AppDependencies` is the composition root, injected via SwiftUI `Environment`.  
`PlayerService` is `@ObservationIgnored` so playback ticks do not redraw the whole app.  
`PlayerState` is injected with `.environment(playerService.state)` from `MainTabView`.

## Project structure

```
GoMusic/
├── App/              # Entry, DI, AppDelegate (CarPlay scenes)
├── Core/
│   ├── Networking/   # APIClient, endpoints, errors
│   ├── Models/       # Artist, Album, Track, Station, …
│   ├── Services/     # Keychain, settings, ImageLoader, stream cache
│   ├── Repositories/
│   └── Debug/
├── ViewModels/
├── Views/            # Home, Stations, Search, Artists, Albums (detail), …
├── Components/
├── Player/           # PlayerService, AV engine, Now Playing helpers
├── CarPlay/
├── Settings/
├── Extensions/
└── Utils/
```

## Tabs

`Home` · `Stations` · `Search` · `Artists` · `Settings`

Plus persistent mini-player and Now Playing sheet.

## Player & media

- **AVPlayer** with `automaticallyWaitsToMinimizeStalling = false` (earlier start).
- **Stream URL** uses `?token=` so Range requests work without Authorization-header issues.
- **Covers / JSON API** use `Authorization: Bearer …` (not query token).
- **Background audio**, remote commands (play/pause/next/previous/seek), Lock Screen artwork.
- **Stream cache:** miss → stream + background download → swap to file when ready; LRU eviction.
- **ImageLoader:** in-flight dedup, memory LRU (~120), disk LRU (~200 MB); ImageIO downsampling.

## Album metadata

Backend may enrich albums asynchronously (`metadata_status`: `pending` → `success` / `failed` / `skipped`).

`Album` fields (all enrichment fields optional):

| Field | JSON | UI |
|-------|------|-----|
| `coverURL` | `cover_url` | relative path, e.g. `/api/albums/{id}/cover` |
| `genres` | `genres` | chips on album detail / grid hint |
| `description` | `description` | album detail |
| `musicBrainzID` | `musicbrainz_id` | stored, not shown |
| `metadataStatus` | `metadata_status` | pending → spinner / poll |

On album open: `GET /api/albums/{id}` + tracks; while `pending`, poll every ~5 s (up to ~2 min). Client never calls MusicBrainz directly.

## API

| Endpoint | Notes |
|----------|--------|
| `GET /api/artists` | Paginated; `page`, `limit`, `search` |
| `GET /api/albums` | Paginated; `artist_id`, `search` |
| `GET /api/albums/{id}` | Single album (metadata refresh) |
| `GET /api/albums/{id}/tracks` | JSON **array** of tracks |
| `GET /api/albums/{id}/cover` | JPEG — Bearer (or relative `cover_url`) |
| `GET /api/tracks` | Paginated; `sort`, `album_id`, `artist_id`, `search` |
| `GET /api/tracks/{id}` | Single track |
| `GET /api/tracks/{id}/stream` | Audio — `?token=` for AVPlayer |
| `GET /api/tracks/{id}/cover` | JPEG — Bearer |
| `GET /api/search` | `q`, `limit` |
| `GET /api/stations` | `{ items: [...] }` |
| `GET /api/radio` | `limit`, `exclude`, `artist_id`, `station`, `seed` |
| `POST /api/rescan` | `{ tracks_found, duration }` |

- `duration` is in **seconds**.
- Errors: `{ "error": true, "message": "..." }` with HTTP 401/4xx/5xx.
- JSON: `snake_case`. Dates: ISO-8601 with fractional seconds.

## CarPlay

Entitlement: `GoMusic-CarPlay.entitlements` (`carplay-audio`).

Templates: **Radio**, **Stations**, **Artists** (paginated), **Albums** (paginated), **Now Playing**.  
Configure the phone connection first if CarPlay shows the “connect on iPhone” message.

## Auth & storage

| Data | Storage |
|------|---------|
| Bearer token | Keychain (cached in memory in `SettingsRepository`) |
| Server URL | UserDefaults |
| Audio cache | Caches/`AudioCache` |
| Image cache | Caches/`ImageCache` |

## Conventions

- ViewModels use **generation tokens** for search/pagination to avoid stale responses.
- Models (`Artist`, `Album`, `Track`, `Station`) are **Equatable/Hashable by `id`**.
- Player queue is `@ObservationIgnored`; list rows observe only now-playing chrome, not `currentTime`.

## Git

See `.gitignore` for Xcode/`DerivedData`/`.derivedData`, user data, secrets, and IDE noise.
