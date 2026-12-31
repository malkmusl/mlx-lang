// The Mlx port's media engine: see MediaPlayerPrivateMlx.h.
#include "config.h"
#include "MediaPlayerPrivateMlx.h"

#if ENABLE(VIDEO)

#include "ContentType.h"
#include "DestinationColorSpace.h"
#include "GraphicsContext.h"
#include "MediaPlayer.h"
#include "MediaSampleMlx.h"
#include "MediaSessionMlx.h"
#include "NativeImage.h"
#include "NetworkLoadMetrics.h"
#include "PlatformMediaCapabilitiesDecodingInfo.h"
#include "PlatformMediaEngineConfigurationFactory.h"
#include "PlatformMediaResourceLoader.h"
#include "ResourceError.h"
#include "ResourceRequest.h"
#include "ResourceResponse.h"
#include "SharedBuffer.h"
#include "port/MlxWebPort.h"
#include <array>
#include <mutex>
#include <wtf/FastMalloc.h>
#include <wtf/MainThread.h>
#include <wtf/TZoneMallocInlines.h>
#include <wtf/text/StringToIntegerConversion.h>
#include <skia/core/SkColorSpace.h>
#include <skia/core/SkData.h>
#include <skia/core/SkImage.h>

#if ENABLE(MEDIA_SOURCE)
#include "MediaSourcePrivateClient.h"
#include "MediaSourcePrivateMlx.h"
#include "SourceBufferPrivateMlx.h"
#endif

#if USE(COORDINATED_GRAPHICS)
#include "CoordinatedPlatformLayerBufferNativeImage.h"
#include "CoordinatedPlatformLayerBufferProxy.h"
#endif

namespace WebCore {

WTF_MAKE_TZONE_ALLOCATED_IMPL(MediaPlayerPrivateMlx);

// The latency asked of MLX Audio: what its server holds of the sound.
static constexpr uint32_t audioLatencyMilliseconds = 100;
// The first sound waits this long for the server to answer, then the
// clock goes by the time until it does.
static constexpr Seconds audioOpenWait { 1_s };
// A server that takes nothing for this long stands still: the clock goes
// by the time, and it is asked again later.
static constexpr Seconds audioStandstill { 2_s };
// The samples of a media source's track that wait in the player (more
// come when a third of them are played).
static constexpr size_t queueLimit = 90;

// MLX_TRACE_MEDIA in the environment: what the players do, on standard
// error ("media: ..."): loads, tracks, states, play and pause, seeks,
// the decoder, the frames shown and dropped and what they cost, the end.
static bool mediaTrace()
{
    static const bool on = getenv("MLX_TRACE_MEDIA");
    return on;
}

// (The line and its end in one write: other threads write there too.)
#define MEDIA_TRACE(FORMAT, ...) do { if (mediaTrace()) fprintf(stderr, "media: " FORMAT "\n" __VA_OPT__(,) __VA_ARGS__); } while (0)

// ---- The factory ----

class MediaPlayerFactoryMlx final : public MediaPlayerFactory {
private:
    MediaPlayerEnums::MediaEngineIdentifier identifier() const final { return MediaPlayerEnums::MediaEngineIdentifier::GStreamer; }

    Ref<MediaPlayerPrivateInterface> createMediaEnginePlayer(MediaPlayer& player) const final
    {
        return adoptRef(*new MediaPlayerPrivateMlx(&player));
    }

    void getSupportedTypes(HashSet<String>& types) const final
    {
        types.add("video/mp4"_s);
        types.add("audio/mp4"_s);
        types.add("audio/aac"_s);
        types.add("audio/x-m4a"_s);
        types.add("video/x-m4v"_s);
    }

    MediaPlayer::SupportsType supportsTypeAndCodecs(const MediaEngineSupportParameters& parameters) const final
    {
        if (parameters.platformType == PlatformMediaDecodingType::MediaStream)
            return MediaPlayer::SupportsType::IsNotSupported;
        auto container = parameters.type.containerType();
        if (container.isEmpty() || !MediaPlayerPrivateMlx::supportsContainer(container))
            return MediaPlayer::SupportsType::IsNotSupported;
        auto codecs = parameters.type.codecs();
        if (codecs.isEmpty())
            return MediaPlayer::SupportsType::MayBeSupported;
        for (auto& codec : codecs) {
            if (!MediaPlayerPrivateMlx::supportsCodec(codec))
                return MediaPlayer::SupportsType::IsNotSupported;
        }
        return MediaPlayer::SupportsType::IsSupported;
    }
};

void MediaPlayerPrivateMlx::registerMediaEngine(MediaEngineRegistrar registrar)
{
    registrar(makeUnique<MediaPlayerFactoryMlx>());
}

bool MediaPlayerPrivateMlx::supportsContainer(const String& containerType)
{
    auto type = containerType.convertToASCIILowercase();
    return type == "video/mp4"_s || type == "audio/mp4"_s || type == "audio/aac"_s || type == "audio/x-m4a"_s || type == "video/x-m4v"_s;
}

static bool supportsCodecLowercase(const String& lower)
{
    // AVC with 8 bits and 4:2:0: "avc1.PPCCLL", the profile in hexadecimal
    // (Baseline, Main, Extended, High), or without it.
    if (lower.startsWith("avc1"_s) || lower.startsWith("avc3"_s)) {
        if (lower.length() < 7 || lower[4] != '.')
            return true;
        auto profile = parseInteger<unsigned>(StringView { lower }.substring(5, 2), 16);
        return profile && (*profile == 66 || *profile == 77 || *profile == 88 || *profile == 100);
    }
    // HEVC: the device's video decoder when it takes it, else the CPU's
    // (Main, Main 10 and Main Still Picture: "hvc1.1.6.L93.B0").
    if (lower.startsWith("hvc1"_s) || lower.startsWith("hev1"_s)) {
        if (lower.length() >= 6 && lower[4] == '.') {
            size_t at = lower[5] >= 'a' && lower[5] <= 'c' ? 6 : 5;
            if (lower.length() <= at || lower[at] < '1' || lower[at] > '3' || (lower.length() > at + 1 && lower[at + 1] != '.'))
                return false;
        }
        return mlxweb_video_supports_h265();
    }
    // AAC-LC, and HE-AAC played as its LC core.
    if (lower == "mp4a.40.2"_s || lower == "mp4a.40.02"_s || lower == "mp4a.40.5"_s || lower == "mp4a.40.05"_s || lower == "mp4a.40.29"_s || lower == "mp4a.40"_s || lower == "mp4a"_s)
        return true;
    return false;
}

bool MediaPlayerPrivateMlx::supportsCodec(const String& codec)
{
    auto lower = codec.convertToASCIILowercase().trim(isASCIIWhitespace<char16_t>);
    bool supported = supportsCodecLowercase(lower);
    MEDIA_TRACE("codec %s: %s", lower.utf8().data(), supported ? "supported" : "not supported");
    return supported;
}

// navigator.mediaCapabilities.decodingInfo(): the containers and codecs
// above. (Without a factory WebCore answers "not supported" for
// everything, and a player that asks this way finds no video it may
// load.) Smooth is what one of today's processors decodes alone when no
// device does, H.264 up to 1080p at 60 pictures a second.
static PlatformMediaCapabilitiesInfo decodingCapabilities(const PlatformMediaDecodingConfiguration& configuration)
{
    auto supports = [](const String& contentType, bool isVideo) {
        ContentType type { contentType };
        auto codecs = type.codecs();
        if (codecs.size() != 1 || !MediaPlayerPrivateMlx::supportsContainer(type.containerType()) || !MediaPlayerPrivateMlx::supportsCodec(codecs[0]))
            return false;
        return isVideo != codecs[0].startsWithIgnoringASCIICase("mp4a"_s);
    };
    PlatformMediaCapabilitiesInfo info;
    if (configuration.type == PlatformMediaDecodingType::MediaStream || (!configuration.video && !configuration.audio))
        return info;
    if (configuration.audio && !supports(configuration.audio->contentType, false))
        return info;
    if (!configuration.video)
        return { true, true, true };
    auto& video = *configuration.video;
    if (!supports(video.contentType, true) || video.alphaChannel.value_or(false) || video.hdrMetadataType)
        return info;
    double rate = static_cast<double>(video.width) * video.height * video.framerate;
    info.supported = true;
    info.smooth = rate <= 1920.0 * 1088 * 60;
    info.powerEfficient = rate <= 1280.0 * 720 * 30;
    return info;
}

void MediaPlayerPrivateMlx::registerMediaCapabilities()
{
    static std::once_flag once;
    std::call_once(once, [] {
        PlatformMediaEngineConfigurationFactory::installFactory({ [](PlatformMediaDecodingConfiguration&& configuration, PlatformMediaEngineConfigurationFactory::DecodingConfigurationCallback&& callback) {
            auto info = decodingCapabilities(configuration);
            if (configuration.video)
                MEDIA_TRACE("capabilities of %s %ux%u, %.0f a second: %s%s", configuration.video->contentType.utf8().data(), configuration.video->width, configuration.video->height, configuration.video->framerate, info.supported ? "supported" : "not supported", info.smooth ? ", smooth" : "");
            callback({ info, WTF::move(configuration) });
        }, nullptr });
    });
}

// ---- The loader's client ----

class MlxMediaResourceClient final : public PlatformMediaResourceClient {
public:
    static Ref<MlxMediaResourceClient> create(MediaPlayerPrivateMlx& player) { return adoptRef(*new MlxMediaResourceClient(player)); }

private:
    explicit MlxMediaResourceClient(MediaPlayerPrivateMlx& player)
        : m_player(player)
    {
    }

    void dataReceived(PlatformMediaResource&, const SharedBuffer& buffer) final
    {
        if (RefPtr player = m_player.get())
            player->didReceiveData(buffer.span());
    }
    void loadFailed(PlatformMediaResource&, const ResourceError&) final
    {
        if (RefPtr player = m_player.get())
            player->didFailLoading();
    }
    void accessControlCheckFailed(PlatformMediaResource&, const ResourceError&) final
    {
        if (RefPtr player = m_player.get())
            player->didFailLoading();
    }
    void loadFinished(PlatformMediaResource&, const NetworkLoadMetrics&) final
    {
        if (RefPtr player = m_player.get())
            player->didFinishLoading();
    }

    WeakPtr<MediaPlayerPrivateMlx> m_player;
};

// ---- The player ----

// The first picture of a video, and the first one after a seek, is
// waited for this long before the sound goes ahead alone.
static constexpr Seconds firstFrameWait { 2_s };
// A picture is shown when its time is this near.
static const MediaTime& frameSlack()
{
    static const MediaTime slack(1, 240);
    return slack;
}
// Decoding that cannot keep up works ahead of the clock by what makes its
// pictures come out in time, by no more than this (seconds).
static constexpr double longestLead = 0.5;
// Pictures that came out late are counted up to so many, and from so many
// on those no other picture needs are not decoded (from one on they are
// decoded without their loop filter).
static constexpr double mostLate = 4;
static constexpr double lateToLeaveOut = 2;

// How long a decoder is kept that decodes nothing (its player does not
// play, or nobody sees it), and what all the players that do not play may
// hold of decoded pictures meanwhile.
static constexpr Seconds standingTime { 1.5_s };
static constexpr size_t standingBytes = 64 * 1024 * 1024;
// A video that a canvas took a picture of is decoded for so long after.
static constexpr Seconds paintedTime { 2_s };
// paint() waits this long for a picture that is on its way.
static constexpr Seconds paintWait { 250_ms };
// A video that is seen again decodes what it left out for so long without
// showing anything; then what comes is shown, late as it is.
static constexpr Seconds catchUpTime { 1_s };
// The samples kept from a key picture on.
static constexpr size_t keptSamples = 4000;

// The memory of the pictures shown, used again from picture to picture:
// a 1080p one is 8 MB, which a mapping of its own would have to be
// faulted in for each time. One is kept for the next picture: with the
// one on the screen no more than two are in use.
class FrameMemory final : public ThreadSafeRefCounted<FrameMemory> {
public:
    static Ref<FrameMemory> create(size_t size) { return adoptRef(*new FrameMemory(size)); }
    ~FrameMemory()
    {
        for (auto* bytes : m_free)
            fastFree(bytes);
    }

