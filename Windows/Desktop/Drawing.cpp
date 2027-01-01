#include "pch.h"
#include "Drawing.h"

namespace studio {
using namespace winrt;
namespace {
struct Resources {
    com_ptr<ID2D1Factory> factory;
    com_ptr<IDWriteFactory> writing;
    com_ptr<ID2D1StrokeStyle> dash;
    Resources() {
        check_hresult(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, factory.put()));
        check_hresult(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED,__uuidof(IDWriteFactory),reinterpret_cast<IUnknown**>(writing.put())));
        auto style = D2D1::StrokeStyleProperties(D2D1_CAP_STYLE_ROUND,D2D1_CAP_STYLE_ROUND,D2D1_CAP_STYLE_FLAT,
            D2D1_LINE_JOIN_ROUND,2,D2D1_DASH_STYLE_DASH);
        check_hresult(factory->CreateStrokeStyle(style,nullptr,0,dash.put()));
    }
};
Resources& resources() {
    thread_local Resources value;
    return value;
}
com_ptr<IDWriteTextLayout> layout(std::wstring const& label, float size, bool math, bool strong) {
    com_ptr<IDWriteTextFormat> format;
    auto factory = resources().writing;
    check_hresult(factory->CreateTextFormat(math ? L"Cambria Math" : L"Segoe UI",nullptr,
        strong ? DWRITE_FONT_WEIGHT_SEMI_BOLD : DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STYLE_NORMAL,
        DWRITE_FONT_STRETCH_NORMAL,size,L"zh-CN",format.put()));
    format->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
    com_ptr<IDWriteTextLayout> result;
    check_hresult(factory->CreateTextLayout(label.c_str(),static_cast<UINT32>(label.size()),format.get(),32768,1024,result.put()));
    return result;
}
uint32_t systemRGB(int id) {
    DWORD value = GetSysColor(id);
    return (GetRValue(value)<<16)|(GetGValue(value)<<8)|GetBValue(value);
}
uint32_t blend(uint32_t rgb, uint32_t other, double amount) {
    uint32_t out=0;
    for (int shift=0;shift<24;shift+=8) {
        double a=(rgb>>shift)&255, b=(other>>shift)&255;
        out |= static_cast<uint32_t>(std::clamp(a+(b-a)*amount,0.,255.))<<shift;
    }
    return out;
}
std::wstring wide(std::string const& s) { return std::wstring(to_hstring(s)); }
float bounded(double value) {
    if (std::isnan(value)) return 0;
    return float(std::clamp(value,-1.0e7,1.0e7));
}
}

Theme Theme::current(bool dark) {
    Theme theme;
    theme.dark=dark;
    if (dark) {
        theme.background=0x1C2128; theme.foreground=0xF0F4FA; theme.muted=0xB7C6D8;
        theme.major=0x394351; theme.minor=0x282F39; theme.axes=0x8597AE; theme.accent=0x65C8FF;
    }
    HIGHCONTRASTW hc{sizeof(HIGHCONTRASTW)};
    if (SystemParametersInfoW(SPI_GETHIGHCONTRAST,sizeof(hc),&hc,0) && (hc.dwFlags&HCF_HIGHCONTRASTON)) {
        theme.contrast=true;
        theme.background=systemRGB(COLOR_WINDOW);
        theme.foreground=theme.muted=theme.axes=systemRGB(COLOR_WINDOWTEXT);
        theme.accent=systemRGB(COLOR_HOTLIGHT);
        theme.major=blend(theme.background,theme.foreground,.38); theme.minor=theme.background;
    }
    return theme;
}
uint32_t Theme::color(std::string const& hex) const {
    if (contrast) return foreground;
    if (hex.size()!=7 || hex[0]!='#') return accent;
    uint32_t rgb=0;
    auto parsed=std::from_chars(hex.data()+1,hex.data()+hex.size(),rgb,16);
    if (parsed.ec!=std::errc() || parsed.ptr!=hex.data()+hex.size()) return accent;
    double luma=(((rgb>>16)&255)*.2126+((rgb>>8)&255)*.7152+(rgb&255)*.0722)/255;
    if (dark && luma<.57) return blend(rgb,0xffffff,(.57-luma)/(1.-luma));
    if (!dark && luma>.62) return blend(rgb,0,(luma-.62)/luma);
    return rgb;
}

