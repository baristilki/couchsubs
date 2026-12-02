/* SPDX-License-Identifier: AGPL-3.0-only */
/* couchsubs_native.h arayüzünün libchiaki + FFmpeg üstündeki gerçeklemesi.
 * Davranış Mac sürümüyle (remoteplay/Sources/RemotePlay) aynıdır. */

#include "couchsubs_native.h"

#include <chiaki/common.h>
#include <chiaki/discovery.h>
#include <chiaki/log.h>
#include <chiaki/regist.h>
#include <chiaki/session.h>
#include <chiaki/thread.h>
#include <chiaki/time.h>

#include <libavcodec/avcodec.h>
#include <libavutil/frame.h>
#include <libavutil/hwcontext.h>
#include <libavutil/log.h>
#include <libavutil/mem.h>
#include <libswscale/swscale.h>

#include <opus.h>

#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#ifndef SIO_UDP_CONNRESET
#define SIO_UDP_CONNRESET _WSAIOW(IOC_VENDOR, 12)
#endif
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <pthread.h>
#include <time.h>
#endif

#define CS_LOG_MASK (CHIAKI_LOG_ERROR | CHIAKI_LOG_WARNING | CHIAKI_LOG_INFO)

/* PS5 ağ taramasının seyreltilmesi (SweepPacing ile aynı). */
#define CS_SWEEP_MIN_TARGETS 8
#define CS_SWEEP_ROUNDS 2
#define CS_SWEEP_PACE_MS 4

static void cs_sleep_ms(unsigned int ms)
{
#ifdef _WIN32
	Sleep(ms);
#else
	struct timespec ts = { ms / 1000, (long)(ms % 1000) * 1000000L };
	nanosleep(&ts, NULL);
#endif
}

static int cs_level(ChiakiLogLevel level)
{
	if(level & CHIAKI_LOG_ERROR)
		return 0;
	if(level & CHIAKI_LOG_WARNING)
		return 1;
	return 2;
}

/* --- Günlük --- */

typedef struct {
	cs_log_cb cb;
	void *user;
} cs_log_target;

static void cs_log_forward(ChiakiLogLevel level, const char *message, void *user)
{
	cs_log_target *target = user;
	if(target && target->cb && message)
		target->cb(cs_level(level), message, target->user);
}

static void cs_logf(cs_log_cb cb, void *user, int level, const char *fmt, const char *arg)
{
	if(!cb)
		return;
	char line[256];
	snprintf(line, sizeof(line), fmt, arg);
	cb(level, line, user);
}

/* --- Başlatma --- */

static int cs_init_result = -1;

/* chiaki_lib_init WSAStartup'ı ve FEC'in Galois tablolarını hazırlar; bir kez yeterli. */
static void cs_init_once(void)
{
	/* FFmpeg günlüğü kapalı: uygulama penceresinde stderr yok, bozuk karelerde satır yağar. */
	av_log_set_level(AV_LOG_QUIET);
	cs_init_result = (int)chiaki_lib_init();
}

#ifdef _WIN32
static INIT_ONCE cs_once = INIT_ONCE_STATIC_INIT;

static BOOL CALLBACK cs_init_once_win(PINIT_ONCE once, PVOID parameter, PVOID *context)
{
	(void)once;
	(void)parameter;
	(void)context;
	cs_init_once();
	return TRUE;
}
#else
static pthread_once_t cs_once = PTHREAD_ONCE_INIT;
#endif

CS_API int cs_init(void)
{
#ifdef _WIN32
	InitOnceExecuteOnce(&cs_once, cs_init_once_win, NULL, NULL);
#else
	pthread_once(&cs_once, cs_init_once);
#endif
	return cs_init_result;
}

/* --- PS5/PS4 arama ve uyandırma --- */

typedef struct {
	cs_console_cb cb;
	cs_console_ex_cb ex_cb;
	void *user;
	cs_console_id_cb id_cb;
	cs_console_kind_cb kind_cb;
	int kinds; /* CS_KIND_PS5 | CS_KIND_PS4; eski işlevler yalnız PS5 arar */
} cs_discover_ctx;

static void cs_discovery_cb(ChiakiDiscoveryHost *host, void *user)
{
	cs_discover_ctx *ctx = user;
	if(!host || !host->host_addr)
		return;
	bool ps5 = chiaki_discovery_host_is_ps5(host);
	if(!(ctx->kinds & (ps5 ? CS_KIND_PS5 : CS_KIND_PS4)))
		return;
	const char *name = host->host_name ? host->host_name : (ps5 ? "PS5" : "PS4");
	int awake = host->state == CHIAKI_DISCOVERY_HOST_STATE_READY ? 1 : 0;
	if(ctx->kind_cb)
		ctx->kind_cb(host->host_addr, name, awake, host->running_app_titleid, host->running_app_name, host->host_id,
				ps5 ? 5 : 4, host->system_version, ctx->user);
	else if(ctx->id_cb)
		ctx->id_cb(host->host_addr, name, awake, host->running_app_titleid, host->running_app_name, host->host_id, ctx->user);
	else if(ctx->ex_cb)
		ctx->ex_cb(host->host_addr, name, awake, host->running_app_titleid, host->running_app_name, ctx->user);
	else
		ctx->cb(host->host_addr, name, awake, ctx->user);
}

static int cs_discover_run(const char *const *targets, int target_count, int timeout_ms, cs_discover_ctx ctx);

CS_API int cs_discover(const char *const *targets, int target_count, int timeout_ms, cs_console_cb callback, void *user)
{
	if(!targets || target_count <= 0 || !callback)
		return 1;
	cs_discover_ctx ctx = { callback, NULL, user, NULL, NULL, CS_KIND_PS5 };
	return cs_discover_run(targets, target_count, timeout_ms, ctx);
}

CS_API int cs_discover_ex(const char *const *targets, int target_count, int timeout_ms, cs_console_ex_cb callback, void *user)
{
	if(!targets || target_count <= 0 || !callback)
		return 1;
	cs_discover_ctx ctx = { NULL, callback, user, NULL, NULL, CS_KIND_PS5 };
	return cs_discover_run(targets, target_count, timeout_ms, ctx);
}

CS_API int cs_discover_id(const char *const *targets, int target_count, int timeout_ms, cs_console_id_cb callback, void *user)
{
	if(!targets || target_count <= 0 || !callback)
		return 1;
	cs_discover_ctx ctx = { NULL, NULL, user, callback, NULL, CS_KIND_PS5 };
	return cs_discover_run(targets, target_count, timeout_ms, ctx);
}