    size_t size() const { return m_size; }

    // Memory of the size, and the data that gives it back when the last
    // picture over it goes.
    sk_sp<SkData> take(void*& bytes)
    {
        bytes = nullptr;
        {
            Locker locker { m_lock };
            if (!m_free.isEmpty())
                bytes = m_free.takeLast();
        }
        if (!bytes)
            bytes = fastMalloc(m_size);
        ref();
        return SkData::MakeWithProc(bytes, m_size, [](const void* pixels, void* memory) {
            auto& owner = *static_cast<FrameMemory*>(memory);
            owner.give(const_cast<void*>(pixels));
            owner.deref();
        }, this);
    }

    // No other picture comes: the last one, which a player that ended or
    // stands keeps on show, holds its own memory and not another's too.
    void close()
    {
        Vector<void*> free;
        {
            Locker locker { m_lock };
            m_closed = true;
            free = std::exchange(m_free, { });
        }
        for (auto* bytes : free)
            fastFree(bytes);
    }

private:
    explicit FrameMemory(size_t size)
        : m_size(size)
    {
    }

    void give(void* bytes)
    {
        {
            Locker locker { m_lock };
            if (!m_closed && m_free.isEmpty()) {
                m_free.append(bytes);
                return;
            }
        }
        fastFree(bytes);
    }

    const size_t m_size;
    Lock m_lock;
    Vector<void*> m_free WTF_GUARDED_BY_LOCK(m_lock);
    bool m_closed WTF_GUARDED_BY_LOCK(m_lock) { false };
};

// A decoded picture: the sample's time, and whether it is to be seen (a
// sample before the seek's target is decoded for those after it only).
struct MediaPlayerPrivateMlx::Frame {
    MediaTime time { MediaTime::zeroTime() };
    MediaTime duration { MediaTime::zeroTime() };
    bool display { false };

    MediaTime end() const { return time + duration; }
};

// A stream on MLX Audio being opened, by a thread of its own: the bus and
// the server take what time they need to answer (one that stands still
// never does; whether the app may play may be asked of the user), and
// neither the player's end nor its pictures wait for them. A stream that
// comes when nobody wants it any more is closed.
class MediaPlayerPrivateMlx::AudioOpening final : public ThreadSafeRefCounted<AudioOpening> {
public:
    static Ref<AudioOpening> start(uint32_t rate, uint32_t channels)
    {
        Ref opening = adoptRef(*new AudioOpening(rate, channels));
        Thread::create("MlxAudioOpen"_s, [opening] {
            opening->finish(mlxweb_audio_open(opening->rate, opening->channels, audioLatencyMilliseconds));
        })->detach();
        return opening;
    }
    ~AudioOpening()
    {
        if (m_output)
            mlxweb_audio_close(m_output);
    }

    // Whether the server answered, waited for up to `timeout`.
    bool isDone(Seconds timeout)
    {
        Locker locker { m_lock };
        if (!m_done && timeout > 0_s)
            m_condition.waitFor(m_lock, timeout);
        return m_done;
    }
    // The stream, the caller's from here on; 0 when there is none.
    size_t take()
    {
        Locker locker { m_lock };
        return std::exchange(m_output, 0);
    }

    const uint32_t rate;
    const uint32_t channels;

private:
    AudioOpening(uint32_t rate, uint32_t channels)
        : rate(rate)
        , channels(channels)
    {
    }

    void finish(size_t output)
    {
        Locker locker { m_lock };
        m_output = output;
        m_done = true;
        m_condition.notifyAll();
    }

    Lock m_lock;
    Condition m_condition;
    size_t m_output { 0 };
    bool m_done { false };
};

// The sound's thread's own: its decoder, its stream on MLX Audio.
struct MediaPlayerPrivateMlx::AudioDecoding {
    RefPtr<MediaTrackConfigurationMlx> configuration;
    unsigned generation { 0 };
    size_t decoder { 0 };
    uint32_t rate { 44100 };
    uint32_t channels { 2 };
    Vector<float> pcm;
    Vector<float> paced;

