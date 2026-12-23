// The Mlx port's media engine (PORT.md, "Media"): MP4 files and Media
// Source Extensions segments read by std.mp4, AAC-LC decoded by std.aac
// and played on MLX Audio through std.audio, H.264 and H.265 pictures
// ordered by std.h264 and std.h265 and decoded by the GPU's video
// decoder through std.gpu.video (Vulkan video) or by the CPU's
// (std.h264.decode, std.h265.decode), all through libmlxwebport.so
// (port/mlx/media.mlx).
//
// A file is loaded whole through the player's resource loader, then its
// tracks' samples come from the demuxer in order; a media source's
// samples come from its SourceBufferPrivateMlx through enqueueSample().
// Either way a sample carries what it is decoded with, so that another
// quality (a new initialization segment) begins with its own first
// sample.
//
// Two threads do the work. The sound's decodes the next audio sample and
// hands it to MLX Audio, which paces it; what was heard of it is the
// clock that the pictures follow and currentTime() reports, and the
// clock stands when no sound is left to play. Without sound (no audio
// track, or it ended) the clock is the monotonic time. The picture's
// thread decodes the samples ahead of the clock and hands each picture
// to the layer at its time; it leaves out pictures that come too late,
// but never stops showing some. A seek bumps the streams' generation:
// each thread lets go of what it has and starts its decoder anew; the
// first picture after it is shown at once, paused or not, and the sound
// waits for it.
//
// A player that does not play keeps its threads, its decoder, its
// pictures and its stream on MLX Audio, to go on at once. Only a few
// players of the process do (idleLimit): the ones that stand longest give
// all of it back (park) and get it again when they play or are sought. A
// page with many videos would hold a decoder each otherwise, and so would
// every video a page has dropped whose element is not collected.
#pragma once

#if ENABLE(VIDEO)

#include "MediaPlayerPrivate.h"
#include "PlatformTimeRanges.h"
#include "VideoFrameMetadata.h"
#include "VideoPlaybackQualityMetrics.h"
#include <wtf/Condition.h>
#include <wtf/Deque.h>
#include <wtf/HashMap.h>
#include <wtf/Logger.h>
#include <wtf/Lock.h>
#include <wtf/ThreadSafeRefCounted.h>
#include <wtf/Threading.h>
#include <wtf/WeakPtr.h>

namespace WebCore {

class CoordinatedPlatformLayerBufferProxy;
class MediaSampleMlx;
class MediaTrackConfigurationMlx;
class NativeImage;
class MediaSourcePrivateMlx;
class MlxMediaResourceClient;
class PlatformMediaResource;
class PlatformMediaResourceLoader;
class SourceBufferPrivateMlx;

// The configuration of a demuxer's track (port/mlx/media.mlx's), null
// when it is none the player plays.
RefPtr<MediaTrackConfigurationMlx> mediaTrackConfiguration(size_t demuxer, size_t index);

// (MediaPlayerPrivateInterface is an AbstractRefCounted: the player
// counts its references itself, destroyed on the main thread, as the
// GStreamer player does.)
class MediaPlayerPrivateMlx final : public MediaPlayerPrivateInterface, public CanMakeWeakPtr<MediaPlayerPrivateMlx>, public ThreadSafeRefCounted<MediaPlayerPrivateMlx, WTF::DestructionThread::Main> {
    WTF_MAKE_TZONE_ALLOCATED(MediaPlayerPrivateMlx);
public:
    void ref() const final { ThreadSafeRefCounted::ref(); }
    void deref() const final { ThreadSafeRefCounted::deref(); }

    static void registerMediaEngine(MediaEngineRegistrar);
    // What navigator.mediaCapabilities answers for a video's decoding.
    static void registerMediaCapabilities();
    static bool supportsContainer(const String& containerType);
    static bool supportsCodec(const String& codec);

    explicit MediaPlayerPrivateMlx(MediaPlayer*);
    ~MediaPlayerPrivateMlx();

