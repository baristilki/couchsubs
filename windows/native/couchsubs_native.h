/* SPDX-License-Identifier: AGPL-3.0-only */
/* CouchSubs'ın Windows uygulaması için libchiaki üstünde düz C arayüzü (couchsubs_native.dll).
 * C# tarafı yalnız bu başlıktaki işlevleri P/Invoke ile çağırır; libchiaki yapılarına doğrudan dokunmaz.
 * Bütün dizgeler UTF-8, bütün işlevler iş parçacığı güvenlidir. Dönüş değeri 0 = başarı, diğerleri hata. */
#ifndef COUCHSUBS_NATIVE_H
#define COUCHSUBS_NATIVE_H

#include <stddef.h>
#include <stdint.h>

#ifdef _WIN32
#define CS_API __declspec(dllexport)
#else
#define CS_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* libchiaki günlük satırı. level: 0 hata, 1 uyarı, 2 bilgi. */
typedef void (*cs_log_cb)(int level, const char *message, void *user);

/* Ağ yığınını hazırlar (WSAStartup). Uygulama açılışında bir kez çağrılır. */
CS_API int cs_init(void);

/* --- PS5 arama ve uyandırma --- */

/* Bulunan her PS5 için çağrılır. awake: 1 açık, 0 dinlenme modunda. */
typedef void (*cs_console_cb)(const char *host, const char *name, int awake, void *user);

/* targets: sorulacak IPv4 adresleri (ör. "192.168.1.20", "255.255.255.255"). timeout_ms boyunca
 * aramayı 500 ms'de bir tekrarlar; aynı PS5 birden çok kez bildirilebilir. Bloklar. */
CS_API int cs_discover(const char *const *targets, int target_count, int timeout_ms, cs_console_cb callback, void *user);

/* cs_console_cb'nin genişletilmişi: PS5'te çalışan uygulamanın kimliği ve adı da gelir (yoksa NULL). */
typedef void (*cs_console_ex_cb)(const char *host, const char *name, int awake, const char *running_app_titleid,
		const char *running_app_name, void *user);

/* cs_discover ile aynı; yanıtlar cs_console_ex_cb ile bildirilir. */
CS_API int cs_discover_ex(const char *const *targets, int target_count, int timeout_ms, cs_console_ex_cb callback, void *user);

/* cs_console_ex_cb'ye ek olarak PS5'in değişmeyen kimliği (keşif yanıtındaki host-id, yani PS5'in MAC adresi; yoksa NULL). */
typedef void (*cs_console_id_cb)(const char *host, const char *name, int awake, const char *running_app_titleid,
		const char *running_app_name, const char *host_id, void *user);

/* cs_discover ile aynı; yanıtlar cs_console_id_cb ile bildirilir. */
CS_API int cs_discover_id(const char *const *targets, int target_count, int timeout_ms, cs_console_id_cb callback, void *user);

/* Aranan konsol türleri (cs_discover_kind). Yukarıdaki eski işlevler yalnız PS5 arar. */
enum {
    CS_KIND_PS5 = 1,
    CS_KIND_PS4 = 2
};

/* cs_console_id_cb'ye ek olarak konsolun türü (kind: 5 PS5, 4 PS4) ve sistem yazılımı sürümü (keşif yanıtındaki
 * system-version, ör. "08520001"; yoksa NULL). PS4'ün kayıt hedefi sürümden seçilir. */
typedef void (*cs_console_kind_cb)(const char *host, const char *name, int awake, const char *running_app_titleid,
		const char *running_app_name, const char *host_id, int kind, const char *system_version, void *user);

/* cs_discover ile aynı; kinds (CS_KIND_PS5 | CS_KIND_PS4) türlerine ayrı paket gider (PS5 9302, PS4 987 kapısı). */
CS_API int cs_discover_kind(const char *const *targets, int target_count, int timeout_ms, int kinds,
		cs_console_kind_cb callback, void *user);

/* Kayıtlı PS5'i dinlenme modundan uyandırır. credential: kayıt anahtarının onaltılık değeri. */
CS_API int cs_wake(const char *host, uint64_t credential);

/* cs_wake ile aynı; ps5 0 ise PS4 uyandırılır (PS4'ün kapısı ve protokolü). */
CS_API int cs_wake_kind(const char *host, uint64_t credential, int ps5);

/* --- Kayıt (PS5'in "Cihazı Eşleştir" kodu) --- */

