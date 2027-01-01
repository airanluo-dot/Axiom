#pragma once
namespace studio {
struct Theme {
    bool dark = false, contrast = false;
    uint32_t background = 0xFFFFFF, foreground = 0x182233, muted = 0x465C70;
    uint32_t major = 0xDCE5EF, minor = 0xF0F4F9, axes = 0x768CA1, accent = 0x0067C0;
    static Theme current(bool dark);
    uint32_t color(std::string const& hex) const;
};

using Point = D2D1_POINT_2F;
using Rect = D2D1_RECT_F;
std::string displayNumber(double value, int precision = 7);
struct Bounds {
    double left = -10, right = 10, bottom = -10, top = 10;
    float width = 1, height = 1;
    double x(float u) const { return left + double(u) / width * (right-left); }
    double y(float v) const { return top - double(v) / height * (top-bottom); }
    Point point(double x, double y) const;
    Json settings() const;
    void zoom(float u, float v, double factor);
    void pan(float dx, float dy);
    static Bounds from(Json const& state, float w, float h);
};

struct Hit {
    Point pixel;
    double x = 0, y = 0;
    Json target;
    std::string label;
    bool movable = false, clickable = false;
};

/// One WIC-backed Direct2D render target per draw. Geometry uses DIPs, output
/// uses the window's actual rasterization scale. No HTML or image server.
class Surface {
    winrt::com_ptr<IWICImagingFactory> images;
    winrt::com_ptr<IWICBitmap> bitmap;
    winrt::com_ptr<ID2D1SolidColorBrush> ink;
    UINT pixelsX, pixelsY;
    bool drawing = false;
public:
    winrt::com_ptr<ID2D1RenderTarget> target;
    float width, height, scale;
    Theme theme;
    Surface(float width, float height, float scale, Theme theme, bool transparent=false);
    ~Surface();
    ID2D1SolidColorBrush* brush(uint32_t rgb, float alpha = 1);
    void line(Point from, Point to, uint32_t rgb, float thickness=1, float alpha=1, bool dashed=false);
    void shape(std::vector<Point> const& path, uint32_t color, float thickness, float alpha, bool filled, bool dashed=false);
    void dot(Point p, float radius, uint32_t rgb, float alpha=1);
    void box(Rect r, float radius, uint32_t color, float alpha=1);
    Point measure(std::wstring const& text, float fontSize, bool math=false, bool strong=false);
    void label(std::wstring const& text, Point p, float fontSize, uint32_t color, bool math=false, bool strong=false);
    void finish();
    void save(Path const& destination);
    std::vector<uint8_t> rgb();
    std::vector<uint8_t> png();
    void drawBitmap(IWICBitmapSource* source,Rect frame);
    void embed(Surface& source,Rect frame);
    void encode(IStream* stream);
    unsigned pixelWidth() const {return pixelsX;}
    unsigned pixelHeight() const {return pixelsY;}
#if !defined(AXIOM_RENDER_LIBRARY)
    winrt::Microsoft::UI::Xaml::Media::Imaging::WriteableBitmap image();
#endif
};

struct Graph {
    Theme theme;
    Bounds bounds;
    std::vector<Hit> hits;
    std::vector<std::string> selectedNodes;
    std::optional<Hit> focus;
    std::optional<Json> cameraPreview;
    struct Edge { Point start,end; std::string id, node; };
    std::vector<Edge> edges;
    std::optional<Hit> geometryAt(Point p, float radius) const;
    bool showGrid=true;
    void draw(Surface&, Json const& state, bool spatial, bool showLabels=true);
    void grid(Surface&);
    void plane(Surface&, Json const&, bool showLabels);
    void space(Surface&, Json const&);
    std::optional<Hit> nearest(Point p,float radius) const;
};
}