    // What the loader of a file tells.
    void didReceiveData(std::span<const uint8_t>);
    void didFinishLoading();
    void didFailLoading();

#if ENABLE(MEDIA_SOURCE)
    // What a media source's buffers tell.
    void enqueueSample(Ref<MediaSampleMlx>&&, TrackID);
    void flushTrack(TrackID);
    bool isReadyForMoreSamples(TrackID);
    void setTrackEnded(TrackID);
    void mediaSourceDurationChanged();
    void mediaSourceBufferedChanged();
    void notifyWhenReadyForMoreSamples(TrackID, SourceBufferPrivateMlx&);
    // A track of a source buffer's initialization segment: the player
    // plays the first video and the first audio track it is given, until
    // their source buffer goes. What a track's samples are decoded with
    // comes with each sample.
    TrackID allocateTrackID() { return ++m_lastTrackID; }
    void addSourceTrack(TrackID, bool isVideo, Ref<MediaTrackConfigurationMlx>&&);
    void removeSourceTrack(TrackID);
    const Logger& logger() const;
    uint64_t nextLogIdentifier() { return ++m_lastLogIdentifier; }
#endif

private:
    // MediaPlayerPrivateInterface.
    constexpr MediaPlayerType mediaPlayerType() const final { return MediaPlayerType::GStreamer; }
    void load(const String&) final;
    void load(const URL&, const LoadOptions&) final;
#if ENABLE(MEDIA_SOURCE)
    void load(const URL&, const LoadOptions&, MediaSourcePrivateClient&) final;
    void readyStateFromMediaSourceChanged() final;
    void characteristicsFromMediaSourceChanged() final;
    void mediaSourceHasRetrievedAllData() final;
    void notifyActiveSourceBuffersChanged() final;
#endif
#if ENABLE(MEDIA_STREAM)
    void load(MediaStreamPrivate&) final { }
#endif
    void cancelLoad() final;
    void prepareToPlay() final { }
    PlatformLayer* platformLayer() const final;
    void play() final;
    void pause() final;
    FloatSize naturalSize() const final { return m_naturalSize; }
    bool hasVideo() const final;
    bool hasAudio() const final;
    void setPageIsVisible(bool) final;
    MediaTime duration() const final;
    MediaTime currentTime() const final;
    Ref<MediaTimePromise> seekToTarget(const SeekTarget&) final;
    bool paused() const final;
    void setRate(float) final;
    double rate() const final;
    void setVolume(float) final;
    void setMuted(bool) final;
    MediaPlayer::NetworkState networkState() const final { return m_networkState; }
    MediaPlayer::ReadyState readyState() const final { return m_readyState; }
    MediaTime maxTimeSeekable() const final;
    const PlatformTimeRanges& buffered() const final { return m_buffered; }
    unsigned long long totalBytes() const final { return m_fileBytes.size(); }
    bool didLoadingProgress() const final;
    void paint(GraphicsContext&, const FloatRect&) final;
    DestinationColorSpace colorSpace() final;
    bool supportsAcceleratedRendering() const final { return true; }
    MediaPlayer::MovieLoadType movieLoadType() const final { return m_mediaSource ? MediaPlayer::MovieLoadType::StoredStream : MediaPlayer::MovieLoadType::Download; }
    String engineDescription() const final { return "Mlx"_s; }
    bool ended() const final { return m_ended; }
    unsigned decodedFrameCount() const final { return m_shownFrames.load(); }
    unsigned droppedFrameCount() const final { return m_droppedFrames.load(); }
    std::optional<VideoPlaybackQualityMetrics> videoPlaybackQualityMetrics() final;
    std::optional<VideoFrameMetadata> videoFrameMetadata() final;
    bool supportsProgressMonitoring() const final { return !m_mediaSource; }

    // A track of the movie: the demuxer's index (a file) or the ID its
    // samples come with (a media source), and what decodes it.
    struct Track {
        size_t index { 0 };
        TrackID id { 0 };
        uint32_t timescale { 1 };
        uint64_t editMediaTime { 0 };
        RefPtr<MediaTrackConfigurationMlx> configuration;
    };

