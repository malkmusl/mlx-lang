// ResourceRequestBase.cpp with WebCore's memory cache apart for each page's
// site (ENABLE_CACHE_PARTITIONING, which this file alone reads): how soon an
// embedded script has a picture does not tell it where else that was seen.
// (For every page: MlxChromeClient's configure asks for it.)
#include "config.h"

#undef ENABLE_CACHE_PARTITIONING
#define ENABLE_CACHE_PARTITIONING 1
#include "platform/network/ResourceRequestBase.cpp"
