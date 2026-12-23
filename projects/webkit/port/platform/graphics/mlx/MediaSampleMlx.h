// The media samples, tracks and descriptions of the Mlx port's media
// player (MediaPlayerPrivateMlx): a sample is its bytes (one MP4 sample:
// an AAC block, an AVC access unit of length-prefixed NAL units) with its
// times in the track's timescale, and the configuration (the
// initialization segment's codec data) it is decoded with, so that a
// new one in the middle of a stream (another quality) takes effect with
// its own first sample; a track is an MP4 track, its ID the player's; a
// description is the codec ("avc1", "mp4a.40.2") and whether it is sound
// or video.
#pragma once

#if ENABLE(VIDEO)

#include "AudioTrackPrivate.h"
#include "FloatSize.h"
#include "MediaDescription.h"
#include "MediaSample.h"
#include "VideoTrackPrivate.h"
#include <wtf/ThreadSafeRefCounted.h>
#include <wtf/Vector.h>
#include <wtf/text/WTFString.h>

namespace WebCore {

// What a decoder needs to know of a track before its samples: made once
// for each initialization segment (or file), never changed after.
class MediaTrackConfigurationMlx final : public ThreadSafeRefCounted<MediaTrackConfigurationMlx> {
public:
    static Ref<MediaTrackConfigurationMlx> create() { return adoptRef(*new MediaTrackConfigurationMlx); }

    // MLXWEB_MEDIA_H264, _H265 or _AAC.
    uint32_t codec { 0 };
    // The bytes of length before each NAL unit of a video sample.
    uint32_t nalLengthSize { 4 };
    // The SPSs and PPSs (and VPSs) of a video track.
    Vector<Vector<uint8_t>> parameterSets;
    // The AudioSpecificConfig of an AAC track.
    Vector<uint8_t> audioConfig;
    FloatSize size;

    bool sameAs(const MediaTrackConfigurationMlx& other) const
    {
        return codec == other.codec && nalLengthSize == other.nalLengthSize && size == other.size && audioConfig == other.audioConfig && parameterSets == other.parameterSets;
    }

private:
    MediaTrackConfigurationMlx() = default;
};

class MediaSampleMlx final : public MediaSample {
public:
    static Ref<MediaSampleMlx> create(Vector<uint8_t>&& bytes, const MediaTime& presentationTime, const MediaTime& decodeTime, const MediaTime& duration, TrackID trackID, bool isSync, Ref<MediaTrackConfigurationMlx>&& configuration)
    {
        return adoptRef(*new MediaSampleMlx(WTF::move(bytes), presentationTime, decodeTime, duration, trackID, isSync, WTF::move(configuration)));
    }

    const Vector<uint8_t>& bytes() const { return m_bytes; }
    MediaTrackConfigurationMlx& configuration() const { return m_configuration.get(); }

    MediaTime presentationTime() const final { return m_presentationTime; }
    MediaTime decodeTime() const final { return m_decodeTime; }
    MediaTime duration() const final { return m_duration; }
    TrackID trackID() const final { return m_trackID; }
    size_t sizeInBytes() const final { return m_bytes.size(); }
    FloatSize presentationSize() const final { return m_configuration->size; }
    void offsetTimestampsBy(const MediaTime& offset) final
    {
        m_presentationTime += offset;
        m_decodeTime += offset;
    }
    void setTimestamps(const MediaTime& presentationTime, const MediaTime& decodeTime) final
    {
        m_presentationTime = presentationTime;
        m_decodeTime = decodeTime;
    }
    Ref<MediaSample> createNonDisplayingCopy() const final
    {
        auto copy = create(Vector<uint8_t>(m_bytes), m_presentationTime, m_decodeTime, m_duration, m_trackID, m_isSync, m_configuration.copyRef());
        copy->m_isNonDisplaying = true;
        return copy;
    }
    SampleFlags flags() const final
    {
        unsigned flags = None;
        if (m_isSync)
            flags |= IsSync;
        if (m_isNonDisplaying)
            flags |= IsNonDisplaying;
        return static_cast<SampleFlags>(flags);
    }
    PlatformSample platformSample() const final { return PlatformSample { static_cast<const MockSampleBox*>(nullptr) }; }
    Type type() const final { return Type::None; }
    void dump(PrintStream& out) const final
    {
        out.print("{PTS(", m_presentationTime, "), DTS(", m_decodeTime, "), duration(", m_duration, "), ", m_bytes.size(), " bytes}");
    }

private:
    MediaSampleMlx(Vector<uint8_t>&& bytes, const MediaTime& presentationTime, const MediaTime& decodeTime, const MediaTime& duration, TrackID trackID, bool isSync, Ref<MediaTrackConfigurationMlx>&& configuration)
        : m_bytes(WTF::move(bytes))
        , m_presentationTime(presentationTime)
        , m_decodeTime(decodeTime)
        , m_duration(duration)
        , m_trackID(trackID)
        , m_isSync(isSync)
        , m_configuration(WTF::move(configuration))
    {
    }

    Vector<uint8_t> m_bytes;
    MediaTime m_presentationTime;
    MediaTime m_decodeTime;
    MediaTime m_duration;
    TrackID m_trackID { 0 };
    bool m_isSync { false };
    bool m_isNonDisplaying { false };
    const Ref<MediaTrackConfigurationMlx> m_configuration;
};

class AudioTrackPrivateMlx final : public AudioTrackPrivate {
public:
    static Ref<AudioTrackPrivateMlx> create(TrackID id, int index) { return adoptRef(*new AudioTrackPrivateMlx(id, index)); }
    TrackID id() const final { return m_id; }
    int trackIndex() const final { return m_index; }
    Kind kind() const final { return Kind::Main; }

private:
    AudioTrackPrivateMlx(TrackID id, int index)
        : m_id(id)
        , m_index(index)
    {
    }
    TrackID m_id;
    int m_index;
};

class VideoTrackPrivateMlx final : public VideoTrackPrivate {
public:
    static Ref<VideoTrackPrivateMlx> create(TrackID id, int index) { return adoptRef(*new VideoTrackPrivateMlx(id, index)); }
    TrackID id() const final { return m_id; }
    int trackIndex() const final { return m_index; }
    Kind kind() const final { return Kind::Main; }

private:
    VideoTrackPrivateMlx(TrackID id, int index)
        : m_id(id)
        , m_index(index)
    {
    }
    TrackID m_id;
    int m_index;
};

class MediaDescriptionMlx final : public MediaDescription {
public:
    static Ref<MediaDescriptionMlx> create(String&& codec, bool isVideo) { return adoptRef(*new MediaDescriptionMlx(WTF::move(codec), isVideo)); }
    bool isVideo() const final { return m_isVideo; }
    bool isAudio() const final { return !m_isVideo; }
    bool isText() const final { return false; }

private:
    MediaDescriptionMlx(String&& codec, bool isVideo)
        : MediaDescription(WTF::move(codec))
        , m_isVideo(isVideo)
    {
    }
    bool m_isVideo;
};

} // namespace WebCore

#endif // ENABLE(VIDEO)
