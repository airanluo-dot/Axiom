#include "Vision.h"
#include "Whitespace.h"
#include <windows.h>
#include <unknwn.h>
#include <wincodec.h>
#include <d2d1.h>
#include <winrt/base.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.Streams.h>

namespace axvision {
using winrt::com_ptr;
using winrt::check_hresult;
namespace {
com_ptr<IWICImagingFactory> factory() {
    com_ptr<IWICImagingFactory> result;
    check_hresult(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(result.put())));
    return result;
}
void dimensions(UINT w,UINT h) {
    if(!w || !h || w>32768 || h>32768 || uint64_t(w)*h>32000000) throw std::runtime_error("Image exceeds the 32 megapixel budget");
}
RGB resize(RGB const& input,UINT width,UINT height,WICBitmapInterpolationMode mode) {
    dimensions(width,height);
    auto f=factory();
    com_ptr<IWICBitmap> source;
    check_hresult(f->CreateBitmapFromMemory(input.width,input.height,GUID_WICPixelFormat24bppRGB,input.width*3,
        static_cast<UINT>(input.rgb.size()),const_cast<BYTE*>(input.rgb.data()),source.put()));
    com_ptr<IWICBitmapScaler> scaled;
    check_hresult(f->CreateBitmapScaler(scaled.put()));
    check_hresult(scaled->Initialize(source.get(),width,height,mode));
    RGB result{width,height,Bytes(width*height*3)};
    check_hresult(scaled->CopyPixels(nullptr,width*3,static_cast<UINT>(result.rgb.size()),result.rgb.data()));
    return result;
}
Bytes png(IWICImagingFactory* f,IWICBitmap* pixels,UINT width,UINT height) {
    com_ptr<IStream> stream;
    check_hresult(CreateStreamOnHGlobal(nullptr,TRUE,stream.put()));
    com_ptr<IWICBitmapEncoder> encoder;
    check_hresult(f->CreateEncoder(GUID_ContainerFormatPng,nullptr,encoder.put()));
    check_hresult(encoder->Initialize(stream.get(),WICBitmapEncoderNoCache));
    com_ptr<IWICBitmapFrameEncode> frame;
    check_hresult(encoder->CreateNewFrame(frame.put(),nullptr));
    check_hresult(frame->Initialize(nullptr));
    check_hresult(frame->SetSize(width,height));
    GUID pixelType=GUID_WICPixelFormat32bppBGRA;
    check_hresult(frame->SetPixelFormat(&pixelType));
    com_ptr<IWICFormatConverter> converter;
    check_hresult(f->CreateFormatConverter(converter.put()));
    check_hresult(converter->Initialize(pixels,pixelType,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
    check_hresult(frame->WriteSource(converter.get(),nullptr));
    check_hresult(frame->Commit());check_hresult(encoder->Commit());
    STATSTG stats{};
    check_hresult(stream->Stat(&stats,STATFLAG_NONAME));
    if(stats.cbSize.QuadPart>64*1024*1024) throw std::runtime_error("Ink image exceeds the PNG budget");
    Bytes data(static_cast<size_t>(stats.cbSize.QuadPart));
    check_hresult(stream->Seek({},STREAM_SEEK_SET,nullptr));
    ULONG read=0;
    check_hresult(stream->Read(data.data(),static_cast<ULONG>(data.size()),&read));
    if(read!=data.size()) throw std::runtime_error("Incomplete Windows ink image");
    return data;
}
}
RGB decode(View bytes) {
    if (bytes.empty() || bytes.size()>64*1024*1024) throw std::runtime_error("Invalid image length");
    auto f=factory();
    com_ptr<IWICStream> stream;
    check_hresult(f->CreateStream(stream.put()));
    check_hresult(stream->InitializeFromMemory(const_cast<BYTE*>(bytes.data()),static_cast<DWORD>(bytes.size())));
    com_ptr<IWICBitmapDecoder> decoder;
    check_hresult(f->CreateDecoderFromStream(stream.get(),nullptr,WICDecodeMetadataCacheOnLoad,decoder.put()));
    com_ptr<IWICBitmapFrameDecode> frame;
    check_hresult(decoder->GetFrame(0,frame.put()));
    UINT width=0,height=0;
    check_hresult(frame->GetSize(&width,&height));
    dimensions(width,height);
    com_ptr<IWICMetadataQueryReader> metadata;
    if (SUCCEEDED(frame->GetMetadataQueryReader(metadata.put()))) {
        for (auto name:{L"/app1/ifd/{ushort=274}",L"/ifd/{ushort=274}"}) {
            PROPVARIANT field{};
            if (SUCCEEDED(metadata->GetMetadataByName(name,&field))) {
                bool rotated=field.vt==VT_UI2 && field.uiVal!=1;
                PropVariantClear(&field);
                if(rotated) throw std::runtime_error("Rotate this image upright before recognizing it (EXIF orientation).");
            }
        }
    }
    com_ptr<IWICFormatConverter> converter;
    check_hresult(f->CreateFormatConverter(converter.put()));
    check_hresult(converter->Initialize(frame.get(),GUID_WICPixelFormat32bppRGBA,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
    Bytes pixels(width*height*4);
    check_hresult(converter->CopyPixels(nullptr,width*4,static_cast<UINT>(pixels.size()),pixels.data()));
    RGB result{width,height,Bytes(width*height*3)};
    for(size_t i=0;i<pixels.size()/4;++i) {
        int a=pixels[i*4+3];
        for(unsigned c=0;c<3;c++) result.rgb[3*i+c]=static_cast<uint8_t>(255-a+(pixels[4*i+c]*a+127)/255);
    }
    return result;
}

std::vector<float> prepare(RGB& image,Json& evidence) {
    constexpr unsigned size=768;
    unsigned w=image.width,h=image.height;
    auto gray=[&](size_t i) {auto p=image.rgb.data()+i*3;return int(.2989f*p[0]+.587f*p[1]+.114f*p[2]);};
    double border=0;size_t count=0;
    for(unsigned y=0;y<h;++y) for(unsigned x=0;x<w;++x) if(!x || !y || x+1==w || y+1==h) {
        border+=gray(y*w+x);++count;
    }
    border/=count;
    bool inverted=border<128;
    if(inverted) for(auto& value:image.rgb) value=255-value;
    int lo=255,hi=0;
    for(size_t i=0;i<size_t(w)*h;i++) { int g=gray(i);lo=std::min(lo,g);hi=std::max(hi,g); }
    if(hi<=lo) throw std::runtime_error("No visible ink or contrast in the input");
    std::vector<unsigned> columns(w),rows(h);
    unsigned left=w,right=0,top=h,bottom=0;
    for(unsigned y=0;y<h;y++) for(unsigned x=0;x<w;x++) {
        if ((gray(y*w+x)-lo)*255 < 200*(hi-lo)) {
            ++columns[x]; ++rows[y];
            left=std::min(left,x);right=std::max(right,x);
            top=std::min(top,y);bottom=std::max(bottom,y);
        }
    }
    if(left>right || top>bottom) throw std::runtime_error("No foreground in the cropped image");
    unsigned cw=right-left+1,ch=bottom-top+1;
    RGB cropped{cw,ch,Bytes(cw*ch*3)};
    for(unsigned y=0;y<ch;y++) std::copy_n(image.rgb.data()+3*((y+top)*w+left),cw*3,cropped.rgb.data()+y*cw*3);
    unsigned firstW=size*cw/std::min(cw,ch),firstH=size*ch/std::min(cw,ch);
    auto first=resize(cropped,firstW,firstH,WICBitmapInterpolationModeLinear);
    unsigned tw=std::max(1u,size*firstW/std::max(firstW,firstH));
    unsigned th=std::max(1u,size*firstH/std::max(firstW,firstH));
    auto second=tw==firstW && th==firstH?std::move(first):resize(first,tw,th,WICBitmapInterpolationModeFant);
    unsigned dx=(size-tw)/2,dy=(size-th)/2;
    Bytes padded(size*size*3,0);
    for(unsigned y=0;y<th;y++)
        std::copy_n(second.rgb.data()+3*y*tw,tw*3,padded.data()+3*((y+dy)*size+dx));
    std::vector<float> tensor(size*size);
    for(unsigned i=0;i<size*size;i++) {
        auto p=padded.data()+3*i;
        // The exported model expects a single channel, with BGR luminance
        // coefficients applied in RGB storage order as in its reference.
        tensor[i]=((.114f*p[0]+.587f*p[1]+.299f*p[2])/255.f-.7931f)/.1738f;
    }
    evidence={{"sourceWidth",w},{"sourceHeight",h},{"orientation",1},{"alphaComposite","white"},
        {"inverted",inverted},{"borderMeanGray",border},{"cropRectangle",{left,top,cw,ch}},
        {"resizeStage1",{firstW,firstH}},{"resizeStage2",{tw,th}},{"paddingLeftTop",{dx,dy}},
        {"rawPixelPadding",0},{"interpolation",{"WIC linear","WIC Fant"}},{"torchvisionPixelParityVerified",false},
        {"preparedRGBSHA256",sha256(padded)},{"tensorStorageSHA256",sha256({reinterpret_cast<uint8_t*>(tensor.data()),tensor.size()*sizeof(float)})}};
    auto regions=separatedRegions(columns,rows,{left,top,cw,ch});
    if(regions.size()>1)evidence["separatedRegions"]=regions;
    return tensor;
}

Bytes ink(View source,Json& metadata) {
    auto began=Clock::now();
    Json drawing=Json::parse(source.begin(),source.end());
    auto const& strokes=drawing.at("strokes");
    double x0=1e8,x1=-1e8,y0=1e8,y1=-1e8;
    size_t count=0;
    std::vector<std::string> ids;
    auto radius=[](Json const& p){
        return p.contains("force")?std::clamp(.9+.65*p.value("force",.5),.75,2.):1.25;
    };
    for(auto const& stroke:strokes) {
        ids.push_back(stroke.at("id").get<std::string>());
        for(auto const& point:stroke.at("points")) {
            double x=point.at("x"),y=point.at("y"),r=radius(point);
            if(!std::isfinite(x) || !std::isfinite(y) || std::abs(x)>1e7 || std::abs(y)>1e7 || ++count>200000)
                throw std::runtime_error("Invalid pen samples");
            x0=std::min(x0,x-r);x1=std::max(x1,x+r);y0=std::min(y0,y-r);y1=std::max(y1,y+r);
        }
    }
    if(!count || !(x0<x1 && y0<y1)) throw std::runtime_error("The drawing is empty");
    double left=std::floor(x0-12),top=std::floor(y0-12);
    double w=std::ceil(x1+12)-left,h=std::ceil(y1+12)-top;
    double scale=std::min(4.,2048./std::max(w,h));
    auto width=std::clamp(UINT(std::ceil(w*scale)),1u,2048u);
    auto height=std::clamp(UINT(std::ceil(h*scale)),1u,2048u);
    auto f=factory();
    com_ptr<IWICBitmap> bitmap;
    check_hresult(f->CreateBitmap(width,height,GUID_WICPixelFormat32bppPBGRA,WICBitmapCacheOnLoad,bitmap.put()));
    com_ptr<ID2D1Factory> drawingFactory;
    check_hresult(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,drawingFactory.put()));
    com_ptr<ID2D1RenderTarget> target;
    auto props=D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE,
        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_PREMULTIPLIED),96,96);
    check_hresult(drawingFactory->CreateWicBitmapRenderTarget(bitmap.get(),props,target.put()));
    com_ptr<ID2D1SolidColorBrush> brush;
    check_hresult(target->CreateSolidColorBrush(D2D1::ColorF(0u),brush.put()));
    target->BeginDraw(); target->Clear(D2D1::ColorF(0xFFFFFFu));
    for(auto const& stroke:strokes) {
        bool start=true;
        D2D1_POINT_2F last{};
        float prior=0;
        for(auto const& point:stroke.at("points")) {
            D2D1_POINT_2F p{float((point.at("x").get<double>()-left)*scale),float((point.at("y").get<double>()-top)*scale)};
            float r=static_cast<float>(radius(point)*scale);
            if(!start) target->DrawLine(last,p,brush.get(),prior+r);
            target->FillEllipse(D2D1::Ellipse(p,r,r),brush.get());
            prior=r; last=p;start=false;
        }
    }
    check_hresult(target->EndDraw());
    Bytes bytes=png(f.get(),bitmap.get(),width,height),rgba(width*height*4);
    check_hresult(bitmap->CopyPixels(nullptr,width*4,static_cast<UINT>(rgba.size()),rgba.data()));
    for(size_t k=0;k<rgba.size();k+=4) std::swap(rgba[k],rgba[k+2]);
    auto bounds=[](double x,double y,double w,double h){
        return Json{{"x",x},{"y",y},{"width",w},{"height",h},{"unit","points"},{"origin","topLeft"}};
    };
    auto hash=sha256(source);
    metadata={{"sourceDrawingCanonicalSHA256",hash},{"sourceDrawingCanonicalByteCount",source.size()},
        {"sourceDrawingEncoding","Axiom sorted-key UTF-8 JSON, original point samples"},{"strokeIDs",ids},
        {"strokeCount",ids.size()},{"pointCount",count},{"nativeDrawingByteCount",source.size()},{"nativeDrawingSHA256",hash},
        {"drawingBounds",bounds(x0,y0,x1-x0,y1-y0)},{"renderBounds",bounds(left,top,w,h)},
        {"paddingPoints",12},{"requestedScale",scale},{"pixelWidth",width},{"pixelHeight",height},{"maximumPixelSide",2048},
        {"colorSpace","sRGB"},{"background","white"},{"darkUserInterfaceStyle",false},
        {"contextTransform",{scale,0,0,scale,-left*scale,-top*scale}},{"pngByteCount",bytes.size()},
        {"pngSHA256",sha256(bytes)},{"rgbaBytesSHA256",sha256(rgba)},
        {"nativeAPI","Windows Direct2D and WIC from canonical Axiom strokes, no separate ink archive"},
        {"elapsedMilliseconds",elapsed(began)}};
    return bytes;
}
Json plainText(View data,Json const& languages) {
    using namespace winrt::Windows::Media::Ocr;
    using namespace winrt::Windows::Graphics::Imaging;
    using namespace winrt::Windows::Storage::Streams;
    using winrt::Windows::Globalization::Language;
    OcrEngine reader{nullptr};
    if(languages.empty()) reader=OcrEngine::TryCreateFromUserProfileLanguages();
    else for(auto const& element:languages) {
        Language language(winrt::to_hstring(element.get<std::string>()));
        if(OcrEngine::IsLanguageSupported(language)) {reader=OcrEngine::TryCreateFromLanguage(language);break;}
    }
    if(!reader) throw std::runtime_error("The selected Windows OCR language is unavailable. Install a matching Windows language pack.");
    InMemoryRandomAccessStream stream;
    DataWriter writer(stream.GetOutputStreamAt(0));
    writer.WriteBytes(winrt::array_view<uint8_t const>(data.data(),data.data()+data.size()));
    writer.StoreAsync().get(); writer.FlushAsync().get(); writer.DetachStream();
    stream.Seek(0);
    auto decoder=BitmapDecoder::CreateAsync(stream).get();
    dimensions(decoder.PixelWidth(),decoder.PixelHeight());
    if(std::max(decoder.PixelWidth(),decoder.PixelHeight())>OcrEngine::MaxImageDimension())
        throw std::runtime_error("This image exceeds the Windows OCR dimension limit.");
    auto pixels=decoder.GetSoftwareBitmapAsync(BitmapPixelFormat::Bgra8,BitmapAlphaMode::Premultiplied).get();
    auto words=reader.RecognizeAsync(pixels).get();
    std::string lines;
    for(auto const& line:words.Lines()) { if(!lines.empty()) lines+='\n';lines+=winrt::to_string(line.Text()); }
    return {{"text",lines},{"language",winrt::to_string(reader.RecognizerLanguage().LanguageTag())}};
}
}