CS_API int cs_discover_kind(const char *const *targets, int target_count, int timeout_ms, int kinds,
		cs_console_kind_cb callback, void *user)
{
	if(!targets || target_count <= 0 || !callback || !(kinds & (CS_KIND_PS5 | CS_KIND_PS4)))
		return 1;
	cs_discover_ctx ctx = { NULL, NULL, user, NULL, callback, kinds & (CS_KIND_PS5 | CS_KIND_PS4) };
	return cs_discover_run(targets, target_count, timeout_ms, ctx);
}

static int cs_discover_run(const char *const *targets, int target_count, int timeout_ms, cs_discover_ctx ctx)
{

	/* Hedefsiz günlük: satırlar düşürülür (libchiaki'nin varsayılanı stdout'a yazardı). */
	ChiakiLog log;
	chiaki_log_init(&log, CHIAKI_LOG_ERROR, cs_log_forward, NULL);

	ChiakiDiscovery discovery;
	if(chiaki_discovery_init(&discovery, &log, AF_INET) != CHIAKI_ERR_SUCCESS)
		return -1;

#ifdef _WIN32
	/* Windows'ta ulaşılamayan bir adrese gönderilen paketin ICMP yanıtı recvfrom'u WSAECONNRESET ile
	 * bozar ve chiaki'nin arama iş parçacığı kapanır; tüm ağı taradığımız için bu kapatılmalı. */
	{
		BOOL report = FALSE;
		DWORD returned = 0;
		WSAIoctl(discovery.socket, SIO_UDP_CONNRESET, &report, sizeof(report), NULL, 0, &returned, NULL, NULL);
	}
#endif

	ChiakiDiscoveryThread thread;
	if(chiaki_discovery_thread_start(&thread, &discovery, cs_discovery_cb, &ctx) != CHIAKI_ERR_SUCCESS)
	{
		chiaki_discovery_fini(&discovery);
		return -1;
	}

	struct sockaddr_in *addresses = calloc((size_t)target_count, sizeof(struct sockaddr_in));
	int address_count = 0;
	if(addresses)
	{
		for(int i = 0; i < target_count; i++)
		{
			if(!targets[i])
				continue;
			struct sockaddr_in *address = &addresses[address_count];
			address->sin_family = AF_INET;
			if(inet_pton(AF_INET, targets[i], &address->sin_addr) == 1)
				address_count++;
		}
	}

	/* Her tür için ayrı paket: kapı ve protokol sürümü farklı (PS5 9302/00030010, PS4 987/00020020). Kayıtlı PS5
	 * aranırken yalnız PS5 paketi gider. */
	char version_ps5[] = CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS5;
	char version_ps4[] = CHIAKI_DISCOVERY_PROTOCOL_VERSION_PS4;
	struct { int kind; uint16_t port; char *version; } probes[2];
	int probe_count = 0;
	if(ctx.kinds & CS_KIND_PS5)
	{
		probes[probe_count].kind = CS_KIND_PS5;
		probes[probe_count].port = CHIAKI_DISCOVERY_PORT_PS5;
		probes[probe_count++].version = version_ps5;
	}
	if(ctx.kinds & CS_KIND_PS4)
	{
		probes[probe_count].kind = CS_KIND_PS4;
		probes[probe_count].port = CHIAKI_DISCOVERY_PORT_PS4;
		probes[probe_count++].version = version_ps4;
	}
	ChiakiDiscoveryPacket packet;
	memset(&packet, 0, sizeof(packet));
	packet.cmd = CHIAKI_DISCOVERY_CMD_SRCH;

	/* Yanıt kaçmasın diye arama süre dolana kadar tekrarlanır. Ağ taraması (8'den çok adres) yalnız iki tur gönderir ve
	 * paketler arasında 4 ms beklenir (en çok ~250 paket/sn; #1366: her turda yüzlerce paket ve ARP genel yayını birkaç
	 * milisaniyede gidiyor, zayıf modemlerde evin Wi-Fi'ı kopuyordu). Kural SweepPacing'de (C#, Kotlin, Swift) aynı. */
	uint64_t end = chiaki_time_now_monotonic_ms() + (uint64_t)(timeout_ms > 0 ? timeout_ms : 0);
	int sweep = address_count > CS_SWEEP_MIN_TARGETS;
	int round = 0;
	do
	{
		if(!sweep || round < CS_SWEEP_ROUNDS)
		{
			for(int i = 0; i < address_count; i++)
			{
				if(sweep && chiaki_time_now_monotonic_ms() >= end)
					break;
				for(int p = 0; p < probe_count; p++)
				{
					packet.protocol_version = probes[p].version;
					addresses[i].sin_port = htons(probes[p].port);
					chiaki_discovery_send(&discovery, &packet, (struct sockaddr *)&addresses[i], sizeof(struct sockaddr_in));
				}
				if(sweep)
					cs_sleep_ms(CS_SWEEP_PACE_MS);
			}
		}
		round++;
		cs_sleep_ms(500);
	} while(chiaki_time_now_monotonic_ms() < end);

	chiaki_discovery_thread_stop(&thread);
	chiaki_discovery_fini(&discovery);
	int result = addresses ? 0 : -1;
	free(addresses);
	return result;
}

CS_API int cs_wake(const char *host, uint64_t credential)
{
	return cs_wake_kind(host, credential, 1);
}

CS_API int cs_wake_kind(const char *host, uint64_t credential, int ps5)
{
	if(!host)
		return 1;
	ChiakiLog log;
	chiaki_log_init(&log, CHIAKI_LOG_ERROR, cs_log_forward, NULL);
	ChiakiErrorCode err = chiaki_discovery_wakeup(&log, NULL, host, credential, ps5 != 0);
	return err == CHIAKI_ERR_SUCCESS ? 0 : (int)err;
}

/* --- Kayıt --- */

static const char cs_reason_prefix[] = "Reported Application Reason: 0x";

/* "Reported Application Reason: 0x80108b02 (...)" satırından nedeni okur; yoksa false. */
static bool cs_reason_from_log(const char *line, uint32_t *reason)
{
	const char *found = line ? strstr(line, cs_reason_prefix) : NULL;
	if(!found)
		return false;
	const char *digits = found + sizeof(cs_reason_prefix) - 1;
	char *end = NULL;
	unsigned long value = strtoul(digits, &end, 16);
	if(end == digits)
		return false;
	*reason = (uint32_t)value;
	return true;
}

