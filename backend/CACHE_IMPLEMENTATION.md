# VOLTARE cache implementation

The implementation preserves Wix CMS, Teable, Firebase Auth, Firestore and FCM. Redis is optional. No production records, Render settings, schemas or credentials were changed. These changes are local and require the usual deployment approval.

## Existing architecture and changes

| Flow | Existing entry points | Implementation |
| --- | --- | --- |
| Jobs | GET /api/jobs → routes/jobs.js → jobAvailability.js → wixClient.js and recruitment.loadRoles | Cache the full Wix feed once, then preserve existing pagination and includeClosed filtering. Cache display roles separately. |
| Job detail | Flutter opens a downloaded job. Backend getJobItemById supports admin editing/deletion | Cache backend item reads. Admin edits and deletion explicitly fetch fresh data to preserve fields and backups. |
| Role choices | GET /api/application-roles → roleSelection | Cache display choices. POST /api/applications forces fresh Wix and view eligibility reads and checks each selected role before save. |
| Applications | routes/applications.js → applicant matching, Firestore locks/receipts and Teable writes | Keep durable guards, resume handling, per-role results and permanent confirmation. Do not put submissions or candidate data in Redis. |
| Login | Firebase → auth.js → Firestore profile/session → bootstrap and Teable account | Reuse successful authentication and the profile snapshot inside the same HTTP request. Every new request still checks token revocation, session and account status. |
| Admin directory | adminStore.listManagedUsers | Share overlapping in-flight directory scans. Apply each caller's filters independently. No directory response is stored in Redis. |
| Blogs | GET /api/blogs → portal.js → blogs.js → Teable, legacy Firestore, optional Substack | Cache the existing combined public response. Preserve full article bodies and the current API contract. |
| Flutter loading | providers/voltare_providers.dart refreshAll | Fetch applications, notifications and drives concurrently after jobs load. Preserve user-change checks and application-error recovery. |
| VCI, profiles, colleges, notifications | Existing authenticated routes | Preserve existing storage, release, approval and permission logic. |

There is no separate job-detail, search, category or blog-detail HTTP endpoint to invent. Full-feed caching preserves current page/filter isolation because slicing remains outside the cache. The reusable utility includes parameters in hashed cache keys for future callers.

## Cache design

`services/redis.js` owns one lazy node-redis connection. It disables offline queues, bounds connection attempts to 1.5 seconds, bounds each cache command to 200 ms, reconnects with backoff and closes during server shutdown. A command that stalls after being sent is bounded by an independent deadline and its connection is discarded. It falls back for five seconds before trying that connection again. Logs contain fixed events, never URLs or exception messages.

`services/cache.js` provides JSON cache-aside reads, validation, expiry, cloning, parameter hashing and in-process sharing of simultaneous misses. Local fallback holds at most 128 entries and 8 MiB of serialized data. Individual entries above 2 MiB are served without caching. Failed sources never become successful cached responses.

Keys use `voltare:<namespace>:v1:<group>:<generation>:<parameter-hash>`. Groups are jobs, roles and blogs. Generation tokens are random and initialized atomically, preventing resurrection of an old cache generation after a generation key is evicted. Job parameters include the Wix site and collection. Role parameters include table, view, configured field IDs and openOnly. Blog parameters include table and view.

Successful Wix insert/update/delete rotates the jobs generation. Successful role mutations through the centralized Teable service rotate roles. Successful blog publish/hide rotates blogs. Old fills remain under obsolete generation keys and expire naturally. Failed upstream writes do not invalidate. There is no KEYS scan or FLUSHALL.

Redis failure falls back to the existing sources with a bounded local cache. Failed invalidations stay pending in the process and flush before its next Redis read. During an outage, other backend instances can retain their display caches until TTL expiry. Edits made directly in Wix, Fillout or Teable also appear after TTL expiry or an explicit supported refresh. Application authorization and final eligibility do not rely on those display caches.

## Environment

| Variable | Default | Purpose |
| --- | --- | --- |
| REDIS_URL | empty | Internal Render connection URL. Empty disables Redis. |
| CACHE_NAMESPACE | NODE_ENV | Set production on Render. Separate preview environments. |
| JOBS_CACHE_TTL_SECONDS | 60 | Job listings and backend item reads. |
| ROLES_CACHE_TTL_SECONDS | 30 | Display-only roles. |
| BLOGS_CACHE_TTL_SECONDS | 120 | Published combined articles. |
| CACHE_LOG | false | Optional hit/miss events by group. |
| JOBS_CACHE_TTL_MS | legacy | Supported when the seconds variable is absent. |