    // What the sound's thread or the picture's plays (m_lock's).
    struct Stream {
        std::optional<Track> track;
        // Bumped by a seek and by every flush: what was taken before is
        // not shown (heard) any more, and the decoder starts anew.
        unsigned generation { 0 };
        // The end of the sound handed to the server, or of the last
        // picture taken: the clock never runs past it (clockLimit).
        MediaTime end { MediaTime::invalidTime() };
        // No sample is left and the last one was played.
        bool ended { false };
    };

    class AudioOpening;
    struct AudioDecoding;
    struct VideoDecoding;
    struct Frame;

    void fileLoaded();
    void setNetworkState(MediaPlayer::NetworkState);
    void setReadyState(MediaPlayer::ReadyState);

    // The clock and the threads' state, m_lock held.
    MediaTime clockTime() const WTF_REQUIRES_LOCK(m_lock);
    MediaTime clockLimit() const WTF_REQUIRES_LOCK(m_lock);
    bool audioLeads() const WTF_REQUIRES_LOCK(m_lock);
    void startClock(const MediaTime&, MonotonicTime since) WTF_REQUIRES_LOCK(m_lock);
    void stopClock() WTF_REQUIRES_LOCK(m_lock);
    void extend(Stream&, const MediaTime&) WTF_REQUIRES_LOCK(m_lock);
    void restart(Stream&, bool keepEnd) WTF_REQUIRES_LOCK(m_lock);
    void goTo(const MediaTime&) WTF_REQUIRES_LOCK(m_lock);
    void firstFrameDone() WTF_REQUIRES_LOCK(m_lock);
    bool waitForClock(const MediaTime&, const Stream&, unsigned generation) WTF_REQUIRES_LOCK(m_lock);
    RefPtr<MediaSampleMlx> nextSample(Stream&, bool& ended) WTF_REQUIRES_LOCK(m_lock);

    RefPtr<MediaSampleMlx> takeSample(Stream&, unsigned& generation, bool& ended);
    void streamEnded(Stream&, unsigned generation);
    void startThreads();
    void stopThreads();
    void checkEnded();

    // The players that do not play (the main thread's).
    static Vector<MediaPlayerPrivateMlx*>& idlePlayers();
    static void parkIdlePlayers();
    void becomeIdle();
    bool canPark() const;
    void park();
    void unpark();

    void audioLoop();
    void playAudioSample(AudioDecoding&, MediaSampleMlx&);
    void openAudioOutput(AudioDecoding&);
    void giveAudio(AudioDecoding&, std::span<const float>);
    void writeAudio(AudioDecoding&, const MediaTime&, std::span<const float>);

    void videoLoop();
    void decodeVideoSample(VideoDecoding&, Ref<MediaSampleMlx>&&);
    bool decodePicture(VideoDecoding&, MediaSampleMlx&, bool display);
    bool skipLateSample(VideoDecoding&, MediaSampleMlx&);
    void openVideoDecoder(VideoDecoding&);
    void traceVideoDecoder(VideoDecoding&);
    void useCPUVideoDecoder(VideoDecoding&);
    void configureVideo(VideoDecoding&, MediaTrackConfigurationMlx&);
    void discardFrames(VideoDecoding&);
    void presentDueFrames(VideoDecoding&);
    void presentFrame(VideoDecoding&, uint32_t slot, const Frame&);
    void show(VideoDecoding&, Ref<NativeImage>&&, const Frame&);
    void presentLastFrame(VideoDecoding&);
    void presentBlack(VideoDecoding&);
    void traceFrames(VideoDecoding&);

    // (Gone before this player when a task of the main thread holds this
    // one, or a thread that ends.)
    ThreadSafeWeakPtr<MediaPlayer> m_player;
    // Made on the main thread, copied by the others.
    WeakPtr<MediaPlayerPrivateMlx> m_weakThis;
    const Ref<const Logger> m_logger;
    MediaPlayer::NetworkState m_networkState { MediaPlayer::NetworkState::Empty };
    MediaPlayer::ReadyState m_readyState { MediaPlayer::ReadyState::HaveNothing };
    PlatformTimeRanges m_buffered;
    FloatSize m_naturalSize;
    MediaTime m_duration { MediaTime::invalidTime() };
    bool m_ended { false };
    float m_volume { 1 };
    bool m_muted { false };
    mutable bool m_loadingProgressed { false };