typedef struct {
	ChiakiMutex mutex;
	ChiakiCond cond;
	bool done;
	ChiakiRegistEventType type;
	bool has_host;
	ChiakiRegisteredHost host;
	uint32_t reason;
	cs_log_cb log;
	void *user;
} cs_regist_ctx;

static void cs_regist_log(ChiakiLogLevel level, const char *message, void *user)
{
	cs_regist_ctx *ctx = user;
	/* PS5'in red nedeni olaya değil yalnız günlüğe yazılır; olaydan önce aynı iş parçacığında gelir. */
	uint32_t reason;
	if(cs_reason_from_log(message, &reason))
	{
		chiaki_mutex_lock(&ctx->mutex);
		ctx->reason = reason;
		chiaki_mutex_unlock(&ctx->mutex);
	}
	if(ctx->log && message)
		ctx->log(cs_level(level), message, ctx->user);
}

static void cs_regist_event(ChiakiRegistEvent *event, void *user)
{
	cs_regist_ctx *ctx = user;
	chiaki_mutex_lock(&ctx->mutex);
	if(!ctx->done)
	{
		ctx->type = event ? event->type : CHIAKI_REGIST_EVENT_TYPE_FINISHED_FAILED;
		if(event && event->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS && event->registered_host)
		{
			ctx->host = *event->registered_host;
			ctx->has_host = true;
		}
		ctx->done = true;
	}
	chiaki_mutex_unlock(&ctx->mutex);
	chiaki_cond_signal(&ctx->cond);
}

static bool cs_regist_done(void *user)
{
	return ((cs_regist_ctx *)user)->done;
}

CS_API int cs_register(const char *host, const uint8_t account_id[8], uint32_t pin,
		cs_registered_console *out, uint32_t *reason, cs_log_cb log, void *user)
{
	return cs_register_target(host, account_id, pin, CHIAKI_TARGET_PS5_1, out, reason, log, user);
}

CS_API int cs_register_target(const char *host, const uint8_t account_id[8], uint32_t pin, int target,
		cs_registered_console *out, uint32_t *reason, cs_log_cb log, void *user)
{
	return cs_register_search(host, account_id, pin, target, 0, out, reason, log, user);
}

CS_API int cs_register_search(const char *host, const uint8_t account_id[8], uint32_t pin, int target, int broadcast,
		cs_registered_console *out, uint32_t *reason, cs_log_cb log, void *user)
{
	if(reason)
		*reason = 0;
	if(!host || !account_id || !out)
		return -1;

	cs_regist_ctx *ctx = calloc(1, sizeof(cs_regist_ctx));
	if(!ctx)
		return -1;
	ctx->log = log;
	ctx->user = user;
	if(chiaki_mutex_init(&ctx->mutex, false) != CHIAKI_ERR_SUCCESS)
	{
		free(ctx);
		return -1;
	}
	if(chiaki_cond_init(&ctx->cond) != CHIAKI_ERR_SUCCESS)
	{
		chiaki_mutex_fini(&ctx->mutex);
		free(ctx);
		return -1;
	}

	ChiakiLog regist_log;
	chiaki_log_init(&regist_log, CS_LOG_MASK, cs_regist_log, ctx);

	ChiakiRegistInfo info;
	memset(&info, 0, sizeof(info));
	info.target = (ChiakiTarget)target;
	info.host = host;
	/* chiaki-ng arayüzündeki gibi: yayın açıkken arama bağlanmamış soketten gider ve yanıt hangi adresten gelirse
	 * gelsin alınır (adres 255.255.255.255 ise ağın tamamına sorulur); kayıt isteği yanıt veren adrese gider. */
	info.broadcast = broadcast != 0;
	info.psn_online_id = NULL;
	memcpy(info.psn_account_id, account_id, CHIAKI_PSN_ACCOUNT_ID_SIZE);
	info.pin = pin;
	info.console_pin = 0;
	info.holepunch_info = NULL;
	info.rudp = NULL;

	ChiakiRegist regist;
	int result;
	ChiakiErrorCode err = chiaki_regist_start(&regist, &regist_log, &info, cs_regist_event, ctx);
	if(err != CHIAKI_ERR_SUCCESS)
	{
		cs_logf(log, user, 0, "Regist start failed: %s", chiaki_error_string(err));
		result = -1;
	}
	else
	{
		chiaki_mutex_lock(&ctx->mutex);
		/* libchiaki'nin kendi zaman aşımları var; yine de yanıt gelmezse 30 sn sonra iptal edilir. */
		err = chiaki_cond_timedwait_pred(&ctx->cond, &ctx->mutex, 30000, cs_regist_done, ctx);
		if(err == CHIAKI_ERR_TIMEOUT)
		{
			chiaki_mutex_unlock(&ctx->mutex);
			chiaki_regist_stop(&regist);
			chiaki_mutex_lock(&ctx->mutex);
			chiaki_cond_wait_pred(&ctx->cond, &ctx->mutex, cs_regist_done, ctx);
		}
		chiaki_mutex_unlock(&ctx->mutex);
		/* Kayıt iş parçacığı geri çağrıdan sonra kapanır; bırakmadan önce beklenir. */
		chiaki_regist_fini(&regist);

		if(ctx->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_SUCCESS && ctx->has_host)
		{
			memset(out, 0, sizeof(*out));
			memcpy(out->nickname, ctx->host.server_nickname, sizeof(out->nickname));
			out->nickname[sizeof(out->nickname) - 1] = '\0';
			memcpy(out->regist_key, ctx->host.rp_regist_key, sizeof(out->regist_key));
			memcpy(out->morning, ctx->host.rp_key, sizeof(out->morning));
			memcpy(out->server_mac, ctx->host.server_mac, sizeof(out->server_mac));
			result = 0;
		}
		else if(ctx->type == CHIAKI_REGIST_EVENT_TYPE_FINISHED_CANCELED)
			result = 2;
		else
		{
			if(reason)
				*reason = ctx->reason;
			result = 1;
		}
	}

	chiaki_cond_fini(&ctx->cond);
	chiaki_mutex_fini(&ctx->mutex);
	free(ctx);
	return result;
}

/* --- Kare sınırlayıcı --- */

/* Saniyede en fazla belirli sayıda karenin geçmesine izin verir (Mac'teki FrameThrottle). */
typedef struct {
	uint64_t min_interval_us;
	uint64_t last_us;
	bool has_last;
} cs_throttle;

static void cs_throttle_init(cs_throttle *throttle, int max_fps)
{
	throttle->min_interval_us = max_fps > 0 ? 1000000ULL / (uint64_t)max_fps : 0;
	throttle->last_us = 0;
	throttle->has_last = false;
}

