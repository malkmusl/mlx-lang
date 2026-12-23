// What the port's Skia routines take of WebCore's config.h, for the test
// here, which compiles them with Skia's own flags and without WebCore.
#pragma once

#define USE(FEATURE) 1
#define WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#define WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
