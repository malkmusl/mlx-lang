// The profile of the Mlx port's embedding (MlxProfile.h).
#include "config.h"
#include "MlxProfile.h"

#include "CookieJar.h"
#include "CryptoClient.h"
#include "CryptoKey.h"
#include "MediaPlayerPrivateMlx.h"
#include "MemoryCache.h"
#include "MemoryRelease.h"
#include "SerializedCryptoKeyWrap.h"
#include "SerializedScriptValue.h"
#include "WrappedCryptoKey.h"
#include "MlxIndexedDB.h"
#include "MlxDownloads.h"
#include "MlxNetwork.h"
#include "MlxStorage.h"
#include "MlxWebSocket.h"
#include "PageConfiguration.h"
#include "PlatformMediaSessionManager.h"
#include "SocketProvider.h"
#include "port/MlxWebPort.h"
#include <wtf/FileSystem.h>
#include <wtf/MemoryPressureHandler.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RAMSize.h>
#include <wtf/text/CString.h>

namespace WebCore {

namespace MlxProfile {

struct Profile {
    String data;
    String cache;
    RefPtr<MlxStorageNamespaceProvider> storage;
    RefPtr<MlxDatabaseProvider> databases;
};

static Profile& profile()
{
    static NeverDestroyed<Profile> profile;
    return profile;
}

static String under(const String& directory, ASCIILiteral name)
{
    return directory.isEmpty() ? String() : FileSystem::pathByAppendingComponent(directory, String(name));
}

// How much of the pages' files and of what was made of them (decoded
// pictures above all) is kept in memory, as WebKit2 has it for a browser
// (Shared/CacheModel.cpp); WebCore's own 8 MB are less than one large
// picture. Beyond it, and when the process has grown large, what is not
// on the screen goes first: a picture is decoded again when it is shown
// again.
static void boundMemory()
{
    static bool done;
    if (std::exchange(done, true))
        return;
    uint64_t memory = ramSize() / MB;
    unsigned capacity = 16 * MB;
    if (memory >= 2048)
        capacity = 128 * MB;
    else if (memory >= 1536)
        capacity = 96 * MB;
    else if (memory >= 1024)
        capacity = 64 * MB;
    else if (memory >= 512)
        capacity = 32 * MB;
    auto& cache = MemoryCache::singleton();
    cache.setCapacities(capacity / 4, capacity / 2, capacity);
    cache.setDeadDecodedDataDeletionInterval(60_s);

    auto& pressure = MemoryPressureHandler::singleton();
    pressure.setLowMemoryHandler([](Critical critical, Synchronous synchronous) {
        releaseMemory(critical, synchronous);
    });
    // (All the tabs are this one process's: half of a large machine's
    // memory is what WebKit2's rules for one tab's process are held to.
    // Those also end the process of a tab that stays above 3 GB. This one
    // is the whole browser, so it never ends itself: the limit for that,
    // which stands where none is given, is beyond any machine's memory.)
    static constexpr double beyondAnyMemory = 1 << 20;
    pressure.setConfiguration(MemoryPressureHandler::Configuration(std::max<uint64_t>(std::min<uint64_t>(3 * GB, ramSize()), ramSize() / 2), 0.33, 0.5, beyondAnyMemory, 30_s));
    pressure.setShouldUsePeriodicMemoryMonitor(true);
    pressure.install();

    // The machine's own shortage, whoever takes the memory (WebKit2's
    // MemoryPressureMonitor: from 90 of 100 in use, from 95 all that can
    // go).
    static NeverDestroyed<RunLoop::Timer> shortage(RunLoop::mainSingleton(), "MlxProfile::MemoryTimer"_s, [] {
        auto left = mlxweb_memory_left();
        if (left < 10)
            MemoryPressureHandler::singleton().triggerMemoryPressureEvent(left < 5);
    });
    shortage->startRepeating(5_s);
}

void open(const String& dataDirectory, const String& cacheDirectory)
{
    boundMemory();
    auto& p = profile();
    p.data = dataDirectory;
    p.cache = cacheDirectory;
    if (!p.data.isEmpty())
        FileSystem::makeAllDirectories(p.data);
    if (!p.cache.isEmpty())
        FileSystem::makeAllDirectories(p.cache);
    p.storage = MlxStorageNamespaceProvider::create(under(p.data, "LocalStorage"_s));
    p.databases = MlxDatabaseProvider::create(under(p.data, "IndexedDB"_s));
    // What navigator.mediaCapabilities answers, before the first media
    // element registers the media engine.
    MediaPlayerPrivateMlx::registerMediaCapabilities();
    // The downloads' list (MlxDownloads: a restart finds it).
    if (!p.data.isEmpty())
        MlxDownloads::openDatabase(under(p.data, "downloads.sqlite"_s));
    // The network's: the cookies and the HTTP cache (on the network queue,
    // which every call of the Mlx side's network functions runs on).
    auto cookies = under(p.data, "cookies.sqlite"_s).utf8();
    auto http = under(p.cache, "http"_s).utf8();
    MlxNetwork::queue().dispatchSync([&] {
        mlxweb_profile_open(cookies.data(), http.data());
    });
}

const String& dataDirectory()
{
    return profile().data;
}

const String& cacheDirectory()
{
    return profile().cache;
}

// CryptoKeys kept in IndexedDB and passed by postMessage: serialized and
// wrapped as WebKit2's UI process does it (WebPageProxy's
// serializeAndWrapCryptoKey and unwrapCryptoKey) with the port's master
// key (crypto/mlx's SerializedCryptoKeyWrap functions), in the process.
class MlxCryptoClient final : public CryptoClient {
public:
    std::optional<Vector<uint8_t>> serializeAndWrapCryptoKey(CryptoKeyData&& keyData) const final
    {
        RefPtr key = CryptoKey::create(WTF::move(keyData));
        if (!key || !key->isValid())
            return std::nullopt;
        auto serialized = SerializedScriptValue::serializeCryptoKey(*key);
        auto masterKey = defaultWebCryptoMasterKey();
        Vector<uint8_t> wrapped;
        if (!masterKey || !wrapSerializedCryptoKey(*masterKey, serialized, wrapped))
            return std::nullopt;
        return wrapped;
    }