static bool cs_throttle_should_pass(cs_throttle *throttle, uint64_t now_us)
{
	if(throttle->has_last && now_us - throttle->last_us < throttle->min_interval_us)
		return false;
	throttle->last_us = now_us;
	throttle->has_last = true;
	return true;
}

/* --- H.264 çözücü --- */

typedef struct {
	AVCodecContext *codec;
	AVPacket *packet;
	AVFrame *frame;
	struct SwsContext *sws;
	uint8_t *bgra;
	int width, height, stride;
	int source_format;
	int source_colorspace;
	int source_range;
	/* Fork: ekran kartında çözme (D3D11VA). Kare ekran kartından NV12 olarak alınıp BGRA'ya çevrilir. */
	AVBufferRef *hw_device;
	AVFrame *sw_frame;
} cs_decoder;

/* Fork: çözücü ekran kartı biçimini (D3D11) sunuyorsa onu seçer; yoksa yazılım biçimi. */
static enum AVPixelFormat cs_get_format(AVCodecContext *codec, const enum AVPixelFormat *formats)
{
	for(const enum AVPixelFormat *format = formats; *format != AV_PIX_FMT_NONE; format++)
		if(*format == AV_PIX_FMT_D3D11)
			return *format;
	return avcodec_default_get_format(codec, formats);
}

/* Fork: yüksek kalitenin bit hızı: COUCHSUBS_PS5_BITRATE_KBPS ile 15000-100000 arası (yoksa CS_HIGH_BITRATE_KBPS).
   Bilgisayar ve PS5 kabloluyken 40 Mbps'ten yüksek denenebilir (HEVC'de ağaç, çimen ve hızlı sahnede daha az bloklanma). */
static unsigned cs_high_bitrate_kbps(void)
{
	const char *text = getenv("COUCHSUBS_PS5_BITRATE_KBPS");
	long value = text ? strtol(text, NULL, 10) : 0;
	if(value < 15000 || value > 100000)
		return CS_HIGH_BITRATE_KBPS;
	return (unsigned)value;
}

/* Fork: ekran kartında çözme yalnız COUCHSUBS_HARDWARE_DECODE=1 ile. Ölçüm (RTX 3080 Ti, 1080p HEVC 40 Mbps, kare
   başına çözme + BGRA): işlemci 3,3 ms, ekran kartı 7,8 ms. Kareyi ekran kartından belleğe almak (altyazı okuma ve
   yayın penceresi için gerekli) kazancı yiyor; yazılım çözücü bu bilgisayarda daha hızlı. */
static bool cs_hardware_decode_wanted(void)
{
	const char *on = getenv("COUCHSUBS_HARDWARE_DECODE");
	return on && on[0] == '1';
}

static int cs_decoder_init_with(cs_decoder *decoder, bool hevc, bool hardware)
{
	memset(decoder, 0, sizeof(*decoder));
	decoder->source_format = -1;
	const AVCodec *codec = avcodec_find_decoder(hevc ? AV_CODEC_ID_HEVC : AV_CODEC_ID_H264);
	if(!codec)
		return -1;
	decoder->codec = avcodec_alloc_context3(codec);
	decoder->packet = av_packet_alloc();
	decoder->frame = av_frame_alloc();
	if(!decoder->codec || !decoder->packet || !decoder->frame)
		goto fail;
	/* Kare iş parçacıkları gecikme ekler; dilim iş parçacıkları eklemez. */
	decoder->codec->flags |= AV_CODEC_FLAG_LOW_DELAY;
	decoder->codec->thread_type = FF_THREAD_SLICE;
	decoder->codec->thread_count = 0;
	/* Fork: ekran kartında çözme (NVIDIA'da NVDEC birimi): işlemcide HEVC çözmekten hızlı, işlemciyi boşaltır.
	   Aygıt açılamazsa yazılımla çözülür. */
	if(hardware && av_hwdevice_ctx_create(&decoder->hw_device, AV_HWDEVICE_TYPE_D3D11VA, NULL, NULL, 0) == 0)
	{
		decoder->codec->hw_device_ctx = av_buffer_ref(decoder->hw_device);
		decoder->codec->get_format = cs_get_format;
		decoder->sw_frame = av_frame_alloc();
	}
	if(avcodec_open2(decoder->codec, codec, NULL) < 0)
		goto fail;
	return 0;
fail:
	avcodec_free_context(&decoder->codec);
	av_packet_free(&decoder->packet);
	av_frame_free(&decoder->frame);
	av_frame_free(&decoder->sw_frame);
	av_buffer_unref(&decoder->hw_device);
	return -1;
}

static int cs_decoder_init(cs_decoder *decoder, bool hevc)
{
	return cs_decoder_init_with(decoder, hevc, false);
}

/* Fork: ekran kartında çözme ile açar; açılamazsa yazılımla. */
static int cs_decoder_init_hardware(cs_decoder *decoder, bool hevc)
{
	if(cs_hardware_decode_wanted() && cs_decoder_init_with(decoder, hevc, true) == 0)
		return 0;
	return cs_decoder_init_with(decoder, hevc, false);
}

/* Fork: çözücü ekran kartında mı çözüyor. */
static bool cs_decoder_is_hardware(const cs_decoder *decoder)
{
	return decoder->hw_device != NULL;
}

static void cs_decoder_fini(cs_decoder *decoder)
{
	avcodec_free_context(&decoder->codec);
	av_packet_free(&decoder->packet);
	av_frame_free(&decoder->frame);
	av_frame_free(&decoder->sw_frame);
	av_buffer_unref(&decoder->hw_device);
	sws_freeContext(decoder->sws);
	decoder->sws = NULL;
	av_freep(&decoder->bgra);
}

