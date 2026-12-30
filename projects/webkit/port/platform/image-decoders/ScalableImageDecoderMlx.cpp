// WebKit's ScalableImageDecoder.cpp, with whose create the decoder for a
// file begins, with the port's GIFImageDecoder (std.gif's) for WebKit's.
//
// The port's PNG, JPEG and WebP decoders are found in place of WebKit's as
// the directories of those are not on the list the compiler looks through.
// That of the GIF decoder is on it, and taking it off gives every source of
// WebCore another command: its header is read here first instead, under a
// name that nothing uses, and what follows finds the port's.
#include "config.h"

#define GIFImageDecoder WebKitGIFImageDecoder
#include "platform/image-decoders/gif/GIFImageDecoder.h"
#undef GIFImageDecoder

#include "port/platform/image-decoders/GIFImageDecoder.h"

#include "platform/image-decoders/ScalableImageDecoder.cpp"