    size_t output { 0 };
    uint32_t outputRate { 0 };
    uint32_t outputChannels { 0 };
    uint32_t outputVolume { 65536 };
    RefPtr<AudioOpening> opening;
    // The next opening is waited for (audioOpenWait): nothing was played.
    bool waitForOpening { true };
    MonotonicTime nextOpen;
    // When the server will have played all it was given.
    MonotonicTime playedOut;
    // The next sound starts the clock anew: it comes after a large hole.
    // (So do the first one and the first after a seek, m_audio.end being
    // invalid then.)
    bool restart { false };
};

// The picture's thread's own: the stream's reader (its picture order),
// the decoder (the GPU's or the CPU's, opened at the first picture; 0
// when none decodes), the picture in each slot of the decoded picture
// buffer.
struct MediaPlayerPrivateMlx::VideoDecoding {
    RefPtr<MediaTrackConfigurationMlx> configuration;
    unsigned generation { 0 };
    size_t stream { 0 };
    size_t decoder { 0 };
    uint32_t kind { 0 };
    bool decoderTried { false };
    bool unsupported { false };
    // The GPU's decoder gave no picture back; it was left for the CPU's.
    bool failed { false };
    bool leftGPU { false };
    // Its share of the decoders' threads is the larger one.
    bool first { false };
    std::array<Frame, 64> slots;
    // The samples since the last key picture (none when they were too
    // many: lostSync): what the decoder begins with that comes in place
    // of another, the CPU's for a GPU's that fails, and a new one when
    // the video is seen again.
    Vector<Ref<MediaSampleMlx>> sinceSync;
    bool lostSync { false };
    // Nobody sees the video, since when: nothing is decoded.
    bool asleep { false };
    MonotonicTime asleepSince;
    unsigned unseen { 0 };
    // Seen again, since when: pictures of times gone by are not shown.
    bool catchingUp { false };
    MonotonicTime wokenAt;
    // The last picture given out but not shown, for being before the
    // seek's target.
    std::optional<uint32_t> skippedSlot;
    // How far ahead of the clock (seconds) a picture has to be decoded to
    // come out in time: the decoder gives them in their order, some
    // pictures after each was decoded.
    double lead { 0 };
    // How many of the last pictures came out after their time (one that
    // came in time takes an eighth off, one left out for it a whole):
    // what is left out goes by it, long before a sample is behind the
    // clock itself.
    double late { 0 };
    // When a video far behind may look for a key picture ahead again.
    MonotonicTime nextLookAhead;
    MediaTime lastShownTime { MediaTime::invalidTime() };
    MonotonicTime lastShown;
    IntSize shownSize;
    RefPtr<FrameMemory> memory;
    // For the trace: pictures decoded and read, and the time they took;
    // of those left out for time's sake, how many were not decoded, and
    // how many were decoded without their loop filter.
    unsigned undecoded { 0 };
    unsigned unfiltered { 0 };
    unsigned decodes { 0 };
    unsigned reads { 0 };
    Seconds decodeTime;
    Seconds readTime;
    unsigned broken { 0 };
    unsigned traced { 0 };
};

std::atomic<unsigned> MediaPlayerPrivateMlx::s_players;

MediaPlayerPrivateMlx::MediaPlayerPrivateMlx(MediaPlayer* player)
    : m_player(player)
    , m_logger(Logger::create(this))
{
    m_weakThis = WeakPtr { *this };
    ++s_players;
#if USE(COORDINATED_GRAPHICS)
    m_layerProxy = CoordinatedPlatformLayerBufferProxy::create();
#endif
}

MediaPlayerPrivateMlx::~MediaPlayerPrivateMlx()
{
    cancelLoad();
    --s_players;
}

void MediaPlayerPrivateMlx::load(const String& urlString)
{
    load(URL { urlString }, { });
}

void MediaPlayerPrivateMlx::load(const URL& url, const LoadOptions&)
{
    MEDIA_TRACE("load %s", url.string().utf8().data());
    cancelLoad();
    m_networkState = MediaPlayer::NetworkState::Loading;
    m_readyState = MediaPlayer::ReadyState::HaveNothing;
    if (RefPtr player = m_player.get()) {
        player->networkStateChanged();
        player->readyStateChanged();
    }
    if (RefPtr player = m_player.get())
        m_loader = player->mediaResourceLoader();
    if (!m_loader) {
        setNetworkState(MediaPlayer::NetworkState::NetworkError);
        return;
    }
    m_resourceClient = MlxMediaResourceClient::create(*this);
    ResourceRequest request { URL { url } };
    // (No option to keep the bytes, as in GStreamer's source: WebCore's
    // memory cache would hold a second copy of the file, and a second
    // player of the URL would be answered out of it while it still asks,
    // before it is the resource's client: the answer was lost, and the
    // element held the page's load event till it was found stalled, 3 s.)
    m_resource = m_loader->requestResource(WTF::move(request), 0);
    if (!m_resource) {
        setNetworkState(MediaPlayer::NetworkState::NetworkError);
        return;
    }
    m_resource->setClient(m_resourceClient.copyRef());
}

void MediaPlayerPrivateMlx::cancelLoad()
{
    idlePlayers().removeFirst(this);
    stopThreads();
    if (m_resource) {
        m_resource->setClient(nullptr);
        m_resource->shutdown();
        m_resource = nullptr;
    }
    m_resourceClient = nullptr;
    m_loader = nullptr;
    m_fileBytes = { };
    m_fileParsed = false;
#if ENABLE(MEDIA_SOURCE)
    if (m_mediaSource) {
        m_mediaSource->setPlayer(nullptr);
        m_mediaSource = nullptr;
    }
#endif
    {
        Locker locker { m_lock };
#if ENABLE(MEDIA_SOURCE)
        m_queues.clear();
#endif
        if (m_demuxer) {
            mlxweb_media_demuxer_destroy(m_demuxer);
            m_demuxer = 0;
        }
        restart(m_audio, false);
        restart(m_video, false);
        m_audio.track = std::nullopt;
        m_video.track = std::nullopt;
        m_playing = false;
        m_clockRunning = false;
        m_clockBase = MediaTime::zeroTime();
        m_soughtTime = MediaTime::invalidTime();
        m_displayFrom = MediaTime::zeroTime();
        m_showFrame = true;
        m_waitingForTarget = false;
    }
    ++m_seeks;
    {
        Locker locker { m_frameLock };
        m_lastFrame = nullptr;
    }
    m_ended = false;
}

bool MediaPlayerPrivateMlx::hasVideo() const
{
    Locker locker { m_lock };
    return m_video.track.has_value();
}

bool MediaPlayerPrivateMlx::hasAudio() const
{
    Locker locker { m_lock };
    return m_audio.track.has_value();
}

bool MediaPlayerPrivateMlx::paused() const
{
    Locker locker { m_lock };
    return !m_playing;
}

double MediaPlayerPrivateMlx::rate() const
{
    Locker locker { m_lock };
    return m_rate;
}

// ---- A media source ----

#if ENABLE(MEDIA_SOURCE)
void MediaPlayerPrivateMlx::load(const URL&, const LoadOptions&, MediaSourcePrivateClient& client)
{
    MEDIA_TRACE("load a media source");
    cancelLoad();
    m_networkState = MediaPlayer::NetworkState::Loading;
    m_readyState = MediaPlayer::ReadyState::HaveNothing;
    if (RefPtr player = m_player.get()) {
        player->networkStateChanged();
        player->readyStateChanged();
    }
    m_mediaSource = MediaSourcePrivateMlx::create(client, *this);
    client.setPrivateAndOpen(*m_mediaSource);
}

void MediaPlayerPrivateMlx::readyStateFromMediaSourceChanged()
{
    if (!m_mediaSource)
        return;
    auto state = m_mediaSource->mediaPlayerReadyState();
    if (state >= MediaPlayer::ReadyState::HaveMetadata && m_networkState == MediaPlayer::NetworkState::Loading)
        setNetworkState(MediaPlayer::NetworkState::Loaded);
    setReadyState(state);
}

void MediaPlayerPrivateMlx::characteristicsFromMediaSourceChanged()
{
    if (RefPtr player = m_player.get())
        player->characteristicChanged();
}

// The page called endOfStream(). (A track's end comes from its source
// buffer when its last sample is enqueued: setTrackEnded.)
void MediaPlayerPrivateMlx::mediaSourceHasRetrievedAllData()
{
    MEDIA_TRACE("the media source has all its data");
}

void MediaPlayerPrivateMlx::notifyActiveSourceBuffersChanged()
{
    if (RefPtr player = m_player.get())
        player->activeSourceBuffersChanged();
}

void MediaPlayerPrivateMlx::enqueueSample(Ref<MediaSampleMlx>&& sample, TrackID trackID)
{
    Locker locker { m_lock };
    auto& queue = m_queues.ensure(trackID, [] { return Queue { }; }).iterator->value;
    queue.samples.append(WTF::move(sample));
    queue.ended = false;
    auto& stream = m_video.track && m_video.track->id == trackID ? m_video : m_audio;
    if (stream.track && stream.track->id == trackID)
        stream.ended = false;
    if (queue.samples.size() == 1)
        m_condition.notifyAll();
}

// The samples enqueued before are to be played no more: others for the
// same time follow (a part of the buffer was replaced or removed), or a
// seek's.
void MediaPlayerPrivateMlx::flushTrack(TrackID trackID)
{
    Locker locker { m_lock };
    auto it = m_queues.find(trackID);
    if (it != m_queues.end()) {
        it->value.samples.clear();
        it->value.ended = false;
    }
    if (m_audio.track && m_audio.track->id == trackID)
        restart(m_audio, true);
    if (m_video.track && m_video.track->id == trackID)
        restart(m_video, true);
}

bool MediaPlayerPrivateMlx::isReadyForMoreSamples(TrackID trackID)
{
    Locker locker { m_lock };
    auto it = m_queues.find(trackID);
    return it == m_queues.end() || it->value.samples.size() < queueLimit;
}

void MediaPlayerPrivateMlx::setTrackEnded(TrackID trackID)
{
    Locker locker { m_lock };
    m_queues.ensure(trackID, [] { return Queue { }; }).iterator->value.ended = true;
    m_condition.notifyAll();
}

void MediaPlayerPrivateMlx::notifyWhenReadyForMoreSamples(TrackID trackID, SourceBufferPrivateMlx& buffer)
{
    Locker locker { m_lock };
    m_queues.ensure(trackID, [] { return Queue { }; }).iterator->value.waiting = buffer;
}

void MediaPlayerPrivateMlx::mediaSourceDurationChanged()
{
    if (RefPtr player = m_player.get())
        player->durationChanged();
}

const Logger& MediaPlayerPrivateMlx::logger() const
{
    return m_logger;
}

void MediaPlayerPrivateMlx::addSourceTrack(TrackID id, bool isVideo, Ref<MediaTrackConfigurationMlx>&& configuration)
{
    MEDIA_TRACE("source track %llu: %s, %dx%d", static_cast<unsigned long long>(id), isVideo ? (configuration->codec == MLXWEB_MEDIA_H265 ? "H.265 video" : "H.264 video") : "AAC audio", static_cast<int>(configuration->size.width()), static_cast<int>(configuration->size.height()));
    auto size = configuration->size;
    {
        Locker locker { m_lock };
        auto& stream = isVideo ? m_video : m_audio;
        if (stream.track)
            return;
        Track track;
        track.id = id;
        track.configuration = WTF::move(configuration);
        stream.track = WTF::move(track);
        restart(stream, false);
        m_condition.notifyAll();
    }
    if (isVideo) {
        m_naturalSize = size;
        if (RefPtr player = m_player.get())
            player->sizeChanged();
    }
    if (RefPtr player = m_player.get())
        player->characteristicChanged();
    startThreads();
}

void MediaPlayerPrivateMlx::removeSourceTrack(TrackID id)
{
    {
        Locker locker { m_lock };
        m_queues.remove(id);
        for (auto* stream : { &m_audio, &m_video }) {
            if (!stream->track || stream->track->id != id)
                continue;
            MEDIA_TRACE("source track %llu removed", static_cast<unsigned long long>(id));
            // (The clock goes on from where it is, without the sound.)
            auto time = clockTime();
            bool running = m_clockRunning;
            stream->track = std::nullopt;
            restart(*stream, false);
            if (running)
                startClock(time, MonotonicTime::now());
        }
        m_condition.notifyAll();
    }
    if (RefPtr player = m_player.get())
        player->characteristicChanged();
}

void MediaPlayerPrivateMlx::mediaSourceBufferedChanged()
{
    if (!m_mediaSource)
        return;
    m_buffered = m_mediaSource->buffered();
    m_loadingProgressed = true;
}
#endif

// ---- A file ----

void MediaPlayerPrivateMlx::didReceiveData(std::span<const uint8_t> bytes)
{
    m_fileBytes.append(bytes);
    m_loadingProgressed = true;
}

void MediaPlayerPrivateMlx::didFailLoading()
{
    MEDIA_TRACE("loading failed");
    setNetworkState(MediaPlayer::NetworkState::NetworkError);
}

void MediaPlayerPrivateMlx::didFinishLoading()
{
    if (m_fileParsed)
        return;
    m_fileParsed = true;
    fileLoaded();
}

// The tracks played (the first H.264 or H.265 video and the first AAC
// audio track), the natural size and the duration.
void MediaPlayerPrivateMlx::fileLoaded()
{
    std::optional<Track> audio;
    std::optional<Track> video;
    {
        Locker locker { m_lock };
        if (!m_demuxer)
            m_demuxer = mlxweb_media_demuxer_create();
        size_t used = 0;
        auto status = mlxweb_media_demuxer_parse(m_demuxer, m_fileBytes.span().data(), m_fileBytes.size(), &used);
        size_t count = status == MLXWEB_MEDIA_OK ? mlxweb_media_track_count(m_demuxer) : 0;
        if (!count)
            MEDIA_TRACE("file of %zu bytes not demuxed (status %d)", m_fileBytes.size(), static_cast<int>(status));
        MediaTime duration = MediaTime::zeroTime();
        MediaTime end = MediaTime::zeroTime();
        for (size_t index = 0; index < count; ++index) {
            Track track;
            track.index = index;
            track.id = index + 1;
            track.timescale = mlxweb_media_track_timescale(m_demuxer, index);
            track.editMediaTime = mlxweb_media_track_edit_media_time(m_demuxer, index);
            if (!track.timescale)
                continue;
            MediaTime trackDuration(static_cast<int64_t>(mlxweb_media_track_duration(m_demuxer, index)), track.timescale);
            if (trackDuration > duration)
                duration = trackDuration;
            track.configuration = mediaTrackConfiguration(m_demuxer, index);
            if (!track.configuration)
                continue;
            auto& chosen = track.configuration->codec == MLXWEB_MEDIA_AAC ? audio : video;
            if (!chosen)
                chosen = WTF::move(track);
        }
        // A fragmented file that does not say how long it is: to the end of
        // its last sample.
        mlxweb_media_sample sample;
        for (size_t index = 0; duration == MediaTime::zeroTime() && mlxweb_media_sample_at(m_demuxer, index, &sample); ++index) {
            for (auto* track : { &audio, &video }) {
                if (*track && (*track)->index == sample.track)
                    end = std::max(end, MediaTime(sample.pts - static_cast<int64_t>((*track)->editMediaTime) + static_cast<int64_t>(sample.duration), (*track)->timescale));
            }
        }
        if (duration == MediaTime::zeroTime())
            duration = end;
        if (duration > MediaTime::zeroTime())
            m_duration = duration;
        m_audio.track = audio;
        m_video.track = video;
    }
    if (!audio && !video) {
        setNetworkState(MediaPlayer::NetworkState::FormatError);
        return;
    }
    if (video)
        m_naturalSize = video->configuration->size;
    MEDIA_TRACE("file of %zu bytes: %s%s, %dx%d, %.3f s", m_fileBytes.size(), video ? (video->configuration->codec == MLXWEB_MEDIA_H265 ? "H.265 video " : "H.264 video ") : "", audio ? "AAC audio" : "", static_cast<int>(m_naturalSize.width()), static_cast<int>(m_naturalSize.height()), m_duration.isValid() ? m_duration.toDouble() : 0.0);
    m_buffered = PlatformTimeRanges(MediaTime::zeroTime(), m_duration.isValid() ? m_duration : MediaTime::zeroTime());
    m_loadingProgressed = true;
    setNetworkState(MediaPlayer::NetworkState::Loaded);
    if (RefPtr player = m_player.get()) {
        player->durationChanged();
        player->sizeChanged();
        player->characteristicChanged();
    }
    setReadyState(MediaPlayer::ReadyState::HaveEnoughData);
    startThreads();
}

RefPtr<MediaTrackConfigurationMlx> mediaTrackConfiguration(size_t demuxer, size_t index)
{
    auto kind = mlxweb_media_track_kind(demuxer, index);
    auto codec = mlxweb_media_track_codec(demuxer, index);
    bool isVideo = kind == MLXWEB_MEDIA_VIDEO && (codec == MLXWEB_MEDIA_H264 || codec == MLXWEB_MEDIA_H265);
    if (!isVideo && !(kind == MLXWEB_MEDIA_AUDIO && codec == MLXWEB_MEDIA_AAC))
        return nullptr;
    Ref configuration = MediaTrackConfigurationMlx::create();
    configuration->codec = codec;
    if (!isVideo) {
        size_t length = 0;
        auto* bytes = mlxweb_media_track_config(demuxer, index, &length);
        configuration->audioConfig = Vector<uint8_t>(std::span<const uint8_t> { bytes, bytes ? length : 0 });
        return configuration;
    }
    if (auto length = mlxweb_media_track_nal_length_size(demuxer, index))
        configuration->nalLengthSize = length;
    configuration->size = FloatSize(mlxweb_media_track_width(demuxer, index), mlxweb_media_track_height(demuxer, index));
    for (size_t set = 0;; ++set) {
        size_t length = 0;
        auto* bytes = mlxweb_media_track_parameter_set(demuxer, index, set, &length);
        if (!bytes)
            break;
        configuration->parameterSets.append(Vector<uint8_t>(std::span<const uint8_t> { bytes, length }));
    }
    return configuration;
}

// ---- What the element asks ----

void MediaPlayerPrivateMlx::setNetworkState(MediaPlayer::NetworkState state)
{
    if (m_networkState == state)
        return;
    MEDIA_TRACE("network state %d", static_cast<int>(state));
    m_networkState = state;
    if (RefPtr player = m_player.get())
        player->networkStateChanged();
}

void MediaPlayerPrivateMlx::setReadyState(MediaPlayer::ReadyState state)
{
    if (m_readyState == state)
        return;
    MEDIA_TRACE("ready state %d", static_cast<int>(state));
    m_readyState = state;
    if (RefPtr player = m_player.get())
        player->readyStateChanged();
}

bool MediaPlayerPrivateMlx::didLoadingProgress() const
{
    bool progressed = m_loadingProgressed;
    m_loadingProgressed = false;
    return progressed;
}

MediaTime MediaPlayerPrivateMlx::duration() const
{
#if ENABLE(MEDIA_SOURCE)
    if (m_mediaSource)
        return m_mediaSource->duration();
#endif
    return m_duration.isValid() ? m_duration : MediaTime::zeroTime();
}

MediaTime MediaPlayerPrivateMlx::maxTimeSeekable() const
{
    auto total = duration();
    return total.isValid() && !total.isPositiveInfinite() ? total : MediaTime::zeroTime();
}

MediaTime MediaPlayerPrivateMlx::currentTime() const
{
    MediaTime time;
    {
        Locker locker { m_lock };
        time = clockTime();
        if (m_soughtTime.isValid() && m_rate > 0 && time < m_soughtTime)
            time = m_soughtTime;
    }
    auto total = duration();
    if (total.isValid() && !total.isPositiveInfinite() && time > total)
        return total;
    return time;
}

std::optional<VideoPlaybackQualityMetrics> MediaPlayerPrivateMlx::videoPlaybackQualityMetrics()
{
    VideoPlaybackQualityMetrics metrics;
    metrics.droppedVideoFrames = m_droppedFrames.load();
    metrics.corruptedVideoFrames = m_corruptedFrames.load();
    metrics.displayCompositedVideoFrames = m_shownFrames.load();
    metrics.totalVideoFrames = metrics.displayCompositedVideoFrames + metrics.droppedVideoFrames + metrics.corruptedVideoFrames;
    return metrics;
}

// For requestVideoFrameCallback: the picture shown since the last call.
std::optional<VideoFrameMetadata> MediaPlayerPrivateMlx::videoFrameMetadata()
{
    unsigned shown = m_shownFrames.load();
    if (shown == m_reportedFrames)
        return std::nullopt;
    m_reportedFrames = shown;
    VideoFrameMetadata metadata;
    metadata.presentationTime = MonotonicTime::now().secondsSinceEpoch().seconds();
    metadata.expectedDisplayTime = metadata.presentationTime;
    metadata.presentedFrames = shown;
    Locker locker { m_frameLock };
    if (m_lastFrame) {
        metadata.width = m_lastNaturalSize.width();
        metadata.height = m_lastNaturalSize.height();
        metadata.mediaTime = m_lastFrameTime.toDouble();
    }
    return metadata;
}

// ---- Who sees it ----

// (A video that is not in the page at all has no viewport it is near: its
// first picture is shown all the same, what a canvas takes of it later
// makes it seen.)
bool MediaPlayerPrivateMlx::isSeen() const
{
    if (m_apart.load() || MonotonicTime::now() - m_paintedAt.load() < paintedTime)
        return true;
    if (!m_pageVisible.load())
        return false;
    return m_gathering.load() || (m_nearViewport.load() && !m_boxEmpty.load() && !m_hidden.load());
}

// A thread that waits looks again.
void MediaPlayerPrivateMlx::sightChanged()
{
    {
        Locker locker { m_lock };
        m_condition.notifyAll();
    }
    if (m_parked && m_behindSight.load() && isSeen())
        showAgain();
}

void MediaPlayerPrivateMlx::setPageIsVisible(bool visible)
{
    if (m_pageVisible.exchange(visible) != visible)
        sightChanged();
}

void MediaPlayerPrivateMlx::setViewportVisibility(ViewportVisibility visibility)
{
    bool apart = visibility == ViewportVisibility::VisibleInFullscreen || visibility == ViewportVisibility::VisibleInPictureInPicture;
    bool changed = m_apart.exchange(apart) != apart;
    bool near = visibility != ViewportVisibility::NotVisible;
    changed |= m_nearViewport.exchange(near) != near;
    if (changed)
        sightChanged();
}

void MediaPlayerPrivateMlx::setPresentationSize(const IntSize& size)
{
    if (m_boxEmpty.exchange(size.isEmpty()) != size.isEmpty())
        sightChanged();
}

void MediaPlayerPrivateMlx::setGathering(bool gathering)
{
    if (m_gathering.exchange(gathering) != gathering)
        sightChanged();
}

bool MediaPlayerPrivateMlx::setSight(const Sight& sight)
{
    m_fillsWindow = sight.fillsWindow;
    m_drawnSize = static_cast<uint64_t>(std::max(0, sight.drawn.width())) << 32 | static_cast<uint32_t>(std::max(0, sight.drawn.height()));
    if (!sight.hidden) {
        m_hiddenSince = std::nullopt;
        if (m_hidden.exchange(false))
            sightChanged();
        return false;
    }
    if (m_hidden.load())
        return false;
    auto now = MonotonicTime::now();
    if (!m_hiddenSince)
        m_hiddenSince = now;
    if (now - *m_hiddenSince < hiddenWait())
        return true;
    m_hidden = true;
    sightChanged();
    return false;
}

bool MediaPlayerPrivateMlx::hasPicture() const
{
    Locker locker { m_frameLock };
    return m_lastFrame;
}

// The picture at the clock's time anew, for a player that stands and gave
// its decoder back: as a seek to where it is.
void MediaPlayerPrivateMlx::showAgain()
{
    unpark();
    {
        Locker locker { m_lock };
        if (m_playing || m_waitingForTarget)
            return;
        goTo(m_clockBase);
    }
#if ENABLE(MEDIA_SOURCE)
    if (m_mediaSource)
        m_mediaSource->reenqueueMediaForTime(currentTime());
#endif
    startThreads();
    becomeIdle();
}

void MediaPlayerPrivateMlx::play()
{
    idlePlayers().removeFirst(this);
    // What it had is gone: from the key picture before the time again, as
    // after a seek.
    bool again = m_parked;
    unpark();
    {
        Locker locker { m_lock };
        if (m_playing)
            return;
        if (again)
            goTo(m_clockBase);
        m_playing = true;
        m_resumed = true;
        // With sound its thread starts the clock, with a picture to be
        // shown first the picture's.
        if (!m_waitingForTarget && !audioLeads() && m_video.track && !m_showFrame)
            startClock(m_clockBase, MonotonicTime::now());
        MEDIA_TRACE("play at %.3f s (%s%s)", m_clockBase.toDouble(), m_audio.track ? "audio" : "", m_video.track ? (m_audio.track ? ", video" : "video") : "");
        m_condition.notifyAll();
    }
#if ENABLE(MEDIA_SOURCE)
    if (again && m_mediaSource)
        m_mediaSource->reenqueueMediaForTime(currentTime());
#endif
    startThreads();
    if (RefPtr player = m_player.get())
        player->playbackStateChanged();
    MediaSessionMlx::singleton().playbackChanged();
}

void MediaPlayerPrivateMlx::pause()
{
    {
        Locker locker { m_lock };
        if (!m_playing)
            return;
        stopClock();
        m_playing = false;
        MEDIA_TRACE("pause at %.3f s, %u frames shown, %u dropped", m_clockBase.toDouble(), m_shownFrames.load(), m_droppedFrames.load());
        m_condition.notifyAll();
    }
    becomeIdle();
    if (RefPtr player = m_player.get())
        player->playbackStateChanged();
    MediaSessionMlx::singleton().playbackChanged();
}

void MediaPlayerPrivateMlx::setRate(float rate)
{
    Locker locker { m_lock };
    if (rate < 0)
        rate = 0;
    if (m_rate == rate)
        return;
    MEDIA_TRACE("rate %.2f", rate);
    if (m_clockRunning)
        startClock(clockTime(), MonotonicTime::now());
    m_rate = rate;
    m_condition.notifyAll();
}

void MediaPlayerPrivateMlx::setVolume(float volume)
{
    m_volume = volume;
    m_streamVolume = static_cast<uint32_t>((m_muted ? 0 : m_volume) * 65536);
}

void MediaPlayerPrivateMlx::setMuted(bool muted)
{
    m_muted = muted;
    setVolume(m_volume);
}

Ref<MediaTimePromise> MediaPlayerPrivateMlx::seekToTarget(const SeekTarget& target)
{
    auto time = target.time;
    MEDIA_TRACE("seek to %.3f s", time.toDouble());
    m_ended = false;
    unsigned seek = ++m_seeks;
    bool wait = false;
#if ENABLE(MEDIA_SOURCE)
    wait = !!m_mediaSource;
#endif
    unpark();
    bool playing = false;
    {
        Locker locker { m_lock };
        goTo(time);
        m_soughtTime = time;
        m_waitingForTarget = wait;
        playing = m_playing;
    }
    startThreads();
    if (!playing)
        becomeIdle();
    MediaSessionMlx::singleton().playbackChanged(true);
#if ENABLE(MEDIA_SOURCE)
    if (m_mediaSource) {
        return m_mediaSource->waitForTarget(target)->whenSettled(RunLoop::mainSingleton(), [weakThis = WeakPtr { *this }, seek](auto&& result) -> Ref<MediaTimePromise> {
            if (!result)
                return MediaTimePromise::createAndReject(result.error());
            RefPtr protectedThis = weakThis.get();
            // (A later seek has its own samples enqueued.)
            if (!protectedThis || !protectedThis->m_mediaSource || protectedThis->m_seeks != seek)
                return MediaTimePromise::createAndReject(PlatformMediaError::Cancelled);
            auto seekTime = result.value();
            {
                Locker locker { protectedThis->m_lock };
                protectedThis->m_clockBase = seekTime;
                protectedThis->m_soughtTime = seekTime;
                protectedThis->m_displayFrom = seekTime;
                protectedThis->m_waitingForTarget = false;
                protectedThis->m_condition.notifyAll();
            }
            MEDIA_TRACE("the seek's target %.3f s is buffered", seekTime.toDouble());
            return protectedThis->m_mediaSource->reenqueueMediaForTime(seekTime)->whenSettled(RunLoop::mainSingleton(), [seekTime](auto&&) -> Ref<MediaTimePromise> {
                return MediaTimePromise::createAndResolve(seekTime);
            });
        });
    }
#endif
    UNUSED_VARIABLE(seek);
    if (RefPtr player = m_player.get())
        player->timeChanged();
    return MediaTimePromise::createAndResolve(time);
}

PlatformLayer* MediaPlayerPrivateMlx::platformLayer() const
{
#if USE(COORDINATED_GRAPHICS)
    return m_layerProxy.get();
#else
    return nullptr;
#endif
}

void MediaPlayerPrivateMlx::paint(GraphicsContext& context, const FloatRect& rect)
{
    if (!hasVideo())
        return;
    // (A canvas, or a picture of the page: the page's own layer has the
    // pictures from show().)
    auto now = MonotonicTime::now();
    m_paintedAt = now;
    auto wanted = context.getCTM().mapRect(rect).size();
    auto isSmall = [&] {
        return m_lastFrame && m_lastFrame->size() != m_lastNaturalSize && (wanted.width() > m_lastFrame->size().width() || wanted.height() > m_lastFrame->size().height());
    };
    RefPtr<NativeImage> frame;
    bool waits = m_behindSight.load();
    bool small = false;
    {
        Locker locker { m_frameLock };
        small = isSmall();
        frame = m_lastFrame;
    }
    auto drawn = m_drawnSize.load();
    if (wanted.width() > static_cast<uint32_t>(drawn >> 32) || wanted.height() > static_cast<uint32_t>(drawn))
        m_wholeUntil = now + paintedTime;
    if (frame && (waits || small)) {
        // A picture nobody waited for is behind the clock, and one read
        // for a small box has too few pixels: the right one is awaited,
        // for no longer than the page may stand.
        if (paused() && (small || m_parked))
            showAgain();
        else
            sightChanged();
        Locker locker { m_frameLock };
        while ((m_behindSight.load() || isSmall()) && MonotonicTime::now() < now + paintWait)
            m_frameCondition.waitUntil(m_frameLock, now + paintWait);
        frame = m_lastFrame;
    }
    if (frame) {
        context.drawNativeImage(*frame, rect, FloatRect { { }, frame->size() });
        return;
    }
    context.fillRect(rect, Color::black);
}

DestinationColorSpace MediaPlayerPrivateMlx::colorSpace()
{
    return DestinationColorSpace::SRGB();
}

// ---- The clock ----

// Whether the sound is the clock: with an audio track that has not ended.
bool MediaPlayerPrivateMlx::audioLeads() const
{
    return m_audio.track && !m_audio.ended;
}

// Where the clock stands still when nothing more comes: at the end of
// the sound handed over, or without sound of the last picture taken.
MediaTime MediaPlayerPrivateMlx::clockLimit() const
{
    if (audioLeads())
        return m_audio.end;
    if (m_video.track && !m_video.ended)
        return m_video.end;
    return MediaTime::invalidTime();
}

MediaTime MediaPlayerPrivateMlx::clockTime() const
{
    if (!m_clockRunning)
        return m_clockBase;
    double elapsed = (MonotonicTime::now() - m_clockSince).seconds() * m_rate;
    if (elapsed <= 0)
        return m_clockBase;
    auto time = m_clockBase + MediaTime::createWithDouble(elapsed, 1000000);
    auto limit = clockLimit();
    if (limit.isValid() && time > limit)
        return std::max(limit, m_clockBase);
    return time;
}

void MediaPlayerPrivateMlx::startClock(const MediaTime& time, MonotonicTime since)
{
    m_clockBase = time;
    m_clockSince = since;
    m_clockRunning = true;
    m_condition.notifyAll();
}

void MediaPlayerPrivateMlx::stopClock()
{
    m_clockBase = clockTime();
    m_clockRunning = false;
}

// The stream goes on until `end`. A clock that stood at the old end runs
// on from there, not from where it would be.
void MediaPlayerPrivateMlx::extend(Stream& stream, const MediaTime& end)
{
    if (stream.end.isValid() && end <= stream.end)
        return;
    bool leads = audioLeads() ? &stream == &m_audio : &stream == &m_video;
    if (leads && m_clockRunning && stream.end.isValid() && clockTime() >= stream.end)
        startClock(clockTime(), MonotonicTime::now());
    stream.end = end;
}

// Lets go of what was taken of the stream. (`keepEnd`: what was handed
// over is heard all the same, others follow it.)
void MediaPlayerPrivateMlx::restart(Stream& stream, bool keepEnd)
{
    ++stream.generation;
    stream.ended = false;
    if (!keepEnd)
        stream.end = MediaTime::invalidTime();
    m_condition.notifyAll();
}

// Everything goes on at `time`: the clock stands there, what was taken or
// enqueued before is let go of, and the next picture is shown.
void MediaPlayerPrivateMlx::goTo(const MediaTime& time)
{
    m_clockRunning = false;
    m_clockBase = time;
    m_displayFrom = time;
    m_showFrame = true;
#if ENABLE(MEDIA_SOURCE)
    for (auto& queue : m_queues.values()) {
        queue.samples.clear();
        queue.ended = false;
    }
#endif
    for (auto* stream : { &m_audio, &m_video }) {
        restart(*stream, false);
        if (m_demuxer && stream->track)
            mlxweb_media_seek(m_demuxer, stream->track->index, static_cast<uint64_t>(std::max<int64_t>(0, time.toTimeScale(stream->track->timescale).timeValue())) + stream->track->editMediaTime);
    }
}

// The first picture is shown (or none comes): the sound goes ahead, or
// the clock without sound.
void MediaPlayerPrivateMlx::firstFrameDone()
{
    if (!m_showFrame)
        return;
    m_showFrame = false;
    if (m_playing && !m_waitingForTarget && !m_clockRunning && !audioLeads())
        startClock(m_clockBase, MonotonicTime::now());
    // (It may be parked from now on.)
    if (!m_playing)
        callOnMainThread([] { parkIdlePlayers(); });
    m_condition.notifyAll();
}

// Waits until the clock is at `time`, however long it is stopped: false
// when the thread is to end or the stream was flushed meanwhile.
bool MediaPlayerPrivateMlx::waitForClock(const MediaTime& time, const Stream& stream, unsigned generation)
{
    while (true) {
        if (m_threadsShouldExit || stream.generation != generation)
            return false;
        if (!m_clockRunning) {
            m_condition.wait(m_lock);
            continue;
        }
        auto now = clockTime();
        if (time <= now + frameSlack())
            return true;
        double seconds = (time - now).toDouble() / std::max(m_rate, 0.0625);
        m_condition.waitFor(m_lock, Seconds(std::clamp(seconds, 0.002, 0.25)));
    }
}

// ---- The threads ----

void MediaPlayerPrivateMlx::startThreads()
{
    if (m_parked)
        return;
    if (!m_audioThread && hasAudio()) {
        m_audioThread = Thread::create("MediaPlayerPrivateMlx audio"_s, [this] {
            audioLoop();
        });
    }
    if (!m_videoThread && hasVideo()) {
        m_videoThread = Thread::create("MediaPlayerPrivateMlx video"_s, [this] {
            videoLoop();
        });
    }
    if (paused() && !idlePlayers().contains(this))
        becomeIdle();
}

void MediaPlayerPrivateMlx::stopThreads()
{
    {
        Locker locker { m_lock };
        m_threadsShouldExit = true;
        m_condition.notifyAll();
    }
    if (m_audioThread)
        m_audioThread->waitForCompletion();
    if (m_videoThread)
        m_videoThread->waitForCompletion();
    m_audioThread = nullptr;
    m_videoThread = nullptr;
    m_parked = false;
    Locker locker { m_lock };
    m_threadsShouldExit = false;
}

// ---- Players that do not play ----

// The one that stands longest first.
Vector<MediaPlayerPrivateMlx*>& MediaPlayerPrivateMlx::idlePlayers()
{
    static NeverDestroyed<Vector<MediaPlayerPrivateMlx*>> players;
    return players;
}

void MediaPlayerPrivateMlx::becomeIdle()
{
    idlePlayers().removeFirst(this);
    idlePlayers().append(this);
    m_idleSince = MonotonicTime::now();
    parkIdlePlayers();
}

// Those that stand for standingTime, and before that the ones that stand
// longest while all together hold more than standingBytes. (One that is
// still to show a picture is looked at when it did: firstFrameDone.)
void MediaPlayerPrivateMlx::parkIdlePlayers()
{
    auto players = idlePlayers();
    players.removeAllMatching([](auto* player) { return !player->canPark(); });
    size_t held = 0;
    for (auto* player : players)
        held += player->m_decoderBytes.load();
    auto now = MonotonicTime::now();
    std::optional<Seconds> next;
    for (auto* player : players) {
        auto left = player->m_idleSince + standingTime - now;
        if (left > 0_s && held <= standingBytes) {
            next = std::min(next.value_or(left), left);
            continue;
        }
        held -= std::min(held, player->m_decoderBytes.load());
        player->park();
    }
    static bool waits;
    if (!next || waits)
        return;
    waits = true;
    RunLoop::mainSingleton().dispatchAfter(*next + 10_ms, [] {
        waits = false;
        parkIdlePlayers();
    });
}

// Whether it has threads to give back, and nothing is asked of them (a
// first picture, a seek).
bool MediaPlayerPrivateMlx::canPark() const
{
    if (m_parked || (!m_audioThread && !m_videoThread))
        return false;
    Locker locker { m_lock };
    return !m_playing && !m_waitingForTarget && !(m_showFrame && m_video.track && !m_video.ended);
}

// The threads end by themselves, and all that is theirs with them.
void MediaPlayerPrivateMlx::park()
{
    m_parked = true;
    Locker locker { m_lock };
    MEDIA_TRACE("parked at %.3f s: its decoder and its threads end", m_clockBase.toDouble());
    m_threadsShouldExit = true;
    m_condition.notifyAll();
}

void MediaPlayerPrivateMlx::unpark()
{
    if (!m_parked)
        return;
    MEDIA_TRACE("not parked any more");
    stopThreads();
}

// The stream's next sample in decoding order; null when none is there
// (`ended`: none will come).
RefPtr<MediaSampleMlx> MediaPlayerPrivateMlx::nextSample(Stream& stream, bool& ended)
{
#if ENABLE(MEDIA_SOURCE)
    if (m_mediaSource) {
        auto trackID = stream.track->id;
        auto it = m_queues.find(trackID);
        if (it == m_queues.end())
            return nullptr;
        auto& queue = it->value;
        RefPtr<MediaSampleMlx> sample;
        if (!queue.samples.isEmpty())
            sample = queue.samples.takeFirst();
        else
            ended = queue.ended;
        if (queue.waiting && queue.samples.size() < queueLimit * 2 / 3) {
            callOnMainThread([waiting = std::exchange(queue.waiting, nullptr), trackID] {
                if (RefPtr buffer = waiting.get())
                    buffer->readyForMoreSamples(trackID);
            });
        }
        return sample;
    }
#endif
    if (!m_demuxer)
        return nullptr;
    auto& track = *stream.track;
    mlxweb_media_sample sample;
    while (mlxweb_media_next_sample(m_demuxer, track.index, &sample)) {
        // Not offset + size: that uint64 sum wraps for an offset near 2^64.
        if (sample.offset > m_fileBytes.size() || sample.size > m_fileBytes.size() - sample.offset)
            continue;
        auto start = static_cast<int64_t>(track.editMediaTime);
        return MediaSampleMlx::create(Vector<uint8_t>(m_fileBytes.subspan(sample.offset, sample.size)), MediaTime(sample.pts - start, track.timescale), MediaTime(static_cast<int64_t>(sample.dts) - start, track.timescale), MediaTime(static_cast<int64_t>(sample.duration), track.timescale), track.id, sample.sync, Ref { *track.configuration });
    }
    ended = true;
    return nullptr;
}

// A thread's next sample, waited for. (`dozes`: the video's thread, with
// samples it did not decode.)
auto MediaPlayerPrivateMlx::takeSample(Stream& stream, unsigned& generation, RefPtr<MediaSampleMlx>& sample, bool dozes) -> Taken
{
    bool told = false;
    Locker locker { m_lock };
    while (true) {
        if (m_threadsShouldExit)
            return Taken::Nothing;
        if (dozes && stream.generation == generation && isSeen())
            return Taken::Sight;
        bool wanted = m_playing || (m_showFrame && &stream == &m_video);
        if (wanted && stream.track && !stream.ended && !m_waitingForTarget) {
            generation = stream.generation;
            bool ended = false;
            sample = nextSample(stream, ended);
            if (sample)
                return Taken::Sample;
            if (ended)
                return Taken::End;
            // Nothing to play: the element looks at what is buffered (and
            // waits) now, not at its next look.
            if (m_clockRunning && !told) {
                told = true;
                callOnMainThread([weakThis = m_weakThis] {
                    RefPtr protectedThis = weakThis.get();
                    if (RefPtr player = protectedThis ? protectedThis->m_player.get() : nullptr)
                        player->timeChanged();
                });
            }
        }
        m_condition.wait(m_lock);
    }
}

// The stream's last sample was handed over: it has ended once the clock
// is there.
void MediaPlayerPrivateMlx::streamEnded(Stream& stream, unsigned generation)
{
    {
        Locker locker { m_lock };
        if (stream.end.isValid() && !waitForClock(stream.end, stream, generation))
            return;
        if (m_threadsShouldExit || stream.generation != generation)
            return;
#if ENABLE(MEDIA_SOURCE)
        if (m_mediaSource && stream.track) {
            auto it = m_queues.find(stream.track->id);
            if (it == m_queues.end() || !it->value.ended)
                return;
        }
#endif
        // Without its sound the clock goes on by the time.
        auto time = clockTime();
        stream.ended = true;
        if (m_clockRunning)
            startClock(time, MonotonicTime::now());
        m_condition.notifyAll();
    }
    callOnMainThread([weakThis = m_weakThis] {
        if (RefPtr protectedThis = weakThis.get())
            protectedThis->checkEnded();
    });
}

void MediaPlayerPrivateMlx::checkEnded()
{
    auto total = duration();
    RefPtr player = m_player.get();
    // One that begins again at once goes on playing: the element seeks to
    // the start, and would take a player that stands for one that was
    // paused.
    bool loops = player && player->isLooping();
    {
        Locker locker { m_lock };
        if (!m_playing || (m_audio.track && !m_audio.ended) || (m_video.track && !m_video.ended))
            return;
        MEDIA_TRACE("ended, %u frames shown, %u dropped", m_shownFrames.load(), m_droppedFrames.load());
        stopClock();
        loops = loops && m_rate > 0;
        m_playing = loops;
        if (total.isValid() && !total.isPositiveInfinite())
            m_clockBase = total;
        m_condition.notifyAll();
    }
    m_ended = true;
    if (player)
        player->timeChanged();
    if (loops)
        return;
    if (player)
        player->playbackStateChanged();
    becomeIdle();
    MediaSessionMlx::singleton().playbackChanged();
}

// ---- Sound ----

void MediaPlayerPrivateMlx::audioLoop()
{
    AudioDecoding audio;
    while (true) {
        unsigned generation = 0;
        RefPtr<MediaSampleMlx> sample;
        if (takeSample(m_audio, generation, sample) == Taken::Nothing)
            break;
        if (generation != audio.generation) {
            audio.generation = generation;
            audio.restart = false;
            if (audio.decoder)
                mlxweb_media_aac_reset(audio.decoder);
        }
        if (sample)
            playAudioSample(audio, *sample);
        else
            streamEnded(m_audio, generation);
    }
    if (audio.decoder)
        mlxweb_media_aac_destroy(audio.decoder);
    if (audio.output)
        mlxweb_audio_close(audio.output);
    // (A stream still being opened is closed when it comes.)
}

// An AAC block decoded and what is wanted of it handed over: nothing
// before the seek's target, nor of what was handed over already (the
// samples enqueued again after a flush).
void MediaPlayerPrivateMlx::playAudioSample(AudioDecoding& audio, MediaSampleMlx& sample)
{
    if (audio.configuration != &sample.configuration()) {
        audio.configuration = &sample.configuration();
        if (audio.decoder)
            mlxweb_media_aac_destroy(audio.decoder);
        auto config = audio.configuration->audioConfig.span();
        audio.decoder = mlxweb_media_aac_create(config.data(), config.size());
        if (!audio.decoder)
            MEDIA_TRACE("the AAC track's configuration (%zu bytes) is not one std.aac decodes: silence", config.size());
        else if (mlxweb_media_aac_rate(audio.decoder))
            audio.rate = mlxweb_media_aac_rate(audio.decoder);
    }
    static constexpr size_t frames = 1024;
    if (audio.pcm.size() < frames * 8)
        audio.pcm.resize(frames * 8);
    auto& bytes = sample.bytes();
    auto channels = audio.decoder ? mlxweb_media_aac_decode(audio.decoder, bytes.span().data(), bytes.size(), audio.pcm.mutableSpan().data()) : 0;
    if (channels) {
        audio.channels = channels;
        if (auto rate = mlxweb_media_aac_rate(audio.decoder))
            audio.rate = rate;
    } else {
        // A damaged block is as long as a good one.
        audio.pcm.fill(0);
    }
    if (sample.isNonDisplaying())
        return;

    auto start = sample.presentationTime();
    auto end = start + MediaTime(frames, audio.rate);
    size_t skip = 0;
    size_t silence = 0;
    {
        Locker locker { m_lock };
        auto from = m_displayFrom;
        if (m_audio.end.isValid() && m_audio.end > from)
            from = m_audio.end;
        if (end <= from)
            return;
        if (start < from)
            skip = std::min<size_t>(frames - 1, static_cast<size_t>((from - start).toDouble() * audio.rate));
        else if (m_audio.end.isValid() && !audio.restart) {
            // A small hole in what is buffered is silent; after a large
            // one the clock starts anew behind it.
            double hole = (start - m_audio.end).toDouble();
            if (hole > 1)
                audio.restart = true;
            else if (hole > 0.02)
                silence = static_cast<size_t>(hole * audio.rate);
        }
    }
    if (silence) {
        Vector<float> quiet(FillWith { }, silence * audio.channels, 0.0f);
        writeAudio(audio, start - MediaTime(silence, audio.rate), quiet.span());
    }
    writeAudio(audio, start + MediaTime(skip, audio.rate), audio.pcm.span().subspan(skip * audio.channels, (frames - skip) * audio.channels));
}

// The stream on MLX Audio for the sound's rate and channels; without a
// server it is asked for again now and then.
void MediaPlayerPrivateMlx::openAudioOutput(AudioDecoding& audio)
{
    if (audio.output && (audio.outputRate != audio.rate || audio.outputChannels != audio.channels)) {
        mlxweb_audio_close(audio.output);
        audio.output = 0;
        audio.nextOpen = { };
        audio.waitForOpening = true;
    }
    if (audio.opening && (audio.opening->rate != audio.rate || audio.opening->channels != audio.channels))
        audio.opening = nullptr;
    if (!audio.output) {
        if (!audio.opening) {
            if (MonotonicTime::now() < audio.nextOpen)
                return;
            audio.opening = AudioOpening::start(audio.rate, audio.channels);
        }
        if (std::exchange(audio.waitForOpening, false)) {
            auto deadline = MonotonicTime::now() + audioOpenWait;
            while (!audio.opening->isDone(20_ms) && MonotonicTime::now() < deadline) {
                Locker locker { m_lock };
                if (m_threadsShouldExit)
                    return;
            }
            if (!audio.opening->isDone(0_s))
                MEDIA_TRACE("the sound server has not answered yet, the clock goes by the time");
        }
        if (!audio.opening->isDone(0_s))
            return;
        audio.output = audio.opening->take();
        audio.opening = nullptr;
        MEDIA_TRACE("sound of %u Hz, %u channels: %s", audio.rate, audio.channels, audio.output ? "a stream on MLX Audio" : "no sound server, the clock goes by the time");
        if (!audio.output) {
            audio.nextOpen = MonotonicTime::now() + 5_s;
            return;
        }
        audio.outputRate = audio.rate;
        audio.outputChannels = audio.channels;
        audio.outputVolume = 65536;
    }
    if (auto volume = m_streamVolume.load(); volume != audio.outputVolume) {
        mlxweb_audio_set_volume(audio.output, volume);
        audio.outputVolume = volume;
    }
}

// The samples to the server as it asks for them: never longer than the
// player lives or the stream goes on.
void MediaPlayerPrivateMlx::giveAudio(AudioDecoding& audio, std::span<const float> samples)
{
    auto taken = MonotonicTime::now();
    while (!samples.empty()) {
        auto frames = mlxweb_audio_write(audio.output, samples.data(), samples.size() / audio.channels, 50);
        auto now = MonotonicTime::now();
        bool stands = !frames && now - taken > audioStandstill;
        if (frames < 0 || stands) {
            MEDIA_TRACE("%s", stands ? "the sound server stands still, the clock goes by the time" : "the sound server went");
            mlxweb_audio_close(audio.output);
            audio.output = 0;
            audio.nextOpen = now + (stands ? 5_s : 1_s);
            return;
        }
        if (frames) {
            samples = samples.subspan(static_cast<size_t>(frames) * audio.channels);
            taken = now;
            continue;
        }
        Locker locker { m_lock };
        if (m_threadsShouldExit || m_audio.generation != audio.generation)
            return;
    }
}

// Hands the sound from `start` on to MLX Audio, which takes it as it
// plays, and keeps the clock at what is heard.
void MediaPlayerPrivateMlx::writeAudio(AudioDecoding& audio, const MediaTime& start, std::span<const float> samples)
{
    openAudioOutput(audio);
    size_t frames = samples.size() / audio.channels;
    auto end = start + MediaTime(frames, audio.rate);
    static constexpr Seconds latency = Seconds(audioLatencyMilliseconds / 1000.0);
    double rate = 1;
    {
        Locker locker { m_lock };
        auto deadline = MonotonicTime::now() + firstFrameWait;
        while (true) {
            if (m_threadsShouldExit || m_audio.generation != audio.generation)
                return;
            if (!m_playing || m_waitingForTarget || m_rate <= 0) {
                m_condition.wait(m_lock);
                deadline = MonotonicTime::now() + firstFrameWait;
                continue;
            }
            // The first picture and the first sound together.
            if (m_showFrame && m_video.track && !m_video.ended && MonotonicTime::now() < deadline) {
                m_condition.waitFor(m_lock, 20_ms);
                continue;
            }
            break;
        }
        rate = m_rate;
        auto now = MonotonicTime::now();
        // What the server still has to play.
        auto pending = std::max(audio.playedOut - now, Seconds(0));
        if (audio.restart || !m_audio.end.isValid()) {
            // The clock stands at the start until it is heard.
            startClock(start, now + pending);
        } else if (m_resumed || !m_clockRunning) {
            // After a pause: from what is heard now, never back.
            startClock(std::max(m_clockBase, start - MediaTime::createWithDouble(pending.seconds() * rate, 1000000)), now);
        } else if (clockTime() >= m_audio.end) {
            // It ran dry and stood there.
            startClock(start, now + pending);
        }
        audio.restart = false;
        m_resumed = false;
        m_audio.end = end;
    }

    if (rate != 1) {
        // Another speed: the sound resampled (its pitch goes with it).
        size_t paced = std::max<size_t>(1, static_cast<size_t>(frames / rate));
        audio.paced.resize(paced * audio.channels);
        for (size_t frame = 0; frame < paced; ++frame) {
            double at = std::min<double>(frame * rate, frames - 1);
            size_t index = static_cast<size_t>(at);
            size_t next = std::min(index + 1, frames - 1);
            float part = static_cast<float>(at - index);
            for (uint32_t channel = 0; channel < audio.channels; ++channel)
                audio.paced[frame * audio.channels + channel] = samples[index * audio.channels + channel] * (1 - part) + samples[next * audio.channels + channel] * part;
        }
        samples = audio.paced.span();
        frames = paced;
    }

    auto before = MonotonicTime::now();
    if (audio.output)
        giveAudio(audio, samples.first(frames * audio.channels));
    auto now = MonotonicTime::now();
    audio.playedOut = std::max(audio.playedOut, before) + Seconds(static_cast<double>(frames) / audio.rate);
    if (audio.output) {
        // The server's buffer is full after a write that waited for it.
        if (now - before > 2_ms || audio.playedOut > now + latency)
            audio.playedOut = now + latency;
    }
    Locker locker { m_lock };
    if (!audio.output) {
        // Nobody paces it: the time does.
        while (!m_threadsShouldExit && m_audio.generation == audio.generation && MonotonicTime::now() + latency < audio.playedOut)
            m_condition.waitFor(m_lock, audio.playedOut - latency - MonotonicTime::now());
        return;
    }
    if (m_audio.generation != audio.generation || !m_clockRunning)
        return;
    // The clock and what is heard: a small difference is made up little
    // by little, a large one (the server stood) at once.
    auto heard = end - MediaTime::createWithDouble(std::max((audio.playedOut - now).seconds(), 0.0) * rate, 1000000);
    double difference = (heard - clockTime()).toDouble();
    if (std::abs(difference) > 0.15)
        startClock(heard, now);
    else if (std::abs(difference) > 0.005)
        startClock(clockTime() + MediaTime::createWithDouble(difference / 16, 1000000), now);
}

// ---- Video ----

void MediaPlayerPrivateMlx::videoLoop()
{
    VideoDecoding video;
    while (true) {
        unsigned generation = video.generation;
        RefPtr<MediaSampleMlx> sample;
        auto taken = takeSample(m_video, generation, sample, video.asleep && !video.lostSync);
        if (taken == Taken::Nothing)
            break;
        if (taken == Taken::Sight) {
            wake(video);
            continue;
        }
        if (generation != video.generation) {
            discardFrames(video);
            video.generation = generation;
            video.sinceSync.clear();
            video.lostSync = false;
            video.asleep = false;
            video.catchingUp = false;
            video.skippedSlot = std::nullopt;
            video.lead = 0;
            video.late = 0;
            video.lastShownTime = MediaTime::invalidTime();
        }
        if (sample) {
            decodeVideoSample(video, sample.releaseNonNull());
            continue;
        }
        // The pictures still held for reordering (and, on the CPU's
        // decoder, being decoded) come out at the end.
        if (video.stream && !video.asleep) {
            mlxweb_media_h264_flush(video.stream);
            presentDueFrames(video);
            presentLastFrame(video);
        }
        streamEnded(m_video, generation);
    }
    closeVideoDecoder(video);
    if (video.stream)
        mlxweb_media_h264_destroy(video.stream);
}

// Whether the samples need not be decoded: nobody sees the video, which
// plays and has a picture to stand for it meanwhile. (One that stands
// shows the picture it was sought at: a script may look at it any time.)
bool MediaPlayerPrivateMlx::canDoze()
{
    if (isSeen() || !hasPicture())
        return false;
    Locker locker { m_lock };
    return m_playing;
}

void MediaPlayerPrivateMlx::keepSample(VideoDecoding& video, MediaSampleMlx& sample)
{
    if (sample.isSync()) {
        video.sinceSync.clear();
        video.lostSync = false;
    } else if (video.sinceSync.size() >= keptSamples) {
        video.sinceSync.clear();
        video.lostSync = true;
    }
    if (!video.lostSync)
        video.sinceSync.append(sample);
}

// A sample nobody sees the picture of: its time waited for, as if it were
// shown, and the decoder given back when that goes on. Comes back early
// when the video is seen again.
void MediaPlayerPrivateMlx::doze(VideoDecoding& video, MediaSampleMlx& sample)
{
    if (!video.asleep) {
        video.asleep = true;
        video.asleepSince = MonotonicTime::now();
        video.unseen = 0;
        video.catchingUp = false;
        discardFrames(video);
        video.skippedSlot = std::nullopt;
        MEDIA_TRACE("nobody sees the video from %.3f s on: it is not decoded", sample.presentationTime().toDouble());
    }
    ++video.unseen;
    auto time = sample.presentationTime();
    while (true) {
        {
            Locker locker { m_lock };
            if (m_video.generation != video.generation)
                return;
            m_behindSight = true;
            firstFrameDone();
            while (true) {
                if (m_threadsShouldExit || m_video.generation != video.generation || (!video.lostSync && isSeen()))
                    return;
                if (m_clockRunning && time <= clockTime() + frameSlack())
                    return;
                auto wait = 250_ms;
                if (m_clockRunning)
                    wait = std::clamp(Seconds((time - clockTime()).toDouble() / std::max(m_rate, 0.0625)), 2_ms, wait);
                if (video.decoder) {
                    auto left = video.asleepSince + standingTime - MonotonicTime::now();
                    if (left <= 0_s)
                        break;
                    wait = std::min(wait, left);
                } else if (!m_clockRunning) {
                    m_condition.wait(m_lock);
                    continue;
                }
                m_condition.waitFor(m_lock, wait);
            }
        }
        MEDIA_TRACE("its decoder ends: it was not seen for %.1f s", standingTime.seconds());
        closeVideoDecoder(video);
    }
}

// The video is seen again: decoded from the last key picture on, and
// shown from the clock's time on.
void MediaPlayerPrivateMlx::wake(VideoDecoding& video)
{
    video.asleep = false;
    video.lead = 0;
    video.late = 0;
    video.skippedSlot = std::nullopt;
    auto samples = std::exchange(video.sinceSync, { });
    bool ended = false;
    {
        Locker locker { m_lock };
        if (m_video.generation != video.generation)
            return;
        ended = m_video.ended;
        MEDIA_TRACE("the video is seen again at %.3f s: %u pictures were not decoded, %zu lie behind the last key picture", clockTime().toDouble(), video.unseen, samples.size());
        if (m_clockRunning) {
            video.catchingUp = true;
            video.wokenAt = MonotonicTime::now();
        } else {
            // It stands: its picture as after a seek there.
            m_displayFrom = m_clockBase;
            m_showFrame = true;
        }
    }
    for (auto& sample : samples) {
        {
            Locker locker { m_lock };
            if (m_threadsShouldExit || m_video.generation != video.generation)
                return;
        }
        keepSample(video, sample.get());
        if (skipLateSample(video, sample.get()))
            continue;
        openVideoDecoder(video);
        if (!decodePicture(video, sample.get(), !sample->isNonDisplaying()))
            useCPUVideoDecoder(video);
    }
    if (!ended || !video.stream)
        return;
    mlxweb_media_h264_flush(video.stream);
    presentDueFrames(video);
    video.catchingUp = false;
    if (video.skippedSlot) {
        presentFrame(video, *video.skippedSlot, video.slots[*video.skippedSlot]);
        video.skippedSlot = std::nullopt;
    }
    Locker locker { m_lock };
    if (m_video.generation == video.generation)
        firstFrameDone();
}

// What comes from here on is read with `configuration`: the pictures of
// the stream before it are shown first.
void MediaPlayerPrivateMlx::configureVideo(VideoDecoding& video, MediaTrackConfigurationMlx& configuration)
{
    if (video.stream && video.configuration) {
        mlxweb_media_h264_flush(video.stream);
        presentDueFrames(video);
        MEDIA_TRACE("the video goes on as %s, %dx%d", configuration.codec == MLXWEB_MEDIA_H265 ? "H.265" : "H.264", static_cast<int>(configuration.size.width()), static_cast<int>(configuration.size.height()));
    }
    video.configuration = &configuration;
    video.unsupported = false;
    if (!video.stream)
        video.stream = mlxweb_media_h264_create();
    if (!video.stream)
        return;
    mlxweb_media_h264_set_codec(video.stream, configuration.codec);
    for (auto& set : configuration.parameterSets) {
        if (auto status = mlxweb_media_h264_parameter_set(video.stream, set.span().data(), set.size()); status != MLXWEB_MEDIA_OK)
            MEDIA_TRACE("a parameter set of %zu bytes is refused (status %u)", set.size(), status);
    }
}

void MediaPlayerPrivateMlx::openVideoDecoder(VideoDecoding& video)
{
    if (video.decoderTried)
        return;
    video.decoderTried = true;
    video.decoder = mlxweb_video_open();
    if (!video.decoder) {
        MEDIA_TRACE("video decoder none (MLX_VIDEO_DECODER rules every one out), the video is black");
        return;
    }
    char report[256] = { };
    mlxweb_video_report(video.decoder, reinterpret_cast<uint8_t*>(report), sizeof(report));
    MEDIA_TRACE("video decoder opened (%s)", report);
    video.kind = mlxweb_video_kind(video.decoder);
    if (video.kind == 1 && video.leftGPU && mlxweb_video_use_cpu(video.decoder))
        video.kind = mlxweb_video_kind(video.decoder);
}

// The decoder and the memory of its pictures given back; the next picture
// that is decoded must need none before it.
void MediaPlayerPrivateMlx::closeVideoDecoder(VideoDecoding& video)
{
    if (video.decoder)
        mlxweb_video_close(video.decoder);
    video.decoder = 0;
    video.kind = 0;
    video.decoderTried = false;
    video.first = false;
    m_decoderBytes = 0;
    if (video.memory)
        video.memory->close();
    video.memory = nullptr;
}

// What the decoder says of itself, and which one it is now (media.mlx
// goes over to the CPU's by itself while it compares the GPU's first
// pictures with it).
void MediaPlayerPrivateMlx::traceVideoDecoder(VideoDecoding& video)
{
    char report[256] = { };
    if (mlxweb_video_report(video.decoder, reinterpret_cast<uint8_t*>(report), sizeof(report)))
        MEDIA_TRACE("video decoder: %s", report);
    if (auto kind = mlxweb_video_kind(video.decoder); kind != video.kind) {
        video.kind = kind;
        video.leftGPU = true;
    }
}

// The GPU's decoder failed at the last picture: the CPU's takes over
// from the last key picture, so that nothing is missing in what it
// decodes.
void MediaPlayerPrivateMlx::useCPUVideoDecoder(VideoDecoding& video)
{
    video.failed = false;
    auto samples = video.sinceSync;
    bool taken = mlxweb_video_use_cpu(video.decoder);
    traceVideoDecoder(video);
    if (!taken) {
        ++m_corruptedFrames;
        presentBlack(video);
        return;
    }
    discardFrames(video);
    for (auto& sample : samples)
        decodePicture(video, sample.get(), !sample->isNonDisplaying() && !(video.lastShownTime.isValid() && sample->presentationTime() <= video.lastShownTime));
}

// The highest temporal sub-layer of an H.265 stream: its SPS's
// sps_max_sub_layers_minus1 (none without one).
static std::optional<unsigned> highestSubLayer(const MediaTrackConfigurationMlx& configuration)
{
    std::optional<unsigned> highest;
    for (auto& set : configuration.parameterSets) {
        if (set.size() > 2 && ((set[0] >> 1) & 63) == 33)
            highest = std::max(highest.value_or(0), (set[2] >> 1) & 7u);
    }
    return highest;
}

// Whether other pictures are decoded from this sample: of H.264 its first
// slice's nal_ref_idc; of H.265 a picture of the highest sub-layer whose
// type says that none of its sub-layer needs it.
static bool isReferencePicture(const MediaSampleMlx& sample)
{
    auto& configuration = sample.configuration();
    bool isH265 = configuration.codec == MLXWEB_MEDIA_H265;
    auto highest = isH265 ? highestSubLayer(configuration) : std::nullopt;
    auto bytes = sample.bytes().span();
    size_t prefix = configuration.nalLengthSize;
    while (bytes.size() > prefix) {
        size_t length = 0;
        for (size_t i = 0; i < prefix; ++i)
            length = length << 8 | bytes[i];
        bytes = bytes.subspan(prefix);
        if (!length || length > bytes.size())
            return true;
        if (isH265) {
            unsigned type = (bytes[0] >> 1) & 63;
            if (type < 32)
                return length < 2 || type > 14 || (type & 1) || !highest || (bytes[1] & 7u) != *highest + 1;
        } else if (unsigned type = bytes[0] & 31; type >= 1 && type <= 5)
            return (bytes[0] >> 5) & 3;
        bytes = bytes.subspan(length);
    }
    return true;
}

// Decoding that is behind the clock leaves out what no other picture
// needs, and far behind goes on at the next key picture when one is
// due: true when the sample is not to be decoded. Behind is what would
// come out late, not only what is late now: a decoder that only just
// reaches the clock gives every picture some pictures too late.
bool MediaPlayerPrivateMlx::skipLateSample(VideoDecoding& video, MediaSampleMlx& sample)
{
    Locker locker { m_lock };
    if (m_video.generation != video.generation)
        return false;
    auto end = sample.presentationEndTime();
    // On the way to a seek's target no picture is shown: only what others
    // need is decoded. (But for the last ones before it, of which one is
    // shown when the target is the end.)
    if (m_showFrame || !m_clockRunning)
        return end + MediaTime(1, 2) < m_displayFrom && !isReferencePicture(sample);
    auto now = clockTime();
    if (video.catchingUp && end <= now)
        return !isReferencePicture(sample);
    // Pictures come out late: the next ones no other needs are left out,
    // which is what brings the others back in time. One for each that was
    // late: with pictures missing the others come out of the stream's
    // order later still, and would keep this going by themselves.
    if (video.late >= lateToLeaveOut && !isReferencePicture(sample)) {
        video.late -= 1;
        ++m_droppedFrames;
        ++video.undecoded;
        return true;
    }
    if (end > now + MediaTime::createWithDouble(video.lead))
        return false;
    if (m_demuxer && end + MediaTime(1, 2) < now && MonotonicTime::now() >= video.nextLookAhead) {
        video.nextLookAhead = MonotonicTime::now() + 1_s;
        auto& track = *m_video.track;
        if (mlxweb_media_seek_on(m_demuxer, track.index, static_cast<uint64_t>(std::max<int64_t>(0, now.toTimeScale(track.timescale).timeValue())) + track.editMediaTime)) {
            ++m_droppedFrames;
            ++video.undecoded;
            return true;
        }
    }
#if ENABLE(MEDIA_SOURCE)
    if (m_mediaSource && end + MediaTime(1, 2) < now) {
        auto it = m_queues.find(m_video.track->id);
        if (it != m_queues.end()) {
            size_t skipped = 0;
            size_t index = 0;
            for (auto& later : it->value.samples) {
                if (later->isSync() && later->presentationTime() <= now + MediaTime(1, 2))
                    skipped = index + 1;
                ++index;
            }
            if (skipped) {
                for (size_t i = 0; i + 1 < skipped; ++i)
                    it->value.samples.removeFirst();
                m_droppedFrames += skipped;
                video.undecoded += skipped;
                return true;
            }
        }
    }
#endif
    if (isReferencePicture(sample))
        return false;
    ++m_droppedFrames;
    ++video.undecoded;
    return true;
}

void MediaPlayerPrivateMlx::decodeVideoSample(VideoDecoding& video, Ref<MediaSampleMlx>&& sample)
{
    if (video.configuration != &sample->configuration())
        configureVideo(video, sample->configuration());
    if (!video.stream)
        return;
    bool display = !sample->isNonDisplaying();
    if (display) {
        Locker locker { m_lock };
        if (m_video.generation != video.generation)
            return;
        extend(m_video, sample->presentationEndTime());
    }
    keepSample(video, sample.get());
    if (video.asleep || canDoze()) {
        doze(video, sample.get());
        return;
    }
    if (skipLateSample(video, sample.get()))
        return;
    openVideoDecoder(video);
    // The one that is heard, or that the window is full of, goes before
    // the others.
    bool first = m_fillsWindow.load() || (m_streamVolume.load() && hasAudio());
    if (video.decoder && first != video.first) {
        video.first = first;
        mlxweb_video_set_first(video.decoder, first);
    }
    // Pictures came late of late: those no other needs without their loop
    // filter, before any is left out (skipLateSample).
    if (video.kind == 2 && (video.lead > 0.02 || video.late >= 1) && !isReferencePicture(sample.get())) {
        mlxweb_video_leave_unfiltered(video.decoder);
        ++video.unfiltered;
    }
    if (!decodePicture(video, sample.get(), display))
        useCPUVideoDecoder(video);
    traceFrames(video);
}

// The sample through the stream's picture order: its picture in a slot
// of the decoded picture buffer, decoded, then the pictures due for
// output shown at their time. False when the GPU's decoder failed.
bool MediaPlayerPrivateMlx::decodePicture(VideoDecoding& video, MediaSampleMlx& sample, bool display)
{
    auto& bytes = sample.bytes();
    auto read = mlxweb_media_h264_access_unit(video.stream, bytes.span().data(), bytes.size(), sample.configuration().nalLengthSize);
    // (No slice in it: no picture.)
    if (read == MLXWEB_MEDIA_NEED_MORE)
        return true;
    if (read != MLXWEB_MEDIA_OK) {
        ++m_corruptedFrames;
        if (++video.broken <= 5)
            MEDIA_TRACE("the picture at %.3f s is not read (status %u)", sample.presentationTime().toDouble(), read);
        if (read == MLXWEB_MEDIA_UNSUPPORTED)
            presentBlack(video);
        return true;
    }
    uint32_t slot = mlxweb_media_h264_picture_slot(video.stream);
    if (slot < video.slots.size())
        video.slots[slot] = Frame { sample.presentationTime(), sample.duration(), display };
    if (!video.decoder) {
        // Nothing decodes it: the video's box black (as a player shows a
        // video it cannot decode), not left empty.
        mlxweb_media_h264_finish_picture(video.stream);
        discardFrames(video);
        ++m_droppedFrames;
        presentBlack(video);
        return true;
    }
    auto before = MonotonicTime::now();
    auto status = mlxweb_video_decode(video.decoder, video.stream, bytes.span().data());
    video.decodeTime += MonotonicTime::now() - before;
    ++video.decodes;
    mlxweb_media_h264_finish_picture(video.stream);
    m_decoderBytes = mlxweb_video_memory(video.decoder);
    if (video.kind == 1)
        traceVideoDecoder(video);
    if (status != MLXWEB_MEDIA_OK) {
        if (video.kind == 1 && status == MLXWEB_MEDIA_UNSUPPORTED)
            return false;
        ++m_corruptedFrames;
        if (++video.broken <= 5)
            MEDIA_TRACE("the picture at %.3f s is not decoded (status %u)", sample.presentationTime().toDouble(), status);
        if (status == MLXWEB_MEDIA_UNSUPPORTED)
            presentBlack(video);
    }
    presentDueFrames(video);
    return !video.failed;
}

// Every picture still held let go of, unseen.
void MediaPlayerPrivateMlx::discardFrames(VideoDecoding& video)
{
    if (!video.stream)
        return;
    mlxweb_media_h264_flush(video.stream);
    uint32_t slot = 0;
    int32_t order = 0;
    while (mlxweb_video_next_output(video.decoder, video.stream, &slot, &order)) { }
}

// The pictures the stream's order gives: each shown at its time, but for
// those before the seek's target. A picture that comes late is shown
// when none after it is due yet (it is nearer the sound than the one on
// the screen), unless reading pictures would take more than a quarter of
// the time, which decoding needs.
void MediaPlayerPrivateMlx::presentDueFrames(VideoDecoding& video)
{
    std::optional<uint32_t> late;
    uint32_t slot = 0;
    int32_t order = 0;
    while (mlxweb_video_next_output(video.decoder, video.stream, &slot, &order)) {
        if (slot >= video.slots.size())
            continue;
        auto frame = video.slots[slot];
        {
            Locker locker { m_lock };
            if (m_threadsShouldExit)
                return;
            if (m_video.generation != video.generation)
                continue;
            if (!frame.display || frame.end() <= m_displayFrom) {
                video.skippedSlot = slot;
                continue;
            }
            if (video.catchingUp && m_clockRunning && !m_showFrame) {
                if (frame.end() <= clockTime() && MonotonicTime::now() - video.wokenAt < catchUpTime) {
                    video.skippedSlot = slot;
                    continue;
                }
                video.catchingUp = false;
            }
            if (!m_showFrame && m_clockRunning) {
                auto behind = clockTime() - frame.time;
                // (More lead while they come late, less while early.)
                video.lead = std::clamp(video.lead + behind.toDouble() * 0.25, 0.0, longestLead);
                video.late = behind > MediaTime::zeroTime() ? std::min(video.late + 1, mostLate) : std::max(video.late - 0.125, 0.0);
                if (behind >= MediaTime::zeroTime() && late) {
                    ++m_droppedFrames;
                    late = std::nullopt;
                }
                if (behind >= frame.duration) {
                    late = slot;
                    continue;
                }
            }
        }
        if (auto before = std::exchange(late, std::nullopt))
            presentFrame(video, *before, video.slots[*before]);
        presentFrame(video, slot, frame);
    }
    if (!late)
        return;
    auto cost = video.reads ? video.readTime / video.reads : 0_s;
    if (MonotonicTime::now() - video.lastShown < cost * 4) {
        ++m_droppedFrames;
        return;
    }
    presentFrame(video, *late, video.slots[*late]);
}

// A seek behind the last picture (to the end): that one is shown.
void MediaPlayerPrivateMlx::presentLastFrame(VideoDecoding& video)
{
    bool wanted = false;
    {
        Locker locker { m_lock };
        wanted = m_showFrame && m_video.generation == video.generation;
    }
    if (!wanted)
        return;
    if (video.skippedSlot)
        presentFrame(video, *video.skippedSlot, video.slots[*video.skippedSlot]);
    Locker locker { m_lock };
    if (m_video.generation == video.generation)
        firstFrameDone();
}

// The picture in the decoder's slot: read as BGRA into a Skia raster
// image now (the slot may be reused by the next picture), shown when its
// time comes. Shown much smaller than it is, it is read that much smaller
// at once: whole pixels of its own, the rest is the compositor's.
void MediaPlayerPrivateMlx::presentFrame(VideoDecoding& video, uint32_t slot, const Frame& frame)
{
    IntSize natural(mlxweb_video_width(video.decoder), mlxweb_video_height(video.decoder));
    if (natural.isEmpty()) {
        ++m_corruptedFrames;
        return;
    }
    uint32_t by = 1;
    if (MonotonicTime::now() >= m_wholeUntil.load()) {
        auto drawn = m_drawnSize.load();
        by = std::max(1u, mlxweb_video_divisor(video.decoder, static_cast<uint32_t>(drawn >> 32), static_cast<uint32_t>(drawn)));
    }
    int width = (natural.width() + by - 1) / by;
    int height = (natural.height() + by - 1) / by;
    size_t rowBytes = static_cast<size_t>(width) * 4;
    size_t size = rowBytes * height;
    if (!video.memory || video.memory->size() != size) {
        if (video.memory)
            video.memory->close();
        video.memory = FrameMemory::create(size);
    }
    void* pixels = nullptr;
    auto data = video.memory->take(pixels);
    auto before = MonotonicTime::now();
    bool read = mlxweb_video_read_frame(video.decoder, slot, by, pixels, rowBytes);
    video.readTime += MonotonicTime::now() - before;
    ++video.reads;
    if (video.kind == 1)
        traceVideoDecoder(video);
    auto image = read ? SkImages::RasterFromData(SkImageInfo::Make(width, height, kBGRA_8888_SkColorType, kOpaque_SkAlphaType, SkColorSpace::MakeSRGB()), WTF::move(data), rowBytes) : nullptr;
    RefPtr nativeImage = image ? NativeImage::create(WTF::move(image)) : nullptr;
    if (!nativeImage) {
        ++m_corruptedFrames;
        if (++video.broken <= 5)
            MEDIA_TRACE("the picture at %.3f s is not read back", frame.time.toDouble());
        video.failed = video.kind == 1;
        return;
    }
    {
        Locker locker { m_lock };
        if (m_video.generation != video.generation)
            return;
        if (!m_showFrame && !waitForClock(frame.time, m_video, video.generation))
            return;
    }
    show(video, nativeImage.releaseNonNull(), frame, natural);
}

void MediaPlayerPrivateMlx::show(VideoDecoding& video, Ref<NativeImage>&& image, const Frame& frame, const IntSize& natural)
{
    {
        Locker locker { m_frameLock };
        m_lastFrame = image.copyRef();
        m_lastNaturalSize = natural;
        m_lastFrameTime = frame.time;
        m_behindSight = false;
        m_frameCondition.notifyAll();
    }
    if (natural != video.shownSize) {
        video.shownSize = natural;
        FloatSize size { natural };
        callOnMainThread([weakThis = m_weakThis, size] {
            RefPtr protectedThis = weakThis.get();
            if (!protectedThis || protectedThis->m_naturalSize == size)
                return;
            protectedThis->m_naturalSize = size;
            if (RefPtr player = protectedThis->m_player.get())
                player->sizeChanged();
        });
    }
#if USE(COORDINATED_GRAPHICS)
    if (m_layerProxy)
        m_layerProxy->setDisplayBuffer(CoordinatedPlatformLayerBufferNativeImage::create(WTF::move(image), nullptr));
#endif
    ++m_shownFrames;
    video.lastShown = MonotonicTime::now();
    video.lastShownTime = frame.time;
    Locker locker { m_lock };
    if (m_video.generation == video.generation)
        firstFrameDone();
}

// What shows when nothing decodes the video: once, black, in its size.
void MediaPlayerPrivateMlx::presentBlack(VideoDecoding& video)
{
    if (video.unsupported)
        return;
    video.unsupported = true;
    MEDIA_TRACE("no decoder takes this video, it is black");
    int width = std::max(2, static_cast<int>(video.configuration->size.width()));
    int height = std::max(2, static_cast<int>(video.configuration->size.height()));
    size_t rowBytes = static_cast<size_t>(width) * 4;
    auto data = SkData::MakeUninitialized(rowBytes * height);
    if (!data)
        return;
    auto* pixels = static_cast<uint32_t*>(data->writable_data());
    std::fill_n(pixels, static_cast<size_t>(width) * height, 0xff000000);
    auto image = SkImages::RasterFromData(SkImageInfo::Make(width, height, kBGRA_8888_SkColorType, kOpaque_SkAlphaType, SkColorSpace::MakeSRGB()), WTF::move(data), rowBytes);
    if (RefPtr nativeImage = image ? NativeImage::create(WTF::move(image)) : nullptr)
        show(video, nativeImage.releaseNonNull(), Frame { }, IntSize(width, height));
}

// Every 120 pictures: how many, where the clock is, what was left out for
// time's sake (of the dropped ones those not even decoded; those decoded
// without their loop filter), what the decoder holds, and what a picture
// costs in its thread.
void MediaPlayerPrivateMlx::traceFrames(VideoDecoding& video)
{
    if (!mediaTrace())
        return;
    unsigned frames = m_shownFrames.load() + m_droppedFrames.load();
    if (frames / 120 == video.traced)
        return;
    video.traced = frames / 120;
    MediaTime time;
    {
        Locker locker { m_lock };
        time = clockTime();
    }
    IntSize read;
    {
        Locker locker { m_frameLock };
        if (m_lastFrame)
            read = m_lastFrame->size();
    }
    MEDIA_TRACE("frames: %u shown, %u dropped (%u not decoded), %u not filtered, %u broken, at %.3f s, %zu KiB of pictures (%.1f ms to decode, %.1f ms to read, %dx%d of %dx%d, the %s)", m_shownFrames.load(), m_droppedFrames.load(), video.undecoded, video.unfiltered, m_corruptedFrames.load(), time.toDouble(), m_decoderBytes.load() / 1024, video.decodeTime.milliseconds() / std::max(1u, video.decodes), video.readTime.milliseconds() / std::max(1u, video.reads), read.width(), read.height(), static_cast<int>(mlxweb_video_width(video.decoder)), static_cast<int>(mlxweb_video_height(video.decoder)), video.kind == 1 ? "GPU" : "CPU");
    video.decodes = 0;
    video.reads = 0;
    video.decodeTime = { };
    video.readTime = { };
}

} // namespace WebCore

#endif // ENABLE(VIDEO)
