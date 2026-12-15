#ifndef FLUTTER_PLUGIN_CLIPFORGE_COLOR_CONVERT_H_
#define FLUTTER_PLUGIN_CLIPFORGE_COLOR_CONVERT_H_

#include <cstdint>

namespace clipforge {

// Converts premultiplied RGBA (opaque frames, as the renderer produces) to
// NV12 with BT.709 limited-range coefficients. Each 2x2 block of pixels
// shares one chroma sample, taken from the block's average colour.
//
// `width` and `height` must be even. `y` receives width*height bytes and
// `uv` receives width*height/2 bytes.
void RgbaToNv12(const uint8_t* rgba, int width, int height, uint8_t* y,
                uint8_t* uv);

}  // namespace clipforge

#endif  // FLUTTER_PLUGIN_CLIPFORGE_COLOR_CONVERT_H_