/* Son çözülen kareyi BGRA'ya çevirir. */
static bool cs_decoder_convert(cs_decoder *decoder, AVFrame *frame)
{
	/* Fork: ekran kartında çözülen kare (D3D11 dokusu) önce belleğe NV12 olarak alınır. */
	if(frame->format == AV_PIX_FMT_D3D11)
	{
		if(!decoder->sw_frame)
			return false;
		av_frame_unref(decoder->sw_frame);
		if(av_hwframe_transfer_data(decoder->sw_frame, frame, 0) < 0)
			return false;
		decoder->sw_frame->colorspace = frame->colorspace;
		decoder->sw_frame->color_range = frame->color_range;
		decoder->sw_frame->width = frame->width;
		decoder->sw_frame->height = frame->height;
		frame = decoder->sw_frame;
	}
	int width = frame->width, height = frame->height;
	if(width <= 0 || height <= 0)
		return false;
	if(width != decoder->width || height != decoder->height || !decoder->bgra)
	{
		av_freep(&decoder->bgra);
		decoder->stride = FFALIGN(width * 4, 64);
		decoder->bgra = av_malloc((size_t)decoder->stride * (size_t)height);
		if(!decoder->bgra)
			return false;
		decoder->width = width;
		decoder->height = height;
	}
	bool changed = frame->format != decoder->source_format || frame->colorspace != decoder->source_colorspace
		|| frame->color_range != decoder->source_range;
	/* Fork: renk (4:2:0 chroma) en yakın komşuyla değil, çift doğrusal ve tam çözünürlükte büyütülür; SWS_POINT renkli
	   kenarlarda ve yazılarda basamak bırakıp görüntüyü yumuşak gösteriyordu. */
	decoder->sws = sws_getCachedContext(decoder->sws, width, height, frame->format, width, height, AV_PIX_FMT_BGRA,
			SWS_BILINEAR | SWS_FULL_CHR_H_INT, NULL, NULL, NULL);
	if(!decoder->sws)
		return false;
	if(changed)
	{
		/* PS5 akışı BT.709; renk alanı belirtilmemişse HD için 709 varsayılır (swscale'in varsayılanı 601). */
		int space = frame->colorspace == AVCOL_SPC_BT470BG || frame->colorspace == AVCOL_SPC_SMPTE170M
			? SWS_CS_ITU601 : SWS_CS_ITU709;
		int full = frame->color_range == AVCOL_RANGE_JPEG || frame->format == AV_PIX_FMT_YUVJ420P;
		sws_setColorspaceDetails(decoder->sws, sws_getCoefficients(space), full, sws_getCoefficients(SWS_CS_ITU709), 1,
				0, 1 << 16, 1 << 16);
		decoder->source_format = frame->format;
		decoder->source_colorspace = frame->colorspace;
		decoder->source_range = frame->color_range;
	}
	uint8_t *dst[4] = { decoder->bgra, NULL, NULL, NULL };
	int dst_stride[4] = { decoder->stride, 0, 0, 0 };
	return sws_scale(decoder->sws, (const uint8_t *const *)frame->data, frame->linesize, 0, height, dst, dst_stride) == height;
}

/* Bir Annex-B örneğini çözer. Her örnek çözülmelidir (sonraki kareler öncekilere dayanır).
 * Dönüş: <0 çözücü hatası, 0 kare yok, 1 kare var (decoder->frame). */
static int cs_decoder_decode(cs_decoder *decoder, const uint8_t *data, size_t size)
{
	if(!data || !size)
		return 0;
	decoder->packet->data = (uint8_t *)data;
	decoder->packet->size = (int)size;
	int r = avcodec_send_packet(decoder->codec, decoder->packet);
	av_packet_unref(decoder->packet);
	if(r == AVERROR(EAGAIN))
	{
		/* Çözücü dolu: bekleyen kareler alınıp yeniden gönderilir. */
		while(avcodec_receive_frame(decoder->codec, decoder->frame) == 0)
			av_frame_unref(decoder->frame);
		decoder->packet->data = (uint8_t *)data;
		decoder->packet->size = (int)size;
		r = avcodec_send_packet(decoder->codec, decoder->packet);
		av_packet_unref(decoder->packet);
	}
	if(r < 0)
		return -1;
	int got = 0;
	AVFrame *next = av_frame_alloc();
	if(!next)
		return -1;
	/* Birden çok kare çıkarsa yalnız sonuncusu tutulur. */
	while(avcodec_receive_frame(decoder->codec, next) == 0)
	{
		av_frame_unref(decoder->frame);
		av_frame_move_ref(decoder->frame, next);
		got = 1;
	}
	av_frame_free(&next);
	return got;
}

/* --- Görüntü akışı --- */

struct cs_session {
	ChiakiSession session;
	ChiakiLog log;
	cs_log_target log_target;
	cs_frame_cb frame;
	cs_event_cb event;
	void *user;
	cs_decoder decoder;
	cs_throttle throttle;
	bool decoder_ready;
	/* Fork: BGRA'ya çevirme ve kareyi uygulamaya verme ayrı iş parçacığında (cs_convert_run). Akış iş parçacığı (libchiaki
	 * Takion) yalnız çözer ve son kareyi buraya bırakır: 60 kare/sn yüksek kalitede çevirme + kopyalama kare süresini
	 * (16,6 ms) aşınca Takion paketleri okuyamıyor, alma tamponu taşıyor, FEC tutmuyor ve PS5 sürekli anahtar kare
	 * gönderiyordu (görüntü takılıp donuyordu, 2026-11-28 günlüğü). Dönüştürücü yetişemezse eski kare atlanır, en yenisi
	 * gösterilir; akış hiç bekletilmez. */
	ChiakiThread convert_thread;
	ChiakiMutex convert_lock;
	ChiakiCond convert_cond;
	AVFrame *convert_pending;
	bool convert_has;
	bool convert_stop;
	bool convert_started;
	unsigned convert_skipped;
	/* Oyun sesi (cs_session_start_ex, audio != NULL): libchiaki Opus verir, burada PCM'e çözülür. Başlık ve kareler
	 * aynı ses iş parçacığında gelir; çözücü yalnız orada ve durdurma sonrasında (join'den sonra) kullanılır. */
	cs_audio_cb audio;
	OpusDecoder *opus;
	int audio_channels;
	int audio_rate;
	int16_t *pcm;
};

/* Opus'un tek pakette verebileceği en uzun ses: 120 ms (48 kHz'de 5760 örnek). */
#define CS_OPUS_MAX_FRAMES 5760

