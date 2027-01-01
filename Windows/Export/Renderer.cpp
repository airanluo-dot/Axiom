#include "Native.h"
#include "Paper.h"
#include "../Desktop/Formula.h"
#include <roapi.h>

namespace studio {
using winrt::check_hresult;
using winrt::com_ptr;

namespace {
std::wstring wide(std::string const& value) { return std::wstring(winrt::to_hstring(value)); }
constexpr float width=816, height=1056, margin=46, scale=2.25f;
constexpr float content=width-2*margin;
constexpr float endOfPage=height-65;

struct DocumentLayout {
    Json const& state;
    std::string only;
    std::unique_ptr<Paper> paper;
    std::unique_ptr<Surface> canvas;
    unsigned pageCount=0;
    float cursor=0;
    const Theme palette{};

    DocumentLayout(Json const& data,bool pdf) :state(data.at("scene")),only(text(data,"only")) {
        if(pdf) paper=std::make_unique<Paper>();
    }
    void flush() {
        if(!canvas) return;
        if(!paper) throw std::runtime_error("PNG cannot contain more than one page. Choose PDF or export a selected graph.");
        paper->page(canvas->rgb(),canvas->pixelWidth(),canvas->pixelHeight());
        canvas.reset();
    }
    void page() {
        flush();
        if(++pageCount>256) throw std::runtime_error("Select fewer blocks for a PDF of at most 256 pages.");
        canvas=std::make_unique<Surface>(width,height,scale,palette);
        canvas->label(L"Axiom",{margin,23},14,palette.accent,false,true);
        canvas->line({margin,50},{width-margin,50},palette.major);
        canvas->line({margin,height-48},{width-margin,height-48},palette.major);
        canvas->label(std::to_wstring(pageCount),{width-margin-18,height-39},12,palette.muted);
        cursor=66;
    }
    void reserve(float amount) {if (cursor+amount>endOfPage) page();}
    void paragraph(std::wstring const& value,float em,uint32_t color,bool strong=false) {
        if(value.size()>1000000) throw std::length_error("Text exceeds the per-block export limit.");
        size_t offset=0;
        while(offset<value.size()) {
            auto last=value.find_first_of(L"\r\n",offset);
            if(last==std::wstring::npos) last=value.size();
            do {
                size_t first=0,limit=std::min<size_t>(last-offset,512);
                while(first<limit) {
                    size_t mid=(first+limit+1)/2;
                    if(canvas->measure(value.substr(offset,mid),em,false,strong).x<=content-4) first=mid;
                    else limit=mid-1;
                }
                if(offset<last && !first) first=1;
                if(offset+first<last && first>1 && IS_HIGH_SURROGATE(value[offset+first-1])) --first;
                std::wstring line=value.substr(offset,first);
                float space=std::max(em*1.45f,canvas->measure(line,em,false,strong).y+3);
                reserve(space);
                if(!line.empty()) canvas->label(line,{margin,cursor},em,color,false,strong);
                cursor+=space;
                offset+=first;
            } while(offset<last);
            if(offset<value.size() && value[offset]==L'\r') ++offset;
            if(offset<value.size() && value[offset]==L'\n') ++offset;
        }
    }
    void image(Encoded const& bytes) {
        if(bytes.empty() || bytes.size()>64*1024*1024) throw std::runtime_error("Invalid image asset for export.");
        com_ptr<IWICImagingFactory> wic;
        check_hresult(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(wic.put())));
        com_ptr<IWICStream> stream;
        check_hresult(wic->CreateStream(stream.put()));
        check_hresult(stream->InitializeFromMemory(const_cast<uint8_t*>(bytes.data()),static_cast<DWORD>(bytes.size())));
        com_ptr<IWICBitmapDecoder> reader;
        check_hresult(wic->CreateDecoderFromStream(stream.get(),nullptr,WICDecodeMetadataCacheOnLoad,reader.put()));
        com_ptr<IWICBitmapFrameDecode> frame;
        check_hresult(reader->GetFrame(0,frame.put()));
        UINT w=0,h=0;
        check_hresult(frame->GetSize(&w,&h));
        if(!w || !h || w>16384 || h>16384 || uint64_t(w)*h>32000000) throw std::runtime_error("Image outside the export pixel budget.");
        com_ptr<IWICFormatConverter> data;
        check_hresult(wic->CreateFormatConverter(data.put()));
        check_hresult(data->Initialize(frame.get(),GUID_WICPixelFormat32bppPBGRA,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
        auto factor=std::min({content/w,720.f/h,1.f});
        reserve(h*factor+6);
        canvas->drawBitmap(data.get(),{margin,cursor,margin+w*factor,cursor+h*factor});
        cursor+=h*factor+6;
    }
    void asset(Json const& file) {
        auto const& base64=file.at("data").get_ref<std::string const&>();
        DWORD size=0;
        if(base64.size()>96*1024*1024 ||
           !CryptStringToBinaryA(base64.c_str(),static_cast<DWORD>(base64.size()),CRYPT_STRING_BASE64,nullptr,&size,nullptr,nullptr))
            throw std::runtime_error("Cannot unpack the attachment.");
        Encoded bytes(size);
        winrt::check_bool(CryptStringToBinaryA(base64.c_str(),static_cast<DWORD>(base64.size()),CRYPT_STRING_BASE64,
            bytes.data(),&size,nullptr,nullptr));
        auto type=text(file,"mimeType");
        if (type=="application/pdf") {
            using namespace winrt::Windows::Storage::Streams;
            using namespace winrt::Windows::Data::Pdf;
            InMemoryRandomAccessStream stream;
            DataWriter writer(stream.GetOutputStreamAt(0));
            writer.WriteBytes(winrt::array_view<uint8_t const>(bytes));
            writer.StoreAsync().get(); writer.FlushAsync().get(); writer.DetachStream(); stream.Seek(0);
            auto pdf=PdfDocument::LoadFromStreamAsync(stream).get();
            if(!pdf.PageCount() || pdf.PageCount()>128) throw std::runtime_error("Embedded PDF requires 1 to 128 pages.");
            for(uint32_t i=0;i<pdf.PageCount();++i) {
                auto page=pdf.GetPage(i);
                InMemoryRandomAccessStream data;
                auto sz=page.Size();
                if(!(sz.Width>0 && sz.Height>0)) throw std::runtime_error("Invalid PDF page dimensions.");
                float factor=std::min(1600.f/sz.Width,1800.f/sz.Height);
                PdfPageRenderOptions options;
                options.DestinationWidth(std::max(1u,static_cast<unsigned>(sz.Width*factor)));
                options.DestinationHeight(std::max(1u,static_cast<unsigned>(sz.Height*factor)));
                page.RenderToStreamAsync(data,options).get();
                if(!data.Size() || data.Size()>64*1024*1024) throw std::runtime_error("Invalid embedded PDF page.");
                DataReader reader(data.GetInputStreamAt(0));
                auto got=reader.LoadAsync(static_cast<uint32_t>(data.Size())).get();
                Encoded raster(got);
                reader.ReadBytes(winrt::array_view<uint8_t>(raster));
                image(raster);
                page.Close();
            }
        } else if(type=="image/svg+xml") throw std::runtime_error("Keep the SVG attachment in the editable document or export it as PNG first.");
        else image(bytes);
    }
    void table(Json const& data) {
        auto const& columns=data.at("columns");
        std::wstring header;
        for(auto const& title:columns) {if(!header.empty())header+=L"    |    ";header+=wide(title.get<std::string>());}
        paragraph(header,15,palette.foreground,true);
        size_t row=0;
        for(auto const& values:data.at("rows")) {
            std::wstring line=std::to_wstring(++row)+L"    ";
            for(size_t i=0;i<values.size();++i) {
                if(i)line+=L"     ";
                line+=wide(columns.at(i).get<std::string>())+L" = "+wide(values[i].get<std::string>());
            }
            paragraph(line,14,palette.foreground);
        }
    }
    void graph(bool spatial) {
        constexpr float graphHeight=442;
        reserve(graphHeight+24);
        Surface plot(content,graphHeight,scale,palette);
        Graph painter;
        painter.bounds=Bounds::from(state,content,graphHeight);
        painter.draw(plot,state,spatial);
        canvas->embed(plot,{margin,cursor,width-margin,cursor+graphHeight});
        cursor+=graphHeight+16;
    }
    Encoded render(Json const& assets) {
        page();
        paragraph(wide(text(state,"title")),25,palette.foreground,true);
        cursor+=14;
        bool planar=false,spatial=false;
        for(auto const& row:state.at("rows")) {
            auto kind=text(row,"kind"),id=text(row,"id");
            if(!only.empty() && id!=only) continue;
            reserve(65);
            auto title=wide(text(row,"title"));
            if(!flag(row,"enabled")) title=L"[停用] "+title;
            if(!title.empty()) paragraph(title,16,palette.muted,true);
            if(kind=="table") table(row.at("table"));
            else if(kind=="image") {
                paragraph(wide(text(row,"assetName")),14,palette.muted);
                asset(assets.at(id));
            } else if(kind=="slider") {
                auto const& s=member(row,"slider");
                paragraph(wide(text(row,"source")+" = "+displayNumber(number(s,"value"),15)+"   ["+
                    displayNumber(number(s,"minimum"),15)+", "+displayNumber(number(s,"maximum"),15)+"]"),18,palette.foreground);
            } else if(kind!="geometry") {
                auto source=wide(text(row,"source"));
                auto formula=typeset(member(row,"ast"),22,content,scale,palette);
                auto color=palette.color(text(member(row,"style"),"color","#132338"));
                if(formula) {
                    reserve(formula->height+5);
                    if(kind=="plot2D" || kind=="plot3D") canvas->dot({margin-12,cursor+formula->height/2},4,color);
                    canvas->embed(*formula,{margin,cursor,margin+formula->width,cursor+formula->height});
                    cursor+=formula->height+4;
                } else if(!source.empty()) paragraph(source,kind=="note"?15.f:17.f,palette.foreground);
                if(row.contains("interval")) paragraph(L"Δt = "+wide(displayNumber(number(row,"interval")))+L" s",14,palette.muted);
            }
            if(!text(row,"value").empty() && text(row,"value")!=text(row,"source"))
                paragraph(L"=  "+wide(text(row,"value")),17,palette.accent,true);
            if(!text(row,"error").empty()) paragraph(wide(text(row,"error")),14,0xAD2F1B);
            cursor+=10;
        }
        for(auto const& layer:member(state,"layers")) {
            if(number(layer,"dimension")==3) spatial=true;
            else planar=true;
        }
        if(planar) graph(false);
        if(spatial) graph(true);
        if(!paper) return canvas->png();
        flush();
        return paper->bytes();
    }
};
struct Apartment {
    Apartment(){check_hresult(RoInitialize(RO_INIT_MULTITHREADED));}
    ~Apartment(){RoUninitialize();}
};
}
}

extern "C" __declspec(dllexport) int axiom_render_v1(
    uint8_t const* input,size_t count,int pdf,uint8_t** data,size_t* length) noexcept {
    using namespace studio;
    if(!data || !length || !input || !count)return -1;
    try {
        Encoded result;
        std::string message;
        try {
            Apartment apartment;
            auto document=Json::parse(input,input+count);
            if(auto id=text(document,"only");!id.empty()) {
                auto& scene=document["scene"];
                auto& layers=scene["layers"];
                std::erase_if(layers.get_ref<Json::array_t&>(),[&](auto const& item){return text(item,"id")!=id;});
                scene["features"]=Json::array();
            }
            DocumentLayout output(document,pdf!=0);
            result=output.render(member(document,"assets"));
        } catch(winrt::hresult_error const& e) {message=winrt::to_string(e.message());}
          catch(std::exception const& e){message=e.what();}
        bool ok=message.empty() && !result.empty();
        if(!ok) result.assign(message.begin(),message.end());
        *data=static_cast<uint8_t*>(HeapAlloc(GetProcessHeap(),0,result.size()));
        if(!*data)return -1;
        memcpy(*data,result.data(),result.size()); *length=result.size();
        return ok?0:1;
    } catch(...) { return -1; }
}
