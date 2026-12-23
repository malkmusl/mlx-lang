// WebKit's ViewTransition.cpp (dom), compiled as it is, but for the pictures
// it takes of the page (the old state of each element, and of the page
// whole): on a page that is painted dark (PORT.md, "Forced dark mode") they
// are taken dark. A page's script cannot read them; it would see a flash of
// the light page fade into the dark one.
//
// `layer()->paint(buffer->context(), paintRect, ...)`, the one painting in
// the file, goes into an MlxDarkSnapshot of LAYERRENDERER that lives as long
// as the call. lists/webcore-mlx-skipped.txt keeps the file out of the
// unified sources.
#include "config.h"
#include "ViewTransition.h"

// What names a function `paint`, before the macro.
#include "CSSFunctionValue.h"
#include "ContainerNodeInlines.h"
#include "ElementInlines.h"
#include "FrameSnapshotting.h"
#include "RenderBoxInlines.h"
#include "RenderElementInlines.h"
#include "RenderFragmentedFlow.h"
#include "RenderInline.h"
#include "RenderLayer.h"
#include "RenderLayerModelObject.h"
#include "RenderObjectInlines.h"
#include "RenderView.h"
#include "RenderViewTransitionCapture.h"
#include "StyleResolver.h"
#include "Styleable.h"
#include "port/platform/graphics/mlx/MlxDarkMode.h"

#define paint(context, rect, ...) paint(MlxDarkSnapshot(context, layerRenderer.get(), rect), rect, __VA_ARGS__)

#include "dom/ViewTransition.cpp"