static int cs_quit_reason(ChiakiQuitReason reason)
{
	switch(reason)
	{
		case CHIAKI_QUIT_REASON_STOPPED:
			return CS_QUIT_STOPPED;
		case CHIAKI_QUIT_REASON_SESSION_REQUEST_RP_IN_USE:
			return CS_QUIT_IN_USE;
		case CHIAKI_QUIT_REASON_SESSION_REQUEST_CONNECTION_REFUSED:
		case CHIAKI_QUIT_REASON_CTRL_CONNECTION_REFUSED:
			return CS_QUIT_REFUSED;
		case CHIAKI_QUIT_REASON_PSN_REGIST_FAILED:
			return CS_QUIT_PSN_REGIST_FAILED;
		/* PS5 Takion "disconnect" iletisi gönderdi: ağ kopması değil, PS5 akışı kendisi kapattı (Mac'teki .consoleClosed). */
		case CHIAKI_QUIT_REASON_STREAM_CONNECTION_REMOTE_DISCONNECTED:
		case CHIAKI_QUIT_REASON_STREAM_CONNECTION_REMOTE_SHUTDOWN:
			return CS_QUIT_CONSOLE_CLOSED;
		case CHIAKI_QUIT_REASON_CTRL_CONNECT_FAILED:
		case CHIAKI_QUIT_REASON_STREAM_CONNECTION_UNKNOWN:
			return CS_QUIT_NETWORK;
		case CHIAKI_QUIT_REASON_SESSION_REQUEST_RP_CRASH:
			return CS_QUIT_RP_CRASHED;
		default:
			return CS_QUIT_OTHER;
	}
}

/* libchiaki'nin oturum iş parçacığında çağrılır. */
static void cs_session_event(ChiakiEvent *event, void *user)
{
	cs_session *session = user;
	if(!event || !session->event)
		return;
	switch(event->type)
	{
		case CHIAKI_EVENT_CONNECTED:
			session->event(CS_EVENT_CONNECTED, 0, NULL, session->user);
			break;
		case CHIAKI_EVENT_LOGIN_PIN_REQUEST:
			session->event(CS_EVENT_LOGIN_PIN, event->login_pin_request.pin_incorrect ? 1 : 0, NULL, session->user);
			break;
		case CHIAKI_EVENT_QUIT:
		{
			int reason = cs_quit_reason(event->quit.reason);
			/* Diğer nedenlerde açıklama libchiaki'nin neden adıdır (Mac'teki .other(String) gibi). */
			const char *text = reason == CS_QUIT_OTHER ? chiaki_quit_reason_string(event->quit.reason) : event->quit.reason_str;
			session->event(CS_EVENT_QUIT, reason, text, session->user);
			break;
		}
		default:
			break;
	}
}

/* Bir H.264 karesinin en büyük kabul edilen boyu; 1080p anahtar kare birkaç MB'ı geçmez (Mac/iPhone'da
 * StreamSession.maxSampleBytes, Android'de video-decoder.c ile aynı). */
#define CS_MAX_SAMPLE_BYTES ((size_t)64 << 20)

/* libchiaki'den gelen kare boyu makul mü: boş ya da akla yatmayacak kadar büyük (int'e sığmayan) kare çözücüye verilmez
 * (packet->size int'tir; Mac/iPhone'da aynı koruma, GitHub #855). */
static bool cs_sample_size_plausible(size_t size)
{
	return size > 0 && size <= CS_MAX_SAMPLE_BYTES;
}

/* Akış iş parçacığında çağrılır. Her örnek çözülür, görüntü en çok max_fps kez üretilir. */
static bool cs_session_video_sample(uint8_t *buf, size_t buf_size, int32_t frames_lost, bool frame_recovered, void *user)
{
	(void)frames_lost;
	(void)frame_recovered;
	cs_session *session = user;
	if(!buf || !cs_sample_size_plausible(buf_size))
	{
		/* false: libchiaki karenin işlenmediğini bilir, yeni anahtar kare ister. */
		CHIAKI_LOGW(&session->log, "PS5 video: implausible sample size (%u MB), dropped", (unsigned)(buf_size >> 20));
		return false;
	}
	if(!session->decoder_ready)
		return true;
	int got = cs_decoder_decode(&session->decoder, buf, buf_size);
	if(got < 0)
		return false; /* libchiaki bozuk kare bildirip yeni anahtar kare ister */
	if(got == 0 || !session->frame)
		return true;
	if(!cs_throttle_should_pass(&session->throttle, chiaki_time_now_monotonic_us()))
		return true;
	cs_decoder *decoder = &session->decoder;
	if(!session->convert_started)
	{
		/* Dönüştürme iş parçacığı açılamadıysa eskisi gibi burada çevrilir. */
		if(cs_decoder_convert(decoder, decoder->frame))
			session->frame(decoder->bgra, decoder->width, decoder->height, decoder->stride, session->user);
		av_frame_unref(decoder->frame);
		return true;
	}
	chiaki_mutex_lock(&session->convert_lock);
	if(session->convert_has)
	{
		/* Dönüştürücü önceki kareyi henüz almadı: o atlanır, en yenisi gösterilir. */
		av_frame_unref(session->convert_pending);
		session->convert_skipped++;
	}
	av_frame_move_ref(session->convert_pending, decoder->frame);
	session->convert_has = true;
	chiaki_cond_signal(&session->convert_cond);
	chiaki_mutex_unlock(&session->convert_lock);
	return true;
}

/* Fork: dönüştürme iş parçacığı: posta kutusundaki son kareyi BGRA'ya çevirir ve uygulamaya verir. Çevirme
 * tamponları (sws, bgra, sw_frame) yalnız burada kullanılır; çözücünün kendisi akış iş parçacığındadır. */
static void *cs_convert_run(void *user)
{
	cs_session *session = user;
	AVFrame *work = av_frame_alloc();
	if(!work)
		return NULL;
	uint64_t last_note = chiaki_time_now_monotonic_ms();
	for(;;)
	{
		chiaki_mutex_lock(&session->convert_lock);
		while(!session->convert_has && !session->convert_stop)
			chiaki_cond_wait(&session->convert_cond, &session->convert_lock);
		if(session->convert_stop)
		{
			chiaki_mutex_unlock(&session->convert_lock);
			break;
		}
		av_frame_move_ref(work, session->convert_pending);
		session->convert_has = false;
		unsigned skipped = session->convert_skipped;
		chiaki_mutex_unlock(&session->convert_lock);

		cs_decoder *decoder = &session->decoder;
		if(cs_decoder_convert(decoder, work) && session->frame)
			session->frame(decoder->bgra, decoder->width, decoder->height, decoder->stride, session->user);
		av_frame_unref(work);

		/* Atlanan kareler dakikada bir günlükte (bilgisayar yetişemiyor mu). */
		uint64_t now = chiaki_time_now_monotonic_ms();
		if(now - last_note >= 60000)
		{
			if(skipped)
				CHIAKI_LOGI(&session->log, "Görüntü çevirme: son dakikada %u kare atlandı (çevirme yetişemedi)", skipped);
			chiaki_mutex_lock(&session->convert_lock);
			session->convert_skipped = 0;
			chiaki_mutex_unlock(&session->convert_lock);
			last_note = now;
		}
	}
	av_frame_free(&work);
	return NULL;
}