    std::optional<Vector<uint8_t>> unwrapCryptoKey(const Vector<uint8_t>& wrappedKey) const final
    {
        auto wrapped = readSerializedCryptoKey(wrappedKey);
        auto masterKey = defaultWebCryptoMasterKey();
        if (!wrapped || !masterKey)
            return std::nullopt;
        return WebCore::unwrapCryptoKey(*masterKey, *wrapped);
    }
};

// The manager of the pages' media sessions, WebCore's own but for one
// function. MediaSessionManagerInterface::sessionWillEndPlayback orders a
// copy of the sessions (`auto sessions = this->sessions();`), which
// changes nothing; mlx-cc makes that copy of the bytes alone, without
// WeakListHashSet's copy constructor, as the class template's instance is
// not complete there, and the walk over it never meets its end: with two
// videos playing, the first to pause or to end was a crash (signal 11).
// Nothing is what it does here too. To be taken out once mlx-cc is right.
class MlxMediaSessionManager final : public PlatformMediaSessionManager {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxMediaSessionManager);
public:
    static Ref<MlxMediaSessionManager> create(PageIdentifier identifier) { return adoptRef(*new MlxMediaSessionManager(identifier)); }

private:
    explicit MlxMediaSessionManager(PageIdentifier identifier)
        : PlatformMediaSessionManager(identifier)
    {
    }

    void sessionWillEndPlayback(PlatformMediaSessionInterface&, DelayCallingUpdateNowPlaying) final { }
};

void configure(PageConfiguration& configuration)
{
    auto& p = profile();
    if (!p.storage)
        open(String(), String());
    // The page's identity, which WebCore finds a page's media session
    // manager by (Page::mediaSessionManager): without one a script's
    // play(), and the controls' play button, do nothing at all, with no
    // promise settled (only the autoplay attribute plays).
    if (!configuration.identifier)
        configuration.identifier = PageIdentifier::generate();
    // (One for all pages, as WebCore makes it.)
    configuration.mediaSessionManagerFactory = [](PageIdentifier identifier) -> RefPtr<MediaSessionManagerInterface> {
        static NeverDestroyed<RefPtr<MlxMediaSessionManager>> manager;
        if (!manager.get()) {
            manager.get() = MlxMediaSessionManager::create(identifier);
            manager.get()->resetRestrictions();
        }
        return manager.get();
    };
    configuration.cookieJar = MlxNetwork::cookieJar();
    configuration.socketProvider = MlxWebSocket::socketProvider();
    configuration.storageNamespaceProvider = p.storage;
    configuration.databaseProvider = p.databases;
    configuration.cryptoClient = makeUniqueRef<MlxCryptoClient>();
}

void pageOpened(Page& opener, Page& page)
{
    if (auto& storage = profile().storage)
        storage->cloneSessionStorageNamespaceForPage(opener, page);
}

void pageClosed(Page& page)
{
    if (auto& storage = profile().storage)
        storage->pageClosed(page);
}

void close()
{
    auto& p = profile();
    if (p.storage)
        p.storage->flush();
    if (p.databases)
        p.databases->flush();
    MlxNetwork::queue().dispatchSync([] {
        mlxweb_profile_close();
    });
}

} // namespace MlxProfile

} // namespace WebCore