The TTLs limit external-source reads while bounding visibility delays for edits outside the backend. No Redis variable belongs in Flutter. The only new production dependency is redis, pinned by package-lock.json.

## Render setup

1. Open the existing VOLTARE backend web service. Find Region in Settings, in the service details. Record the existing region. Keep the existing backend service in that region.
2. Choose New → Key Value. Use a name such as voltare-cache. Select the same region and workspace as the backend. Select the Free plan if available for your workspace. Use it for caching only.
3. After the instance is Available, open Connect and copy the Internal URL. Keep external access disabled.
4. In the backend service's Environment settings, add REDIS_URL with that URL and CACHE_NAMESPACE=production. Other cache settings have working defaults. Do not paste connection credentials into chat, screenshots or source control.
5. Deploy the reviewed changes after approval. Saving Render environment settings can trigger a deployment, so perform this activation with the approved deployment.
6. Check for the fixed log event redis_ready. Temporarily set CACHE_LOG=true when diagnosing hit/miss behavior, then turn it off to reduce log volume.

Backend deployment still uses Root Directory backend, Build Command npm ci and Start Command npm start. The Node runtime must satisfy the locked dependencies' engines. Local npm reported an existing Firebase transitive package requiring Node >=24.12.0 while this machine runs 24.2.0. Verify the Render runtime before release. Redis does not prevent Render Free web service cold starts.

Official references are [Render Key Value](https://render.com/docs/key-value), [Render regions](https://render.com/docs/regions) and [node-redis connections](https://redis.io/docs/latest/develop/clients/nodejs/connect/).

## Commands and validation

From backend, run these commands individually.

```powershell
npm.cmd ci
npm.cmd test
npm.cmd run test:e2e
npm.cmd start
```

From flutter_app, run these commands individually.

```powershell
flutter pub get
flutter analyze
flutter test
flutter build web --release --dart-define-from-file=render.json
```

Verification results
- Backend npm test passed 84 tests.
- Firebase emulator journeys passed 14 tests, including application save failures, partial retries, three-role submissions, duplicate prevention, VCI release/history and college permissions.
- Flutter analyze --no-pub passed with no issues.
- Flutter test --no-pub passed 65 tests, with 4 existing skips.
- Production JavaScript web build passed using render.json.
- git diff --check passed.
- The original Flutter test run was blocked by OneDrive read-only build artifacts. Tests and the web build succeeded from a temporary copy of the same tracked project files outside OneDrive.
- The web build's optional WebAssembly dry run warned about existing flutter_secure_storage_web and image dependencies. The supported JavaScript web output built successfully.
- No live Redis provider connection has been tested because the Render instance has not been created. No production records or external settings were changed.

Files added
- src/services/cache.js and src/services/redis.js.
- test/cache.test.js, test/redis.test.js, test/redisClient.test.js, test/authPerformance.test.js and test/blogCache.test.js.
- CACHE_IMPLEMENTATION.md.

Files modified
- package.json, package-lock.json and .env.example.
- src/config/env.js, src/server.js and src/middleware/auth.js.
- src/routes/jobs.js, applications.js, profile.js, profiles.js and recruitmentAdmin.js.
- src/services/wixClient.js, recruitment.js, jobAvailability.js, blogs.js, adminStore.js and teable/teableService.js.
- ../flutter_app/lib/providers/voltare_providers.dart.

 The connection test uses the installed Redis client over TCP against a local RESP fixture. It verifies connection, shared cache reads, expiry, generation eviction, invalidation and a deliberately stalled command. It does not claim a connection to an unprovisioned Render instance.

Controlled measurements show 20 simultaneous identical requests use one source call instead of 20. The authentication test shows one Firebase verification instead of two within an admin request, with a fresh disabled-user check on the next request. These are source-call measurements, not production latency claims. Source latency and Render network performance still require measurement after deployment.

The dependency audit reports 8 moderate advisories in the existing Firebase dependency tree and 1 high advisory in existing Zod. None is in the added Redis dependency. Major Firebase/Zod upgrades were left outside this performance change and remain release work to review.

## Rollback and limitations

Remove REDIS_URL and redeploy to disable the shared cache. Bounded local caching remains functional. To reverse the whole change, revert the reviewed performance commit, including lockfile and Flutter loading change. No database migration or data rollback is needed.

Before scaling to multiple busy instances, measure duplicate cache fills across processes and directory scan volume. Current coalescing is within each backend process, and a cold directory load still reads the full managed-user list. No Redis queue, permanent Redis application storage, public metrics endpoint or cross-request authorization cache was introduced.