/* Fork: dönüştürme iş parçacığını başlatır; açılamazsa çevirme akış iş parçacığında kalır. */
static void cs_convert_start(cs_session *session)
{
	session->convert_pending = av_frame_alloc();
	if(!session->convert_pending)
		return;
	if(chiaki_mutex_init(&session->convert_lock, false) != CHIAKI_ERR_SUCCESS)
		return;
	if(chiaki_cond_init(&session->convert_cond) != CHIAKI_ERR_SUCCESS)
	{
		chiaki_mutex_fini(&session->convert_lock);
		return;
	}
	if(chiaki_thread_create(&session->convert_thread, cs_convert_run, session) != CHIAKI_ERR_SUCCESS)
	{
		chiaki_cond_fini(&session->convert_cond);
		chiaki_mutex_fini(&session->convert_lock);
		return;
	}
	session->convert_started = true;
}

/* Fork: akış durduktan sonra (join) çağrılır: iş parçacığı bekletilir, bekleyen kare bırakılır. */
static void cs_convert_stop(cs_session *session)
{
	if(session->convert_started)
	{
		chiaki_mutex_lock(&session->convert_lock);
		session->convert_stop = true;
		chiaki_cond_signal(&session->convert_cond);
		chiaki_mutex_unlock(&session->convert_lock);
		chiaki_thread_join(&session->convert_thread, NULL);
		chiaki_cond_fini(&session->convert_cond);
		chiaki_mutex_fini(&session->convert_lock);
		session->convert_started = false;
	}
	av_frame_free(&session->convert_pending);
}

/* PS5 "bu görüntü yayınlanamaz" (korumalı içerik) ya da "yeniden yayınlanabilir" dediğinde libchiaki'nin ctrl iş parçacığı bu
 * geri çağrıyı koşulsuz çağırır (ctrl.c: displaya/displayb iletileri ve ctrl yanıtı). Atanmazsa NULL işlev çağrılır ve
 * uygulama SIGSEGV ile kapanır. Altyazı için yapılacak bir şey yok: yalnız günlüğe yazılır, akış sürer. */
static void cs_session_cant_display(void *user, bool cant_display)
{
	cs_session *session = user;
	CHIAKI_LOGI(&session->log, "PS5 stream %s", cant_display ? "can't display (protected content)" : "can display again");
}

static void cs_audio_close(cs_session *session)
{
	if(session->opus)
		opus_decoder_destroy(session->opus);
	session->opus = NULL;
	free(session->pcm);
	session->pcm = NULL;
}

/* Ses iş parçacığında: PS5 ses biçimini bildirdi (PS5'te 2 kanal, 48 kHz). Yeniden bağlanmada tekrar gelebilir. */
static void cs_audio_header(ChiakiAudioHeader *header, void *user)
{
	cs_session *session = user;
	cs_audio_close(session);
	if(!header || header->channels < 1 || header->channels > 2 || !header->rate)
		return;
	int err = OPUS_OK;
	session->opus = opus_decoder_create((opus_int32)header->rate, header->channels, &err);
	if(err != OPUS_OK || !session->opus)
	{
		CHIAKI_LOGE(&session->log, "Opus decoder could not be created: %d", err);
		session->opus = NULL;
		return;
	}
	session->pcm = malloc(sizeof(int16_t) * CS_OPUS_MAX_FRAMES * header->channels);
	if(!session->pcm)
	{
		cs_audio_close(session);
		return;
	}
	session->audio_channels = header->channels;
	session->audio_rate = (int)header->rate;
	CHIAKI_LOGI(&session->log, "Game audio on: %d ch, %d Hz", session->audio_channels, session->audio_rate);
}

/* Ses iş parçacığında: bir Opus paketi. Bozuk paket atlanır, akış sürer. */
static void cs_audio_frame(uint8_t *buf, size_t buf_size, void *user)
{
	cs_session *session = user;
	if(!session->opus || !session->audio || !buf || !buf_size)
		return;
	int frames = opus_decode(session->opus, buf, (opus_int32)buf_size, session->pcm, CS_OPUS_MAX_FRAMES, 0);
	if(frames > 0)
		session->audio(session->pcm, frames, session->audio_channels, session->audio_rate, session->user);
}

CS_API cs_session *cs_session_start(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
		const uint8_t account_id[8], int max_fps,
		cs_frame_cb frame, cs_event_cb event, cs_log_cb log, void *user)
{
	return cs_session_start_ex(host, regist_key, morning, account_id, max_fps, 1080, frame, event, log, user);
}

/* Ana proje (upstream) imzası: yalnız çözünürlük (1080 ya da bağlantı sık kopunca 720). */
CS_API cs_session *cs_session_start_ex(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
		const uint8_t account_id[8], int max_fps, int video_height,
		cs_frame_cb frame, cs_event_cb event, cs_log_cb log, void *user)
{
	return cs_session_start_ex3(host, regist_key, morning, account_id, max_fps, 30, video_height, CS_QUALITY_STANDARD, 1,
			frame, NULL, event, log, user);
}

CS_API cs_session *cs_session_start_console(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
		const uint8_t account_id[8], int max_fps, int video_height, int ps5,
		cs_frame_cb frame, cs_event_cb event, cs_log_cb log, void *user)
{
	return cs_session_start_ex3(host, regist_key, morning, account_id, max_fps, 30, video_height, CS_QUALITY_STANDARD, ps5,
			frame, NULL, event, log, user);
}

CS_API cs_session *cs_session_start_ex2(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
		const uint8_t account_id[8], int max_fps, int video_fps, int video_height, int quality,
		cs_frame_cb frame, cs_audio_cb audio, cs_event_cb event, cs_log_cb log, void *user)
{
	return cs_session_start_ex3(host, regist_key, morning, account_id, max_fps, video_fps, video_height, quality, 1,
			frame, audio, event, log, user);
}

