// The Mlx port's SourceBufferPrivate: see SourceBufferPrivateMlx.h.
#include "config.h"
#include "SourceBufferPrivateMlx.h"

#if ENABLE(VIDEO) && ENABLE(MEDIA_SOURCE)

#include "MediaPlayerPrivateMlx.h"
#include "MediaSampleMlx.h"
#include "MediaSourcePrivateMlx.h"
#include "SharedBuffer.h"
#include "SourceBufferPrivateClient.h"
#include "port/MlxWebPort.h"
#include <wtf/text/MakeString.h>

namespace WebCore {

// MLX_TRACE_MEDIA (MediaPlayerPrivateMlx.cpp): appends refused, on
// standard error.
static bool mediaTrace()
{
    static const bool on = getenv("MLX_TRACE_MEDIA");
    return on;
}

Ref<SourceBufferPrivateMlx> SourceBufferPrivateMlx::create(MediaSourcePrivateMlx& mediaSource, const ContentType& contentType)
{
    return adoptRef(*new SourceBufferPrivateMlx(mediaSource, contentType));
}

SourceBufferPrivateMlx::SourceBufferPrivateMlx(MediaSourcePrivateMlx& mediaSource, const ContentType& contentType)
    : SourceBufferPrivate(mediaSource)
    , m_contentType(contentType)
    , m_logger(Logger::create(this))
    , m_logIdentifier(mediaSource.playerMlx() ? mediaSource.playerMlx()->nextLogIdentifier() : 0)
{
}

SourceBufferPrivateMlx::~SourceBufferPrivateMlx()
{
    if (m_demuxer)
        mlxweb_media_demuxer_destroy(m_demuxer);
}

MediaPlayerPrivateMlx* SourceBufferPrivateMlx::player() const
{
    RefPtr mediaSource = m_mediaSource.get();
    if (!mediaSource)
        return nullptr;
    return static_cast<MediaSourcePrivateMlx&>(*mediaSource).playerMlx();
}

// Where the next `moov` box starts behind the first one of the boxes at
// the start of `bytes`: the end when there is none, or none whose header
// is there.
static size_t nextInitialization(std::span<const uint8_t> bytes)
{
    size_t at = 0;
    while (bytes.size() - at >= 8) {
        auto header = bytes.subspan(at);
        uint64_t size = static_cast<uint64_t>(header[0]) << 24 | header[1] << 16 | header[2] << 8 | header[3];
        if (at && header[4] == 'm' && header[5] == 'o' && header[6] == 'o' && header[7] == 'v')
            return at;
        // (A 64-bit size, or up to the end: an `mdat`'s; the demuxer
        // reads it.)
        if (size < 8 || size > header.size())
            break;
        at += size;
    }
    return bytes.size();
}

Ref<MediaPromise> SourceBufferPrivateMlx::appendInternal(Ref<SharedBuffer>&& buffer)
{
    if (!m_demuxer)
        m_demuxer = mlxweb_media_demuxer_create();
    if (!m_demuxer)
        return MediaPromise::createAndReject(PlatformMediaError::MemoryError);
    m_pending.append(buffer->span());
    size_t consumed = 0;
    auto refuse = [&](const char* why, PlatformMediaError error) {
        if (mediaTrace())
            fprintf(stderr, "media: append of %zu bytes refused: %s (%s)\n", buffer->size(), why, m_contentType.raw().utf8().data());
        m_pending.clear();
        mlxweb_media_clear_samples(m_demuxer);
        return MediaPromise::createAndReject(error);
    };
    // The demuxer reads the samples with the tracks of the last `moov` it
    // was given: what comes before another one is taken before it.
    while (consumed < m_pending.size()) {
        auto rest = m_pending.subspan(consumed);
        auto part = rest.first(nextInitialization(rest));
        size_t used = 0;
        auto status = mlxweb_media_demuxer_parse(m_demuxer, part.data(), part.size(), &used);
        if (status != MLXWEB_MEDIA_OK && status != MLXWEB_MEDIA_NEED_MORE)
            return refuse(status == MLXWEB_MEDIA_CORRUPT ? "damaged data" : status == MLXWEB_MEDIA_UNSUPPORTED ? "not supported" : "no memory", status == MLXWEB_MEDIA_NO_MEMORY ? PlatformMediaError::MemoryError : PlatformMediaError::ParsingError);
        if (holdsInitialization(part.first(used)) && !processInitialization())
            return refuse("an initialization segment without an H.264, H.265 or AAC track", PlatformMediaError::ParsingError);
        // The samples' offsets count from the bytes parsed.
        bool taken = processSamples(part);
        mlxweb_media_clear_samples(m_demuxer);
        if (!taken)
            return refuse("samples without an initialization segment", PlatformMediaError::ParsingError);
        consumed += used;
        // A box cut short waits for the next append.
        if (used < part.size())
            break;
    }
    // (Copied: taken out in place, the memory of the largest append would
    // stay with the buffer.)
    if (consumed)
        m_pending = Vector<uint8_t>(m_pending.subspan(consumed));
    return MediaPromise::createAndResolve();
}

// Whether a `moov` box is among the whole boxes in `bytes`.
bool SourceBufferPrivateMlx::holdsInitialization(std::span<const uint8_t> bytes)
{
    while (bytes.size() >= 8) {
        if (bytes[4] == 'm' && bytes[5] == 'o' && bytes[6] == 'o' && bytes[7] == 'v')
            return true;
        uint64_t size = static_cast<uint64_t>(bytes[0]) << 24 | bytes[1] << 16 | bytes[2] << 8 | bytes[3];
        if (size < 8 || size > bytes.size())
            return false;
        bytes = bytes.subspan(size);
    }
    return false;
}

// The tracks of an initialization segment, to the player and to WebCore.
// The first one's keep their IDs in every later one (another quality,
// another size): only what their samples are decoded with changes, and
// that goes with the samples.
bool SourceBufferPrivateMlx::processInitialization()
{
    RefPtr player = this->player();
    if (!player)
        return false;
    size_t count = mlxweb_media_track_count(m_demuxer);
    InitializationSegment segment;
    MediaTime duration = MediaTime::zeroTime();
    auto before = std::exchange(m_tracks, { });
    for (size_t index = 0; index < count; ++index) {
        Track track;
        track.index = index;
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
        track.isVideo = track.configuration->codec != MLXWEB_MEDIA_AAC;
        size_t ofKind = 0;
        for (auto& other : m_tracks)
            ofKind += other.isVideo == track.isVideo;
        for (auto& old : before) {
            if (old.isVideo != track.isVideo || ofKind--)
                continue;
            track.id = old.id;
            // The same again (a player appends it before every seek's
            // segments): the decoder goes on.
            if (old.configuration->sameAs(*track.configuration))
                track.configuration = old.configuration;
            else if (mediaTrace())
                fprintf(stderr, "media: track %llu gets a new initialization segment: %dx%d\n", static_cast<unsigned long long>(track.id), static_cast<int>(track.configuration->size.width()), static_cast<int>(track.configuration->size.height()));
            break;
        }
        if (!track.id)
            track.id = player->allocateTrackID();
        if (track.isVideo) {
            InitializationSegment::VideoTrackInformation information;
            information.description = MediaDescriptionMlx::create(track.configuration->codec == MLXWEB_MEDIA_H265 ? "hvc1"_s : "avc1"_s, true);
            information.track = VideoTrackPrivateMlx::create(track.id, static_cast<int>(m_tracks.size()));
            segment.videoTracks.append(WTF::move(information));
        } else {
            InitializationSegment::AudioTrackInformation information;
            information.description = MediaDescriptionMlx::create("mp4a.40.2"_s, false);
            information.track = AudioTrackPrivateMlx::create(track.id, static_cast<int>(m_tracks.size()));
            segment.audioTracks.append(WTF::move(information));
        }
        m_tracks.append(WTF::move(track));
    }
    if (m_tracks.isEmpty())
        return false;
    for (auto& track : m_tracks) {
        if (!before.containsIf([&](auto& old) { return old.id == track.id; }))
            player->addSourceTrack(track.id, track.isVideo, Ref { *track.configuration });
    }
    // (Not known: without an end, until the page or the data says one.)
    segment.duration = duration > MediaTime::zeroTime() ? duration : MediaTime::positiveInfiniteTime();
    didReceiveInitializationSegment(WTF::move(segment));
    return true;
}

// The samples of the media segments parsed, each as a MediaSampleMlx
// with its bytes copied out of the segment.
bool SourceBufferPrivateMlx::processSamples(std::span<const uint8_t> bytes)
{
    size_t count = mlxweb_media_sample_count(m_demuxer);
    if (count && m_tracks.isEmpty())
        return false;
    for (size_t index = 0; index < count; ++index) {
        mlxweb_media_sample sample;
        if (!mlxweb_media_sample_at(m_demuxer, index, &sample))
            return false;
        const Track* track = nullptr;
        for (auto& candidate : m_tracks) {
            if (candidate.index == sample.track)
                track = &candidate;
        }
        if (!track)
            continue;
        // Not offset + size: that uint64 sum wraps for an offset near 2^64.
        if (sample.offset > bytes.size() || sample.size > bytes.size() - sample.offset)
            return false;
        MediaTime presentationTime(sample.pts - static_cast<int64_t>(track->editMediaTime), track->timescale);
        MediaTime decodeTime(static_cast<int64_t>(sample.dts) - static_cast<int64_t>(track->editMediaTime), track->timescale);
        MediaTime duration(static_cast<int64_t>(sample.duration), track->timescale);
        didReceiveSample(MediaSampleMlx::create(Vector<uint8_t>(bytes.subspan(sample.offset, sample.size)), presentationTime, decodeTime, duration, track->id, sample.sync, Ref { *track->configuration }));
    }
    return true;
}

void SourceBufferPrivateMlx::resetParserStateInternal()
{
    m_pending.clear();
    if (m_demuxer)
        mlxweb_media_clear_samples(m_demuxer);
}

void SourceBufferPrivateMlx::removedFromMediaSource()
{
    if (RefPtr player = this->player()) {
        for (auto& track : m_tracks)
            player->removeSourceTrack(track.id);
    }
    SourceBufferPrivate::removedFromMediaSource();
}

void SourceBufferPrivateMlx::flush(TrackID trackID)
{
    if (RefPtr player = this->player())
        player->flushTrack(trackID);
}

void SourceBufferPrivateMlx::enqueueSample(Ref<MediaSample>&& sample, TrackID trackID)
{
    if (RefPtr player = this->player())
        player->enqueueSample(Ref<MediaSampleMlx> { static_cast<MediaSampleMlx&>(sample.get()) }, trackID);
}

void SourceBufferPrivateMlx::allSamplesInTrackEnqueued(TrackID trackID)
{
    if (RefPtr player = this->player())
        player->setTrackEnded(trackID);
}

bool SourceBufferPrivateMlx::isReadyForMoreSamples(TrackID trackID)
{
    RefPtr player = this->player();
    return player && player->isReadyForMoreSamples(trackID);
}

void SourceBufferPrivateMlx::notifyClientWhenReadyForMoreSamples(TrackID trackID)
{
    if (RefPtr player = this->player())
        player->notifyWhenReadyForMoreSamples(trackID, *this);
}

void SourceBufferPrivateMlx::readyForMoreSamples(TrackID trackID)
{
    provideMediaData(trackID);
}

bool SourceBufferPrivateMlx::canSwitchToType(const ContentType& contentType)
{
    if (!MediaPlayerPrivateMlx::supportsContainer(contentType.containerType()))
        return false;
    for (auto& codec : contentType.codecs()) {
        if (!MediaPlayerPrivateMlx::supportsCodec(codec))
            return false;
    }
    return true;
}

} // namespace WebCore

#endif