typedef struct {
    char nickname[0x20];      /* sıfırla biten PS5 adı */
    uint8_t regist_key[0x10]; /* ASCII onaltılık, sıfırla doldurulmuş */
    uint8_t morning[0x10];
    uint8_t server_mac[6];    /* PS5'in MAC adresi (keşifteki host-id ile aynı) */
} cs_registered_console;

/* Bloklar (en çok ~30 sn). Başarısızlıkta *reason, PS5'in bildirdiği nedeni taşır
 * (ör. 0x80108b02 = hesap tanınmadı); bilinmiyorsa 0. Dönüş: 0 başarı, 1 başarısız, 2 iptal, <0 başlatılamadı. */
CS_API int cs_register(const char *host, const uint8_t account_id[8], uint32_t pin,
                       cs_registered_console *out, uint32_t *reason, cs_log_cb log, void *user);

/* cs_register ile aynı; target libchiaki'nin ChiakiTarget değeri (PS5 1000100; PS4 8.0+ 1000, 7.x 900, eski 800).
 * cs_register PS5 hedefiyle bunu çağırır. */
CS_API int cs_register_target(const char *host, const uint8_t account_id[8], uint32_t pin, int target,
                              cs_registered_console *out, uint32_t *reason, cs_log_cb log, void *user);

/* cs_register_target ile aynı; broadcast 1 ise kayıt araması (SRC2/SRC3) bağlanmamış soketten gönderilir ve yanıt
 * hangi adresten gelirse alınır (libchiaki ChiakiRegistInfo.broadcast). host 255.255.255.255 ise ağın tamamına sorulur.
 * cs_register_target broadcast 0 ile bunu çağırır. */
CS_API int cs_register_search(const char *host, const uint8_t account_id[8], uint32_t pin, int target, int broadcast,
                              cs_registered_console *out, uint32_t *reason, cs_log_cb log, void *user);

/* --- Görüntü akışı --- */

/* Çözülmüş kare: BGRA, satır başına stride bayt. Bellek yalnız geri çağrı süresince geçerlidir. */
typedef void (*cs_frame_cb)(const uint8_t *bgra, int width, int height, int stride, void *user);

/* Oturum olayları. */
enum {
    CS_EVENT_CONNECTED = 0,
    CS_EVENT_QUIT = 1,            /* quit_reason: aşağıdaki CS_QUIT_* değerlerinden biri */
    CS_EVENT_LOGIN_PIN = 2        /* PS5 giriş şifresi istiyor; quit_reason 1 ise önceki şifre yanlıştı */
};
enum {
    CS_QUIT_STOPPED = 0,
    CS_QUIT_IN_USE = 1,           /* Remote Play başka cihazda kullanılıyor */
    CS_QUIT_REFUSED = 2,          /* PS5'in adresi TCP bağlantısını reddetti (yeni uyanıyor ya da adres değişmiş); eşleme sorunu değil */
    CS_QUIT_NETWORK = 3,          /* bağlantı koptu */
    CS_QUIT_OTHER = 4,            /* reason_text açıklar */
    CS_QUIT_RP_CRASHED = 5,       /* PS5'teki Uzaktan Oynatma çöktü (CHIAKI_QUIT_REASON_SESSION_REQUEST_RP_CRASH, GitHub #519) */
    CS_QUIT_PSN_REGIST_FAILED = 6, /* PSN üzerinden eşleme reddedildi: yeniden eşleme gerekir */
    CS_QUIT_CONSOLE_CLOSED = 7     /* PS5 akışı kendisi kapattı (ör. oyun sırasında kullanıcı değişti); reason_text PS5'in nedeni */
};
typedef void (*cs_event_cb)(int event, int quit_reason, const char *reason_text, void *user);

typedef struct cs_session cs_session;

/* Ses ve kol girdisi kapalı, 1080p/30 H.264 akışı açar. Her kare çözülür; en çok max_fps kez
 * BGRA'ya çevrilip frame geri çağrısına verilir. Hata olursa NULL. Geri çağrılar oturumun kendi
 * iş parçacığında gelir. */
CS_API cs_session *cs_session_start(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
                                    const uint8_t account_id[8], int max_fps,
                                    cs_frame_cb frame, cs_event_cb event, cs_log_cb log, void *user);

/* cs_session_start ile aynı; video_height 720 ise 720p (~10 Mbit/sn), değilse 1080p (~15 Mbit/sn) istenir. Bağlantı
 * kablosuz ağda sık koparsa uygulama sonraki oturumları 720p açar. */