std::string displayNumber(double value, int precision) {
    if (value==0) return "0";
    char buffer[64];
    auto r=std::to_chars(buffer,buffer+64,value,std::chars_format::general,precision);
    return r.ec==std::errc() ? std::string(buffer,r.ptr) : std::string("…");
}

Surface::Surface(float w,float h,float raster,Theme colors,bool transparent)
    :width(std::max(1.f,w)),height(std::max(1.f,h)),theme(colors) {
    scale = std::min({std::max(1.f,raster),12288.f/width,12288.f/height, std::sqrt(33554432.f/(width*height))});
    pixelsX=static_cast<UINT>(std::ceil(width*scale));
    pixelsY=static_cast<UINT>(std::ceil(height*scale));
    check_hresult(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(images.put())));
    check_hresult(images->CreateBitmap(pixelsX,pixelsY,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,bitmap.put()));
    auto props=D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,
        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96.f*scale,96.f*scale);
    check_hresult(resources().factory->CreateWicBitmapRenderTarget(bitmap.get(),props,target.put()));
    check_hresult(target->CreateSolidColorBrush(D2D1::ColorF(0u),ink.put()));
    target->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    target->BeginDraw(); drawing=true;
    target->Clear(D2D1::ColorF(theme.background,transparent?0.f:1.f));
}
Surface::~Surface() { if(drawing && target) target->EndDraw(); }
void Surface::finish() {
    if(drawing) { drawing=false; check_hresult(target->EndDraw()); }
}
ID2D1SolidColorBrush* Surface::brush(uint32_t rgb,float alpha) {
    ink->SetColor(D2D1::ColorF(rgb,std::clamp(alpha,0.f,1.f)));
    return ink.get();
}
void Surface::line(Point a, Point b, uint32_t color, float stroke, float alpha, bool dashed) {
    target->DrawLine(a,b,brush(color,alpha),stroke,dashed?resources().dash.get():nullptr);
}
void Surface::dot(Point p,float r,uint32_t color,float alpha) {
    target->FillEllipse(D2D1::Ellipse(p,r,r),brush(color,alpha));
}
void Surface::box(Rect r,float radius,uint32_t color,float alpha) {
    target->FillRoundedRectangle(D2D1::RoundedRect(r,radius,radius),brush(color,alpha));
}
void Surface::shape(std::vector<Point> const& path,uint32_t color,float stroke,float alpha,bool filled,bool dashed) {
    if (path.empty()) return;
    if (path.size()==1) { dot(path.front(),std::max(3.8f,stroke*1.65f),color,alpha); return; }
    if (path.size()==2) { line(path.front(),path.back(),color,stroke,alpha,dashed); return; }
    com_ptr<ID2D1PathGeometry> geometry;
    com_ptr<ID2D1GeometrySink> sink;
    check_hresult(resources().factory->CreatePathGeometry(geometry.put()));
    check_hresult(geometry->Open(sink.put()));
    sink->BeginFigure(path.front(),filled?D2D1_FIGURE_BEGIN_FILLED:D2D1_FIGURE_BEGIN_HOLLOW);
    sink->AddLines(path.data()+1,static_cast<UINT>(path.size()-1));
    sink->EndFigure(filled?D2D1_FIGURE_END_CLOSED:D2D1_FIGURE_END_OPEN);
    check_hresult(sink->Close());
    if(filled) target->FillGeometry(geometry.get(),brush(color,alpha));
    else target->DrawGeometry(geometry.get(),brush(color,alpha),stroke,dashed?resources().dash.get():nullptr);
}
Point Surface::measure(std::wstring const& s,float size,bool math,bool strong) {
    auto line=layout(s,size,math,strong);
    DWRITE_TEXT_METRICS metrics{};
    check_hresult(line->GetMetrics(&metrics));
    return {metrics.widthIncludingTrailingWhitespace,metrics.height};
}
void Surface::label(std::wstring const& s,Point origin,float size,uint32_t color,bool math,bool strong) {
    auto line=layout(s,size,math,strong);
    target->DrawTextLayout(origin,line.get(),brush(color));
}
void Surface::save(Path const& path) {
    finish();
    com_ptr<IWICStream> stream;
    check_hresult(images->CreateStream(stream.put()));
    check_hresult(stream->InitializeFromFilename(path.c_str(),GENERIC_WRITE));
    encode(stream.get());
}
void Surface::encode(IStream* stream) {
    finish();
    com_ptr<IWICBitmapEncoder> encoder;
    check_hresult(images->CreateEncoder(GUID_ContainerFormatPng,nullptr,encoder.put()));
    check_hresult(encoder->Initialize(stream,WICBitmapEncoderNoCache));
    com_ptr<IWICBitmapFrameEncode> frame;
    check_hresult(encoder->CreateNewFrame(frame.put(),nullptr));
    check_hresult(frame->Initialize(nullptr));
    check_hresult(frame->SetSize(pixelsX,pixelsY));
    check_hresult(frame->SetResolution(96.*scale,96.*scale));
    GUID format=GUID_WICPixelFormat32bppBGRA;
    check_hresult(frame->SetPixelFormat(&format));
    com_ptr<IWICFormatConverter> converter;
    check_hresult(images->CreateFormatConverter(converter.put()));
    check_hresult(converter->Initialize(bitmap.get(),format,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
    check_hresult(frame->WriteSource(converter.get(),nullptr));
    check_hresult(frame->Commit());
    check_hresult(encoder->Commit());
}
std::vector<uint8_t> Surface::png() {
    com_ptr<IStream> stream;
    check_hresult(CreateStreamOnHGlobal(nullptr,TRUE,stream.put()));
    encode(stream.get());
    STATSTG stat{};
    check_hresult(stream->Stat(&stat,STATFLAG_NONAME));
    if(stat.cbSize.QuadPart>512*1024*1024) throw std::length_error("Image exceeds the export size limit");
    std::vector<uint8_t> result(static_cast<size_t>(stat.cbSize.QuadPart));
    check_hresult(stream->Seek({},STREAM_SEEK_SET,nullptr));
    ULONG n=0;
    check_hresult(stream->Read(result.data(),static_cast<ULONG>(result.size()),&n));
    if(n!=result.size()) throw std::runtime_error("Incomplete PNG stream");
    return result;
}
std::vector<uint8_t> Surface::rgb() {
    finish();
    com_ptr<IWICFormatConverter> converter;
    check_hresult(images->CreateFormatConverter(converter.put()));
    check_hresult(converter->Initialize(bitmap.get(),GUID_WICPixelFormat24bppRGB,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
    std::vector<uint8_t> out(pixelsX*pixelsY*3);
    check_hresult(converter->CopyPixels(nullptr,3*pixelsX,static_cast<UINT>(out.size()),out.data()));
    return out;
}
void Surface::drawBitmap(IWICBitmapSource* source,Rect frame) {
    com_ptr<ID2D1Bitmap> image;
    check_hresult(target->CreateBitmapFromWicBitmap(source,nullptr,image.put()));
    target->DrawBitmap(image.get(),frame,1,D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
}
void Surface::embed(Surface& source,Rect frame) {
    source.finish();
    drawBitmap(source.bitmap.get(),frame);
}
#if !defined(AXIOM_RENDER_LIBRARY)
Microsoft::UI::Xaml::Media::Imaging::WriteableBitmap Surface::image() {
    finish();
    Microsoft::UI::Xaml::Media::Imaging::WriteableBitmap output(pixelsX,pixelsY);
    auto buffer=output.PixelBuffer();
    check_hresult(bitmap->CopyPixels(nullptr,pixelsX*4,buffer.Capacity(),buffer.data()));
    output.Invalidate();
    return output;
}

#endif

Bounds Bounds::from(Json const& state,float w,float h) {
    auto const& s=member(state,"settings");
    return {number(s,"xMin",-10),number(s,"xMax",10),number(s,"yMin",-10),number(s,"yMax",10),w,h};
}
Point Bounds::point(double u,double v) const {
    return {bounded((u-left)/(right-left)*width),bounded((top-v)/(top-bottom)*height)};
}
Json Bounds::settings() const {
    return {{"op","settings"},{"xMin",left},{"xMax",right},{"yMin",bottom},{"yMax",top}};
}
void Bounds::zoom(float u,float v,double factor) {
    auto a=x(u), b=y(v);
    double l=a+(left-a)*factor, r=a+(right-a)*factor, t=b+(top-b)*factor, d=b+(bottom-b)*factor;
    if (!(r>l && t>d && std::isfinite(r-l) && std::isfinite(t-d))) return;
    left=l; right=r; bottom=d; top=t;
}
void Bounds::pan(float dx,float dy) {
    double a=dx/width*(right-left), b=dy/height*(top-bottom);
    left-=a; right-=a; bottom+=b; top+=b;
}
std::optional<Hit> Graph::nearest(Point p,float radius) const {
    std::optional<Hit> best;
    for (auto const& hit:hits) {
        float d=std::hypot(p.x-hit.pixel.x,p.y-hit.pixel.y);
        if (d<=radius && (!best || d<radius || (hit.movable && !best->movable))) {
            radius=d; best=hit;
        }
    }
    return best;
}
std::optional<Hit> Graph::geometryAt(Point p,float radius) const {
    // Segment distance is only for hit testing. The construction uses node
    // references in the authoritative geometry model, never screen samples.
    std::optional<Hit> closest;
    float best=radius*radius;
    for(auto const& edge:edges) {
        float x=edge.end.x-edge.start.x,y=edge.end.y-edge.start.y;
        float norm=x*x+y*y;
        if(!(norm>0))continue;
        float t=std::clamp(((p.x-edge.start.x)*x+(p.y-edge.start.y)*y)/norm,0.f,1.f);
        Point tip{edge.start.x+t*x,edge.start.y+t*y};
        float dx=p.x-tip.x,dy=p.y-tip.y;
        if(float distance=dx*dx+dy*dy;distance<best) {
            best=distance;
            closest=Hit{tip,bounds.x(tip.x),bounds.y(tip.y),{{"id",edge.id},{"node",edge.node}},""};
        }
    }
    return closest;
}
void Graph::draw(Surface& surface,Json const& state,bool spatial,bool showLabels) {
    hits.clear(); edges.clear(); theme=surface.theme;
    showGrid=flag(member(state,"settings"),"showGrid",true);
    if (spatial) space(surface,state);
    else { grid(surface); plane(surface,state,showLabels); }
}
namespace {
double tickStep(double span, float pixels) {
    double desired = span / std::max(2., pixels / 73.);
    double unit=std::pow(10.,std::floor(std::log10(desired)));
    if (!(unit>0 && std::isfinite(unit))) return 0;
    for (auto mult:{1.,2.,2.5,5.,10.}) if (mult*unit>=desired) return mult*unit;
    return desired;
}
uint32_t pointColor(Theme const& palette, Json const& layer, size_t i, uint32_t fallback) {
    auto const& colors=member(layer,"colors");
    if (!colors.is_array() || colors.empty()) return fallback;
    auto const& c=colors[std::min(i,colors.size()-1)];
    return c.is_string()?palette.color(c.get_ref<std::string const&>()):fallback;
}
Json const& rowFor(Json const& state,std::string const& id) {
    for (auto const& row:member(state,"rows")) if (text(row,"id")==id) return row;
    static Json const empty;
    return empty;
}
}
void Graph::grid(Surface& s) {
    const auto w=s.width, h=s.height;
    if (w<48 || h<48) return;
    auto origin=bounds.point(0,0);
    float edgeX=std::clamp(origin.x,36.f,w-7), edgeY=std::clamp(origin.y,5.f,h-25);
    auto ticks=[&](bool horizontal,bool labels){
        double lo=horizontal?bounds.left:bounds.bottom, hi=horizontal?bounds.right:bounds.top;
        double step=tickStep(hi-lo,horizontal?w:h);
        if (!(step>0 && std::isfinite(step))) return;
        auto n0=std::floor(lo/step);
        for (int i=0;i<512;++i) {
            auto value=step*(n0+i);
            if (value>hi) break;
            auto p=bounds.point(value,value);
            if (labels) {
                if (value==0 || value<lo) continue;
                std::wstring str=wide(displayNumber(value,6));
                auto size=s.measure(str,12);
                if (horizontal) {
                    float x=p.x-size.x/2;
                    if (x>3 && x+size.x<w-3 && std::abs(p.x-origin.x)>18) s.label(str,{x,edgeY+4},12,theme.muted);
                } else {
                    float y=p.y-size.y/2;
                    if (y>2 && y+size.y<h-3 && std::abs(p.y-origin.y)>13)
                        s.label(str,{std::max(4.f,edgeX-size.x-7),y},12,theme.muted);
                }
            } else if (showGrid) {
                int splits=theme.contrast?1:5;
                for (int j=0;j<splits;++j) {
                    auto v=value+j*step/splits;
                    if(v<lo || v>hi) continue;
                    auto coord=bounds.point(v,v);
                    float q=horizontal?coord.x:coord.y;
                    q=(std::floor(q*s.scale)+.5f)/s.scale;
                    s.line(horizontal?Point{q,0}:Point{0,q},horizontal?Point{q,h}:Point{w,q},
                           j?theme.minor:theme.major,1/s.scale);
                }
            }
        }
    };
    ticks(true,false); ticks(false,false);
    if (origin.y>=0 && origin.y<h) s.line({0,origin.y},{w,origin.y},theme.axes,1.25f);
    if (origin.x>=0 && origin.x<w) s.line({origin.x,0},{origin.x,h},theme.axes,1.25f);
    ticks(true,true); ticks(false,true);
    if (origin.x>=15 && origin.x<w && origin.y>=0 && origin.y<h-20)
        s.label(L"0",{origin.x-14,origin.y+4},12,theme.muted);
}
void Graph::plane(Surface& s,Json const& state,bool showLabels) {
    struct Caption { Point pixel; std::wstring label; uint32_t color; };
    std::vector<Caption> names;
    for (auto const& layer:member(state,"layers")) {
        if (number(layer,"dimension")!=2) continue;
        auto id=text(layer,"id");
        auto const& row=rowFor(state,id);
        auto const& style=member(row,"style");
        auto color=theme.color(text(style,"color"));
        float stroke=float(std::clamp(number(style,"lineWidth",2.4),.3,32.));
        float opacity=float(number(style,"opacity",1));
        auto const& path=member(layer,"path");
        auto node=text(layer,"node");
        bool active=std::find(selectedNodes.begin(), selectedNodes.end(),node)!=selectedNodes.end();
        bool draggable=flag(layer,"movable"), clickable=false;
        for(auto const& m:member(member(row,"interaction"),"members")) if(member(m,"path")==path) {
            draggable=!member(m,"dragAxes").empty(); clickable=flag(m,"canClick");
        }
        bool chart=row.contains("chart");
        if (theme.contrast) stroke=std::max(stroke,3.f);
        if (active) {color=theme.accent;stroke+=2.5f;}
        size_t offset=0;
        for (auto key:{"fills","lines"}) {
            bool fill=key[0]=='f';
            if(fill && !chart) s.target->SetAntialiasMode(D2D1_ANTIALIAS_MODE_ALIASED);
            for (auto const& segment:member(layer,key)) {
                std::vector<Point> points;
                points.reserve(segment.size()/2);
                for (size_t i=0;i+1<segment.size();i+=2)
                    points.push_back(bounds.point(segment[i].get<double>(),segment[i+1].get<double>()));
                if (!fill && !node.empty()) {
                    for(size_t i=1;i<points.size();++i) edges.push_back({points[i-1],points[i],id,node});
                }
                auto rgb=pointColor(theme,layer,offset,color);
                if (!fill && points.size()==1) {
                    Point p=points.front();
                    if (draggable || active) s.dot(p,active?11.f:9.f,rgb,.19f);
                    s.dot(p,std::max(stroke*1.8f,chart?4.f:5.3f),rgb,opacity);
                    if (!chart || layer.contains("node")) {
                        auto x=segment[0].get<double>(), y=segment[1].get<double>();
                        auto label=text(layer,"label");
                        auto caption=label.empty()? "("+displayNumber(x)+", "+displayNumber(y)+")":label;
                        Json target={{"id",id},{"path",path}};
                        if (!node.empty()) target["node"]=node;
                        hits.push_back({p,x,y,target,caption,draggable,clickable});
                        if (!label.empty()) names.push_back({p,wide(label),rgb});
                    }
                } else if (!fill && layer.contains("colors")) {
                    for(size_t i=1;i<points.size();++i)
                        s.line(points[i-1],points[i],pointColor(theme,layer,offset+i-1,rgb),stroke,opacity,flag(layer,"strict"));
                } else {
                    s.shape(points,rgb,stroke,opacity*(fill?(chart?.39f:.17f):1.f),fill,flag(layer,"strict"));
                }
                offset+=points.size();
            }
            s.target->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
        }
    }
    for (auto const& f:member(state,"features")) {
        if (text(f,"kind")!="intersection") continue;
        double x=number(f,"x"),y=number(f,"y");
        auto p=bounds.point(x,y);
        auto label=std::string(flag(f,"locationIsApproximate")?"≈ (":"(")+text(f,"exactX",displayNumber(x))+
            ", "+text(f,"exactY",displayNumber(y))+")";
        hits.push_back({p,x,y,Json::object(),label});
        if (p.x<0 || p.x>s.width || p.y<0 || p.y>s.height) continue;
        s.dot(p,6.2f,theme.background); s.dot(p,4.5f,theme.foreground);
        if(showLabels && names.size()<10) names.push_back({p,wide(label),theme.foreground});
    }
    if(focus) {
        auto p=bounds.point(focus->x,focus->y);
        s.line({p.x,0},{p.x,s.height},theme.muted,1,.7f,true);
        s.line({0,p.y},{s.width,p.y},theme.muted,1,.7f,true);
        s.dot(p,6,theme.background); s.dot(p,4,theme.accent);
        names.insert(names.begin(),{p,wide(focus->label),theme.accent});
    }
    std::vector<Rect> occupied;
    for(auto const& item:names) {
        auto p=item.pixel, size=s.measure(item.label,13,false,true);
        if(p.x<0 || p.y<0 || p.x>s.width || p.y>s.height || size.x>s.width-20) continue;
        for(auto delta:{Point{10,-size.y-16},Point{10,9},Point{-size.x-26,-size.y-16},Point{-size.x-26,9}}) {
            Rect box={p.x+delta.x,p.y+delta.y,p.x+delta.x+size.x+16,p.y+delta.y+size.y+7};
            if(box.left<2 || box.top<2 || box.right>s.width-2 || box.bottom>s.height-2) continue;
            if(std::any_of(occupied.begin(),occupied.end(),[&](Rect r) {
                return box.left<r.right+2 && box.right>r.left-2 && box.top<r.bottom+2 && box.bottom>r.top-2;
            })) continue;
            occupied.push_back(box);
            s.box(box,6,item.color,.98f);
            s.label(item.label,{box.left+8,box.top+3},13,theme.background,false,true);
            break;
        }
    }
}

namespace {
struct Vec {
    double x=0,y=0,z=0;
    static Vec read(Json const& o) { return {number(o,"x"),number(o,"y"),number(o,"z")}; }
    Vec operator+(Vec b) const {return {x+b.x,y+b.y,z+b.z};}
    Vec operator-(Vec b) const {return {x-b.x,y-b.y,z-b.z};}
    Vec operator*(double k) const {return {x*k,y*k,z*k};}
    Vec cross(Vec b) const {return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
    double dot(Vec b) const {return x*b.x+y*b.y+z*b.z;}
    Vec unit() const { double n=std::hypot(x,y,z); return n>0?*this*(1/n):Vec{}; }
};
struct Projected { Point p; double depth; bool valid; };
struct Face {
    double depth;
    std::array<Point,3> points;
    uint32_t color;
    float opacity;
};
}
void Graph::space(Surface& s,Json const& state) {
    auto const& camera=cameraPreview?*cameraPreview:member(state,"camera");
    auto const& settings=member(state,"settings");
    auto const& q=member(camera,"orientation");
    Vec position=Vec::read(member(camera,"position")), axis=Vec::read(q);
    auto rotate=[&](Vec v){
        auto cross=axis.cross(v);
        return v+cross*(2*number(q,"w",1))+axis.cross(cross)*2;
    };
    Vec right=rotate({1,0,0}), up=rotate({0,1,0}), look=rotate({0,0,-1});
    Vec low{bounds.left,bounds.bottom,number(settings,"zMin",-10)};
    Vec high{bounds.right,bounds.top,number(settings,"zMax",10)};
    double extent=std::max({high.x-low.x,high.y-low.y,high.z-low.z});
    Vec center=high*.5+low*.5;
    double screen=text(camera,"projectionAxis")=="horizontal"?s.width:s.height;
    bool perspective=text(camera,"projection")!="orthographic";
    double scale=perspective?.5*screen/std::tan(number(camera,"fieldOfViewDegrees",48)*3.141592653589793/360.)
                            :.5*screen/number(camera,"orthographicScale",1);
    double front=number(camera,"nearClip",.001),back=number(camera,"farClip",1000);
    auto project=[&](Vec v)->Projected{
        Vec normalized=(v-center)*(1./extent)-position;
        double depth=normalized.dot(look);
        if (depth<front || depth>back || !std::isfinite(depth)) return {{},depth,false};
        double k=perspective?scale/depth:scale;
        return {{bounded(s.width*.5+k*normalized.dot(right)),bounded(s.height*.5-k*normalized.dot(up))},depth,true};
    };
    auto segment=[&](Vec a,Vec b,uint32_t rgb,float width,float alpha) {
        auto u=project(a), v=project(b);
        if (u.valid && v.valid) s.line(u.p,v.p,rgb,width,alpha);
    };
    if(showGrid) {
        double plane=std::clamp(0.,low.z,high.z);
        for(int i=0;i<=10;++i) {
            double x=std::lerp(low.x,high.x,i/10.),y=std::lerp(low.y,high.y,i/10.);
            segment({x,low.y,plane},{x,high.y,plane},theme.major,1,1);
            segment({low.x,y,plane},{high.x,y,plane},theme.major,1,1);
        }
    }
    auto ordinate=[&](Vec a, Vec b, wchar_t const* title,uint32_t rgb) {
        segment(a,b,rgb,1.7f,.9f);
        auto tip=project(b);
        if(tip.valid) s.label(title,{tip.p.x+2,tip.p.y-15},15,rgb,true,true);
    };
    if (low.x<=0 && high.x>=0 && low.y<=0 && high.y>=0 && low.z<=0 && high.z>=0) {
        ordinate({low.x,0,0},{high.x,0,0},L"x",theme.color("#BF4633"));
        ordinate({0,low.y,0},{0,high.y,0},L"y",theme.color("#148379"));
        ordinate({0,0,low.z},{0,0,high.z},L"z",theme.color("#6652C4"));
    }
    std::vector<Face> faces;
    struct SpaceStroke { std::vector<Point> line; uint32_t color; float stroke,alpha; };
    std::vector<SpaceStroke> strokes;
    for(auto const& layer:member(state,"layers")) {
        if(number(layer,"dimension")!=3) continue;
        auto const& style=member(rowFor(state,text(layer,"id")),"style");
        auto color=theme.color(text(style,"color"));
        auto alpha=float(number(style,"opacity",1));
        auto const& xyz=member(layer,"vertices");
        auto const& indices=member(layer,"indices");
        auto triple=[](Json const& list,size_t k)->Vec { return {list[k].get<double>(),list[k+1].get<double>(),list[k+2].get<double>()}; };
        std::vector<Projected> v;
        std::vector<Vec> data;
        for(size_t i=0;i+2<xyz.size();i+=3) {
            Vec point=triple(xyz,i);
            data.push_back(point); v.push_back(project(point));
        }
        auto light=Vec{-.25,-.45,1}.unit();
        for(size_t i=0;i+2<indices.size();i+=3) {
            auto a=indices[i].get<size_t>(),b=indices[i+1].get<size_t>(),c=indices[i+2].get<size_t>();
            if (a>=v.size() || b>=v.size() || c>=v.size() || !v[a].valid || !v[b].valid || !v[c].valid) continue;
            auto normal=(data[b]-data[a]).cross(data[c]-data[a]).unit();
            double intensity=std::fabs(normal.dot(light));
            auto rgb=pointColor(theme,layer,a,color);
            if (!theme.contrast) {
                double h=std::clamp(.5+(data[a].z-center.z)/extent,0.,1.);
                if (!layer.contains("colors")) rgb=blend(rgb,0x00BAAA,h*.67);
                rgb=blend(rgb,0x0B214D,.32*(1-intensity));
                rgb=blend(rgb,0xF9FEFF,.19*intensity);
            }
            faces.push_back({(v[a].depth+v[b].depth+v[c].depth)/3,{v[a].p,v[b].p,v[c].p},rgb,alpha});
        }
        auto const& interior=member(layer,"interior");
        for(size_t i=0;i+2<interior.size();i+=3){
            auto f=project(triple(interior,i));
            if (f.valid) s.dot(f.p,1.5f,color,.16f*alpha);
        }
        for(auto const& line:member(layer,"lines")) {
            SpaceStroke path{{},color,float(number(style,"lineWidth",2.4)),alpha};
            for(size_t i=0;i+2<line.size();i+=3) {
                auto p=project(triple(line,i));
                if(p.valid) path.line.push_back(p.p);
                else if(!path.line.empty()) { strokes.push_back(path); path.line.clear(); }
            }
            if (!path.line.empty()) strokes.push_back(std::move(path));
        }
    }
    std::sort(faces.begin(),faces.end(),[](Face const& a,Face const& b){ return a.depth>b.depth; });
    s.target->SetAntialiasMode(D2D1_ANTIALIAS_MODE_ALIASED);
    for (auto const& f:faces) {
        auto [a,b,c]=f.points;
        s.shape({a,b,c},f.color,1,f.opacity,true);
        auto wire=theme.contrast?theme.background:0x16345B;
        for(auto pair:{std::pair{a,b},std::pair{b,c},std::pair{c,a}})
            s.line(pair.first,pair.second,wire,.6f,theme.contrast?1.f:.14f*f.opacity);
    }
    s.target->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    for(auto const& line:strokes) s.shape(line.line,line.color,line.stroke,line.alpha,false);
    // A small orientation reference stays legible when the surface occludes
    // the world axes. Project it from the same camera basis as the mesh.
    if(s.width>240 && s.height>150) {
        Point origin{49,s.height-48};
        s.dot(origin,41,theme.background,.91f);
        auto basis=[&](Vec unit,wchar_t const* name,uint32_t color){
            double dx=unit.dot(right),dy=-unit.dot(up);
            Point end{origin.x+float(dx)*25,origin.y+float(dy)*25};
            s.line(origin,end,color,2);s.dot(end,2.8f,color);
            s.label(name,{origin.x+float(dx)*36-4,origin.y+float(dy)*36-8},13,color,true,true);
        };
        basis({1,0,0},L"x",theme.color("#BF4633"));
        basis({0,1,0},L"y",theme.color("#148379"));
        basis({0,0,1},L"z",theme.color("#6652C4"));
        s.dot(origin,3.5f,theme.foreground);
    }
}
}