    // The file (a plain load): its bytes as they come, parsed when all are
    // there.
    RefPtr<PlatformMediaResourceLoader> m_loader;
    RefPtr<PlatformMediaResource> m_resource;
    RefPtr<MlxMediaResourceClient> m_resourceClient;
    Vector<uint8_t> m_fileBytes;
    bool m_fileParsed { false };

    // One lock for what the main thread and the two threads share, one
    // condition for every change of it. The decoders are their thread's
    // alone (AudioDecoding, VideoDecoding on its stack).
    mutable Lock m_lock;
    Condition m_condition;
    RefPtr<Thread> m_audioThread;
    RefPtr<Thread> m_videoThread;
    bool m_threadsShouldExit WTF_GUARDED_BY_LOCK(m_lock) { false };
    // The threads were told to end and have not been waited for (park).
    bool m_parked { false };
    // The demuxer (port/mlx/media.mlx's) of a file.
    size_t m_demuxer WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    Stream m_audio WTF_GUARDED_BY_LOCK(m_lock);
    Stream m_video WTF_GUARDED_BY_LOCK(m_lock);
    bool m_playing WTF_GUARDED_BY_LOCK(m_lock) { false };
    double m_rate WTF_GUARDED_BY_LOCK(m_lock) { 1 };
    // The clock: the media time at m_clockSince; it stands while it does
    // not run, and at clockLimit().
    MediaTime m_clockBase WTF_GUARDED_BY_LOCK(m_lock) { MediaTime::zeroTime() };
    MonotonicTime m_clockSince WTF_GUARDED_BY_LOCK(m_lock);
    bool m_clockRunning WTF_GUARDED_BY_LOCK(m_lock) { false };
    // play() was called: the next sound starts the clock anew (the
    // server played what it had when the player paused).
    bool m_resumed WTF_GUARDED_BY_LOCK(m_lock) { false };
    // The next picture is shown at once, paused or not (the first one of
    // a video and the first one after a seek), and the sound waits for it.
    bool m_showFrame WTF_GUARDED_BY_LOCK(m_lock) { true };
    // Nothing that ends before it is shown or heard: the seek's target.
    MediaTime m_displayFrom WTF_GUARDED_BY_LOCK(m_lock) { MediaTime::zeroTime() };
    // A media source's seek waits for its target to be buffered.
    bool m_waitingForTarget WTF_GUARDED_BY_LOCK(m_lock) { false };
    unsigned m_seeks { 0 };

#if ENABLE(MEDIA_SOURCE)
    RefPtr<MediaSourcePrivateMlx> m_mediaSource;
    // The samples enqueued per track, in decoding order, taken by the
    // threads.
    struct Queue {
        Deque<Ref<MediaSampleMlx>> samples;
        bool ended { false };
        WeakPtr<SourceBufferPrivateMlx> waiting;
    };
    HashMap<TrackID, Queue> m_queues WTF_GUARDED_BY_LOCK(m_lock);
#endif

    // The volume of the sound's stream, in 1/65536.
    std::atomic<uint32_t> m_streamVolume { 65536 };
    std::atomic<bool> m_pageVisible { true };

    Lock m_frameLock;
    RefPtr<NativeImage> m_lastFrame WTF_GUARDED_BY_LOCK(m_frameLock);
    MediaTime m_lastFrameTime WTF_GUARDED_BY_LOCK(m_frameLock);
    RefPtr<CoordinatedPlatformLayerBufferProxy> m_layerProxy;
    // Pictures shown, not shown because they came too late (decoded or
    // not), and not decoded because their data was broken.
    std::atomic<unsigned> m_shownFrames { 0 };
    std::atomic<unsigned> m_droppedFrames { 0 };
    std::atomic<unsigned> m_corruptedFrames { 0 };
    unsigned m_reportedFrames { 0 };
    TrackID m_lastTrackID { 0 };
    uint64_t m_lastLogIdentifier { 0 };
};

} // namespace WebCore

#endif // ENABLE(VIDEO)