CS_API cs_session *cs_session_start_ex(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
                                       const uint8_t account_id[8], int max_fps, int video_height,
                                       cs_frame_cb frame, cs_event_cb event, cs_log_cb log, void *user);

/* Çözülmüş oyun sesi: 16 bit işaretli PCM, kanallar iç içe (frames x channels örnek). Bellek yalnız geri çağrı
 * süresince geçerlidir; oturumun ses iş parçacığında gelir. */
typedef void (*cs_audio_cb)(const int16_t *pcm, int frames, int channels, int rate, void *user);

#define CS_QUALITY_STANDARD 0
#define CS_QUALITY_HIGH 1
/* Yüksek kalitede istenen bit hızı (kbps); standart 1080p 15000'dir. */
#define CS_HIGH_BITRATE_KBPS 40000

/* cs_session_start_ex gibi; ek olarak (fork):
 *   video_fps: PS5'ten istenen kare hızı, 30 ya da 60 (başka değer 30 sayılır).
 *   quality:   CS_QUALITY_HIGH ise HEVC ve CS_HIGH_BITRATE_KBPS (720p'de yüksek bit hızı istenmez; HEVC çözücü yoksa H.264).
 *   audio:     NULL değilse oyun sesi açılır, Opus çözülüp PCM olarak verilir ("Yayın penceresi" için). */
CS_API cs_session *cs_session_start_ex2(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
                                        const uint8_t account_id[8], int max_fps, int video_fps, int video_height,
                                        int quality, cs_frame_cb frame, cs_audio_cb audio, cs_event_cb event,
                                        cs_log_cb log, void *user);

/* Sol çubuğu yatayda left_x konumuna getirir (0: ortada), diğer tuşlar boşta. PS5 Remote Play bağlantısında hiç kol
 * girdisi olmayınca bağlantı 20 dakikada bir kapanıyordu; ara sıra oyunun ölü bölgesinde kalan küçük bir dürtme
 * gönderilir. Olay geri çağrısı içinden çağrılmamalı. */
CS_API int cs_session_nudge(cs_session *session, int left_x);
/* cs_session_start_ex ile aynı; ps5 0 ise PS4'e bağlanılır (H.264; düz PS4'te 1080p isteği 720p'ye iner, PS4 Pro
 * 1080p verir). cs_session_start_ex PS5 ile bunu çağırır. */
CS_API cs_session *cs_session_start_console(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
                                            const uint8_t account_id[8], int max_fps, int video_height, int ps5,
                                            cs_frame_cb frame, cs_event_cb event, cs_log_cb log, void *user);

/* Fork: cs_session_start_ex2 + ps5 (0: PS4; PS4'te HEVC ve yüksek bit hızı istenmez, görüntü H.264). */
CS_API cs_session *cs_session_start_ex3(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
                                        const uint8_t account_id[8], int max_fps, int video_fps, int video_height,
                                        int quality, int ps5, cs_frame_cb frame, cs_audio_cb audio, cs_event_cb event,
                                        cs_log_cb log, void *user);

/* PS5'in istediği giriş şifresini (ASCII rakamlar) gönderir. Olay geri çağrısı içinden çağrılmamalı (libchiaki olayı
 * kilit tutarken verir). Dönüş: 0 başarı. */
CS_API int cs_session_set_login_pin(cs_session *session, const uint8_t *pin, size_t pin_size);

/* Oturumu durdurur, iş parçacıklarını bekler ve belleği bırakır. Geri çağrı içinden çağrılmamalı. */
CS_API void cs_session_stop(cs_session *session);

/* --- Çökme kaydı (yalnız Windows; öteki sistemlerde -1 döner) --- */

/* Süreç yerel bir hatayla (erişim ihlali gibi) kapanırken directory (UTF-16) klasörüne cokme-<zaman>-<süreç>-<sıra>.txt
 * özetini ve aynı adlı küçük .dmp dökümünü yazan işleyicileri kurar. header (UTF-8, satır sonlarıyla) özetin başına olduğu
 * gibi yazılır (sürüm, işletim sistemi). Süreç başına bir kez; sonraki çağrılar bir şey yapmaz. */
CS_API int cs_crash_install(const uint16_t *directory, const char *header);

/* Yalnız testler: kasıtlı erişim ihlali. kind 0: çağıran iş parçacığında geçersiz adrese yazma; 1: yerel iş parçacığında
 * aynısı; 2: yerel iş parçacığında bırakılmış belleğe atlama (adres hiçbir modüle düşmez). Dönmez. */
CS_API void cs_crash_test(int kind);

#ifdef __cplusplus
}
#endif

#endif
