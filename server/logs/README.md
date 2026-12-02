# couchsubs-logs

"Günlüğü gönder": GitHub hesabı olmayan kullanıcı günlüğünü uygulamadan tek dokunuşla gönderir, karşılığında kısa bir kod
alır (`CS-7F3K9Q`); kodu X'te ya da GitHub'da yazar, günlük kodla indirilir. Günlük uygulamada maskelenir (LogShare:
hesap kimliği, jeton, Authorization satırı, çeviri motoru anahtarları `***` olur), gzip'lenip gönderilir. Havuz
(`server/pool`) ve paket (`server/packs`) Worker'larından ayrıdır; onlara dokunmaz.

| Yol | Ne yapar |
|---|---|
| `POST /v1/logs` | Gövde gzip (`Content-Type: application/gzip`), sıkıştırılmış en çok 5 MB, açılmış en çok 64 MB. IP başına saatte 5 yükleme (`429` + `retry-after`). Yanıt `201 {"code":"CS-XXXXXX"}`. |
| `GET /v1/logs/<kod>` | Yalnız `Authorization: Bearer <LOGS_ADMIN_TOKEN>`; gzip'li gövde aynen. Anahtarsız, yanlış anahtarlı ya da bilinmeyen kod `404`. |

Depolama: R2 kovası `couchsubs-logs`; günlükler `logs/<kod>.gz`, saatlik IP sayaçları `rate/<saat>/<özet>` (IP açık
yazılmaz; tuzlu SHA-256 özetinin başı). 30 gün sonra silme: R2 yaşam döngüsü kuralı ve ayrıca günlük cron temizliği.

Uygulamalardaki adres: `https://couchsubs-logs.enmera.workers.dev/v1/logs` (Mac/iPhone `core/.../LogUpload.swift`,
Windows `CouchSubs.Core/LogUpload.cs`, Android `core/LogUpload.kt`).

## Kurulum ve deploy (bir kez)

```sh
cd server/logs
npx wrangler r2 bucket create couchsubs-logs
npx wrangler r2 bucket lifecycle add couchsubs-logs logs-30-gun logs/ --expire-days 30
npx wrangler r2 bucket lifecycle add couchsubs-logs rate-1-gun rate/ --expire-days 1
npx wrangler secret put LOGS_ADMIN_TOKEN      # uzun rastgele değer; ~/.config/couchsubs/logs.env ile aynı
npx wrangler secret put RATE_SALT             # isteğe bağlı; IP özetinin tuzu
npx wrangler deploy
```

Test: `node --test` (ağ yok, R2 bellekte taklit edilir).