CS_API cs_session *cs_session_start_ex3(const char *host, const uint8_t regist_key[0x10], const uint8_t morning[0x10],
		const uint8_t account_id[8], int max_fps, int video_fps, int video_height, int quality, int ps5,
		cs_frame_cb frame, cs_audio_cb audio, cs_event_cb event, cs_log_cb log, void *user)
{
	if(!host || !regist_key || !morning || !account_id)
		return NULL;

	cs_session *session = calloc(1, sizeof(cs_session));
	if(!session)
		return NULL;
	session->audio = audio;
	session->frame = frame;
	session->event = event;
	session->user = user;
	session->log_target.cb = log;
	session->log_target.user = user;
	chiaki_log_init(&session->log, CS_LOG_MASK, cs_log_forward, &session->log_target);
	cs_throttle_init(&session->throttle, max_fps);

	/* Yüksek kalite: HEVC (aynı bit hızında H.264'ten belirgin temiz) ve daha yüksek bit hızı. Çözücü bu DLL'de
	 * yoksa H.264'e dönülür. */
	bool hevc = quality == CS_QUALITY_HIGH && ps5;
	if(hevc && cs_decoder_init_hardware(&session->decoder, true) != 0)
	{
		cs_logf(log, user, 1, "%s", "HEVC decoder not available, using H.264");
		hevc = false;
	}
	if(!hevc && cs_decoder_init_hardware(&session->decoder, false) != 0)
	{
		cs_logf(log, user, 0, "%s", "H.264 decoder could not be opened");
		free(session);
		return NULL;
	}
	/* Fork: hangi çözücü kullanılıyor (günlükte). */
	cs_logf(log, user, 2, "%s", cs_decoder_is_hardware(&session->decoder) ? "Çözücü: ekran kartı (D3D11VA)" : "Çözücü: işlemci (yazılım)");
	session->decoder_ready = true;
	cs_convert_start(session);

	ChiakiConnectInfo info;
	memset(&info, 0, sizeof(info));
	/* PS4'te libchiaki oturum sürümünü PS4'le kendisi uzlaşır ve sunucu türünü (0 PS4, 1 PS4 Pro) öğrenir: düz PS4
	 * 1080p veremez, istek 720p'ye iner (video_profile_auto_downgrade); PS4 Pro 1080p verir. Görüntü hep H.264. */
	info.ps5 = ps5 != 0;
	info.host = host; /* libchiaki adresi oturum açılırken kopyalar */
	memcpy(info.regist_key, regist_key, sizeof(info.regist_key));
	memcpy(info.morning, morning, sizeof(info.morning));
	bool low = video_height == 720;
	chiaki_connect_video_profile_preset(&info.video_profile,
			low ? CHIAKI_VIDEO_RESOLUTION_PRESET_720p : CHIAKI_VIDEO_RESOLUTION_PRESET_1080p,
			video_fps == 60 ? CHIAKI_VIDEO_FPS_PRESET_60 : CHIAKI_VIDEO_FPS_PRESET_30);
	info.video_profile.codec = hevc ? CHIAKI_CODEC_H265 : CHIAKI_CODEC_H264;
	/* Bağlantı sık kopup 720p'ye düşüldüyse yüksek bit hızı istenmez (bant genişliği yetmiyor). */
	if(quality == CS_QUALITY_HIGH && !low)
		info.video_profile.bitrate = cs_high_bitrate_kbps();
	if(log)
	{
		char line[96];
		snprintf(line, sizeof(line), "Video: %dp/%d %s %u kbps", low ? 720 : 1080, video_fps == 60 ? 60 : 30,
				hevc ? "HEVC" : "H.264", (unsigned)info.video_profile.bitrate);
		log(2, line, user);
	}
	info.video_profile_auto_downgrade = true;
	info.enable_keyboard = false;
	info.enable_dualsense = false;
	info.audio_video_disabled = audio ? CHIAKI_NONE_DISABLED : CHIAKI_AUDIO_DISABLED;
	info.auto_regist = false;
	info.holepunch_session = NULL;
	info.rudp_sock = NULL;
	memcpy(info.psn_account_id, account_id, CHIAKI_PSN_ACCOUNT_ID_SIZE);
	info.packet_loss_max = 0.05;
	info.enable_idr_on_fec_failure = true;

	ChiakiErrorCode err = chiaki_session_init(&session->session, &info, &session->log);
	if(err != CHIAKI_ERR_SUCCESS)
	{
		cs_logf(log, user, 0, "Session init failed: %s", chiaki_error_string(err));
		cs_convert_stop(session);
		cs_decoder_fini(&session->decoder);
		free(session);
		return NULL;
	}
	chiaki_session_set_event_cb(&session->session, cs_session_event, session);
	chiaki_session_set_video_sample_cb(&session->session, cs_session_video_sample, session);
	if(audio)
	{
		ChiakiAudioSink audio_sink = { .user = session, .header_cb = cs_audio_header, .frame_cb = cs_audio_frame };
		chiaki_session_set_audio_sink(&session->session, &audio_sink);
	}
	ChiakiCtrlDisplaySink display_sink = { .user = session, .cantdisplay_cb = cs_session_cant_display };
	chiaki_session_ctrl_set_display_sink(&session->session, &display_sink);

	err = chiaki_session_start(&session->session);
	if(err != CHIAKI_ERR_SUCCESS)
	{
		/* Başlamamış oturumun beklenecek iş parçacığı yok; yalnız bellek bırakılır. */
		cs_logf(log, user, 0, "Session start failed: %s", chiaki_error_string(err));
		chiaki_session_fini(&session->session);
		cs_convert_stop(session);
		cs_decoder_fini(&session->decoder);
		free(session);
		return NULL;
	}
	return session;
}

CS_API int cs_session_nudge(cs_session *session, int left_x)
{
	if(!session)
		return CHIAKI_ERR_INVALID_DATA;
	ChiakiControllerState state;
	chiaki_controller_state_set_idle(&state);
	state.left_x = (int16_t)(left_x < -32768 ? -32768 : left_x > 32767 ? 32767 : left_x);
	return chiaki_session_set_controller_state(&session->session, &state);
}

CS_API int cs_session_set_login_pin(cs_session *session, const uint8_t *pin, size_t pin_size)
{
	if(!session || !pin || !pin_size)
		return CHIAKI_ERR_INVALID_DATA;
	return chiaki_session_set_login_pin(&session->session, pin, pin_size);
}

CS_API void cs_session_stop(cs_session *session)
{
	if(!session)
		return;
	/* Durdurma, iş parçacıkları beklenene (join) kadar sürer; sonrasında hiçbir geri çağrı gelmez
	 * ve bellek güvenle bırakılabilir. Aynı oturum için yalnız bir kez çağrılmalı. */
	chiaki_session_stop(&session->session);
	chiaki_session_join(&session->session);
	chiaki_session_fini(&session->session);
	/* Akış durdu: artık kare gelmez; dönüştürücü son karesini bitirip kapanır, sonra çözücü bırakılır. */
	cs_convert_stop(session);
	cs_decoder_fini(&session->decoder);
	cs_audio_close(session);
	free(session);
}
