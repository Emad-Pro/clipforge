#include "color_convert.h"

// The conversion runs once per pixel of every frame; keep it fast even in
// debug builds of the app.
#pragma optimize("gt", on)

namespace frameforge {

namespace {

// BT.709, limited range, as 16.16 fixed point.
constexpr int kYR = 11966;   // 0.18259 * 65536
constexpr int kYG = 40254;   // 0.61423 * 65536
constexpr int kYB = 4064;    // 0.06201 * 65536
constexpr int kUR = -6596;   // -0.10064 * 65536
constexpr int kUG = -22189;  // -0.33857 * 65536
constexpr int kUB = 28784;   //  0.43922 * 65536
constexpr int kVR = 28784;   //  0.43922 * 65536
constexpr int kVG = -26145;  // -0.39894 * 65536
constexpr int kVB = -2639;   // -0.04027 * 65536

inline uint8_t Luma(int r, int g, int b) {
  return static_cast<uint8_t>(((kYR * r + kYG * g + kYB * b + 32768) >> 16) +
                              16);
}

inline uint8_t Clamp(int v) {
  return static_cast<uint8_t>(v < 0 ? 0 : (v > 255 ? 255 : v));
}

}  // namespace

void RgbaToNv12(const uint8_t* rgba, int width, int height, uint8_t* y,
                uint8_t* uv) {
  const int stride = width * 4;
  for (int row = 0; row < height; row += 2) {
    const uint8_t* top = rgba + row * stride;
    const uint8_t* bottom = top + stride;
    uint8_t* y_top = y + row * width;
    uint8_t* y_bottom = y_top + width;
    uint8_t* uv_row = uv + (row / 2) * width;
    for (int col = 0; col < width; col += 2) {
      const uint8_t* a = top + col * 4;
      const uint8_t* b = a + 4;
      const uint8_t* c = bottom + col * 4;
      const uint8_t* d = c + 4;
      y_top[col] = Luma(a[0], a[1], a[2]);
      y_top[col + 1] = Luma(b[0], b[1], b[2]);
      y_bottom[col] = Luma(c[0], c[1], c[2]);
      y_bottom[col + 1] = Luma(d[0], d[1], d[2]);
      const int r = a[0] + b[0] + c[0] + d[0];
      const int g = a[1] + b[1] + c[1] + d[1];
      const int bl = a[2] + b[2] + c[2] + d[2];
      // The sums are four times the average: fold the /4 into the shift.
      uv_row[col] =
          Clamp(((kUR * r + kUG * g + kUB * bl + 131072) >> 18) + 128);
      uv_row[col + 1] =
          Clamp(((kVR * r + kVG * g + kVB * bl + 131072) >> 18) + 128);
    }
  }
}

}  // namespace frameforge

#pragma optimize("", on)
