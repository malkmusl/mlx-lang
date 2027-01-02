// ResourceRequestBase.cpp with WebCore's memory cache apart for each site
// that asks for it (ENABLE_CACHE_PARTITIONING, which this file alone reads):
// what a page that is protected from being followed loads (MlxPrivacy.h sets
// its storage blocking policy) is its site's, and how soon an embedded
// script has a picture does not tell it where else that was seen.
#include "config.h"

#undef ENABLE_CACHE_PARTITIONING
#define ENABLE_CACHE_PARTITIONING 1
#include "platform/network/ResourceRequestBase.cpp"
