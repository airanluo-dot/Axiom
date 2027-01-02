// Exercise the production composer and numeric property helpers. On Windows,
// measurement and PNG output use the actual DirectWrite/Direct2D/WIC renderer.
#if defined(_WIN32)
#include "../Export/Native.h"
#include "../Desktop/Formula.h"
#include "../Desktop/WinHandle.h"
#else
#include "FormulaLayout.h"
#endif
#include "NumberInput.h"
#include <bit>
#include <climits>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <set>

using studio::Json;
namespace {
Json report=Json::array();
int failures=0;
void check(std::string const& name,bool passed,Json const& actual={}) {
    report.push_back({{"name",name},{"passed",passed},{"actual",actual}});
    if(!passed) ++failures;
}
std::string utf8(std::wstring const& text) {
#if defined(_WIN32)
    return winrt::to_string(text);
#else
    std::string result;
    for(auto c:text) {
        auto n=static_cast<uint32_t>(c);
        if(n<0x80) result+=char(n);
        else if(n<0x800) { result+=char(0xc0|(n>>6));result+=char(0x80|(n&63)); }
        else { result+=char(0xe0|(n>>12));result+=char(0x80|((n>>6)&63));result+=char(0x80|(n&63)); }
    }
    return result;
#endif
}
studio::FormulaBox layout(Json const& ast) {
#if defined(_WIN32)
    return studio::layoutFormula(ast,26,1,studio::Theme{});
#else
    studio::FormulaComposer composer([](std::wstring const& text,float size) {
        return studio::FormulaPoint{static_cast<float>(text.size())*size*.5f,size};
    },[](std::string const& text) { return std::wstring(text.begin(),text.end()); });
    return composer.compose(ast,26);
#endif
}
void formulas(Json const& fixtures,[[maybe_unused]] std::filesystem::path const& output) {
    for(auto const& fixture:fixtures) {
        auto name=fixture.at("name").get<std::string>();
        try {
            auto box=layout(fixture.at("ast"));
            std::sort(box.glyphs.begin(),box.glyphs.end(),[](auto const& a,auto const& b) {
                return a.origin.x<b.origin.x;
            });
            Json glyphs=Json::array(),positions=Json::array();
            for(auto const& glyph:box.glyphs) {
                glyphs.push_back(utf8(glyph.value));
                positions.push_back({{"glyph",utf8(glyph.value)},{"x",glyph.origin.x},{"y",glyph.origin.y},{"size",glyph.size}});
            }
            check(name+" glyph order and parentheses",glyphs==fixture.at("glyphs"),
                {{"source",fixture.at("source")},{"positions",positions},{"expected",fixture.at("glyphs")}});
            check(name+" finite visible layout",std::isfinite(box.width) && box.width>0 &&
                std::isfinite(box.height) && box.height>0,{{"width",box.width},{"height",box.height}});
            if(fixture.value("inline",true)) {
                bool ordered=true;
                for(size_t i=1;i<box.glyphs.size();++i)
                    ordered=ordered && box.glyphs[i-1].origin.x<box.glyphs[i].origin.x;
                check(name+" separate glyph positions",ordered,positions);
            }
#if defined(_WIN32)
            auto image=studio::typeset(fixture.at("ast"),26,1800,1,studio::Theme{});
            check(name+" native raster exists",image!=nullptr);
            if(image) {
                studio::Surface canvas(image->width+16,image->height+16,1,studio::Theme{});
                canvas.embed(*image,{8,8,8+image->width,8+image->height});
                auto pixels=canvas.rgb();
                size_t ink=0;
                for(size_t i=0;i+2<pixels.size();i+=3)
                    if(pixels[i]<200 || pixels[i+1]<200 || pixels[i+2]<200) ++ink;
                check(name+" native raster contains ink",ink>8,ink);
                canvas.save(output/(name+".png"));
            }
#endif
        } catch(std::exception const& error) { check(name+" layout exception",false,error.what()); }
    }
}
template<class F> bool rejected(F action) { try { action();return false; } catch(std::exception const&) { return true; } }
#if defined(_WIN32)
std::vector<uint8_t> fileBytes(std::filesystem::path const& path) {
    std::ifstream input(path,std::ios::binary);
    if(!input) throw std::runtime_error("Cannot read Surface::save fixture");
    std::vector<uint8_t> result{std::istreambuf_iterator<char>(input),std::istreambuf_iterator<char>()};
    if(input.bad()) throw std::runtime_error("Cannot finish reading Surface::save fixture");
    return result;
}
Json exportTemporaries(std::filesystem::path const& folder) {
    Json found=Json::array();
    for(auto const& item:std::filesystem::directory_iterator(folder))
        if(item.path().filename().wstring().starts_with(L".axiom-export-") && item.path().extension()==L".tmp")
            found.push_back(utf8(item.path().filename().wstring()));
    return found;
}
bool completePNG(std::filesystem::path const& path,std::vector<uint8_t> const& bytes,UINT width,UINT height) {
    constexpr std::array<uint8_t,8> signature{137,80,78,71,13,10,26,10};
    constexpr std::array<uint8_t,12> ending{0,0,0,0,73,69,78,68,174,66,96,130};
    if(bytes.size()<signature.size()+ending.size() ||
       !std::equal(signature.begin(),signature.end(),bytes.begin()) ||
       !std::equal(ending.begin(),ending.end(),bytes.end()-ending.size())) return false;
    winrt::com_ptr<IWICImagingFactory> images;
    winrt::check_hresult(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(images.put())));
    winrt::com_ptr<IWICBitmapDecoder> decoder;
    winrt::check_hresult(images->CreateDecoderFromFilename(path.c_str(),nullptr,GENERIC_READ,WICDecodeMetadataCacheOnLoad,decoder.put()));
    UINT frames=0,w=0,h=0;
    winrt::check_hresult(decoder->GetFrameCount(&frames));
    winrt::com_ptr<IWICBitmapFrameDecode> frame;
    winrt::check_hresult(decoder->GetFrame(0,frame.put()));
    winrt::check_hresult(frame->GetSize(&w,&h));
    if(frames!=1 || w!=width || h!=height) return false;
    winrt::com_ptr<IWICFormatConverter> converter;
    winrt::check_hresult(images->CreateFormatConverter(converter.put()));
    winrt::check_hresult(converter->Initialize(frame.get(),GUID_WICPixelFormat32bppBGRA,WICBitmapDitherTypeNone,
        nullptr,0,WICBitmapPaletteTypeCustom));
    std::vector<uint8_t> pixels(static_cast<size_t>(width)*height*4);
    // Copy the complete raster, rather than accepting only a readable PNG header.
    winrt::check_hresult(converter->CopyPixels(nullptr,width*4,static_cast<UINT>(pixels.size()),pixels.data()));
    return true;
}
void surfaceSaveFailure(std::filesystem::path const& output) {
    try {
        const auto path=output/L"SurfaceSave-Occupied.png";
        const std::vector<uint8_t> original{'A','x','i','o','m',0,'o','l','d',255,13,10,1,2,3,4};
        std::ofstream fixture(path,std::ios::binary|std::ios::trunc);
        fixture.write(reinterpret_cast<char const*>(original.data()),static_cast<std::streamsize>(original.size()));
        fixture.close();
        if(!fixture || fileBytes(path)!=original) throw std::runtime_error("Could not create exact original export bytes");
        studio::Surface surface(96,64,1,studio::Theme{});
        surface.label(L"2/4 = 1/2",{5,10},16,0x182233,true);
        const auto expected=surface.png();
        // Hold ordinary read access while explicitly sharing reads and writes.
        // A second write open is verified below; DELETE/replacement is denied.
        studio::native::Handle occupied(CreateFileW(path.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,
            nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
        studio::native::check(bool(occupied),"Hold Surface::save destination without delete sharing");
        studio::native::Handle writable(CreateFileW(path.c_str(),GENERIC_WRITE,
            FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
        check("Surface::save occupied fixture still permits ordinary writes",bool(writable));
        writable.closeChecked();
        studio::native::Handle removable(CreateFileW(path.c_str(),DELETE,
            FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
        const auto deleteError=GetLastError();
        check("Surface::save fixture denies replacement access",!removable && deleteError==ERROR_SHARING_VIOLATION,deleteError);
        removable.closeChecked();
        // DELETE-open and MoveFileExW do not necessarily report the same code.
        // The real Windows runner reports 32 for the former and 5 for rename.
        // Use a separate pair of files under the identical sharing lock, and
        // require Surface::save to report that exact platform rename error.
        const auto controlSource=output/L"SurfaceSave-RenameControl.tmp";
        const auto controlTarget=output/L"SurfaceSave-RenameControl.png";
        auto writeControl=[](std::filesystem::path const& file,std::vector<uint8_t> const& bytes) {
            std::ofstream stream(file,std::ios::binary|std::ios::trunc);
            stream.write(reinterpret_cast<char const*>(bytes.data()),static_cast<std::streamsize>(bytes.size()));
            stream.close();
            if(!stream || fileBytes(file)!=bytes) throw std::runtime_error("Cannot create the exact rename control bytes");
        };
        writeControl(controlSource,expected); writeControl(controlTarget,original);
        studio::native::Handle controlLock(CreateFileW(controlTarget.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,
            nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr));
        studio::native::check(bool(controlLock),"Hold independent rename control without delete sharing");
        const auto controlMoved=MoveFileExW(controlSource.c_str(),controlTarget.c_str(),MOVEFILE_WRITE_THROUGH|MOVEFILE_REPLACE_EXISTING);
        const auto renameError=controlMoved?ERROR_SUCCESS:GetLastError();
        check("Win32 rename control reports occupied replacement failure",!controlMoved && renameError!=ERROR_SUCCESS,
            {{"moved",controlMoved!=FALSE},{"code",renameError}});
        check("Win32 rename control failure preserves source and destination bytes",!controlMoved &&
            fileBytes(controlSource)==expected && fileBytes(controlTarget)==original);
        controlLock.closeChecked();
        const auto controlRetried=MoveFileExW(controlSource.c_str(),controlTarget.c_str(),MOVEFILE_WRITE_THROUGH|MOVEFILE_REPLACE_EXISTING);
        const auto retryError=controlRetried?ERROR_SUCCESS:GetLastError();
        check("Win32 rename control succeeds after releasing the same lock",controlRetried &&
            fileBytes(controlTarget)==expected && !std::filesystem::exists(controlSource),
            {{"moved",controlRetried!=FALSE},{"code",retryError}});
        if(std::filesystem::exists(controlSource))
            studio::native::check(DeleteFileW(controlSource.c_str())!=FALSE,"Remove rename control source");
        studio::native::check(DeleteFileW(controlTarget.c_str())!=FALSE,"Remove rename control target");
        bool threw=false;
        int code=0;
        std::string error;
        try { surface.save(path); }
        catch(std::system_error const& failure) { threw=true;code=failure.code().value();error=failure.what(); }
        catch(winrt::hresult_error const& failure) { threw=true;code=failure.code().value;error=winrt::to_string(failure.message()); }
        catch(std::exception const& failure) { threw=true;error=failure.what(); }
        check("production Surface::save reports occupied replacement failure",threw && !controlMoved &&
            renameError!=ERROR_SUCCESS && code==static_cast<int>(renameError),
            {{"threw",threw},{"code",code},{"controlRenameCode",renameError},{"message",error}});
        const auto unchanged=fileBytes(path);
        check("production Surface::save failure preserves every old byte",unchanged==original,
            {{"expected",original},{"actual",unchanged}});
        auto temporaries=exportTemporaries(output);
        check("production Surface::save failure removes its temporary file",temporaries.empty(),temporaries);
        occupied.closeChecked();
        surface.save(path);
        const auto saved=fileBytes(path);
        check("production Surface::save succeeds after releasing the destination",saved==expected && saved!=original,
            {{"encodedBytes",expected.size()},{"savedBytes",saved.size()}});
        check("production Surface::save writes a complete decodable PNG",completePNG(path,saved,surface.pixelWidth(),surface.pixelHeight()),
            {{"width",surface.pixelWidth()},{"height",surface.pixelHeight()},{"bytes",saved.size()}});
        temporaries=exportTemporaries(output);
        check("production Surface::save success leaves no temporary file",temporaries.empty(),temporaries);
    } catch(winrt::hresult_error const& error) { check("Surface::save regression setup or completion",false,winrt::to_string(error.message())); }
      catch(std::exception const& error) { check("Surface::save regression setup or completion",false,error.what()); }
}
#endif
void numbers() {
    for(auto input:{"1/2","1+2","90deg","+-3","++3","--3","nan","inf","-inf","1e309","1e-9999",""," ","3 junk","0x1p2"})
        check(std::string("reject numeric ")+input,rejected([&]{studio::parseNumber(input);}));
    check("accept decimal and exponent",studio::parseNumber(" \t+1.25e2\r\n")==125 && studio::parseNumber("-.5")==-.5);
    check("reject floating range underflow",rejected([]{studio::parseNumber("-0.1",0,1);}));
    check("reject floating range overflow",rejected([]{studio::parseNumber("1.1",0,1);}));
    check("accept inclusive floating bounds",studio::parseNumber("0",0,1)==0 && studio::parseNumber("1",0,1)==1);
    for(auto input:{"15.9","15.0000000000000001","1/2","1e1","+-3","2147483648","nan",""})
        check(std::string("reject integer ")+input,rejected([&]{studio::parseInteger(input,INT_MIN,INT_MAX);}));
    check("integer domain bounds",studio::parseInteger("+15",1,256)==15 &&
        rejected([]{studio::parseInteger("0",1,256);}) && rejected([]{studio::parseInteger("257",1,256);}));
    for(double value:{0.,-0.,.1,1.0000000000000002,1.0000000000000004,
            std::numeric_limits<double>::denorm_min(),std::numeric_limits<double>::max(),-std::numeric_limits<double>::max()}) {
        auto text=studio::editNumber(value);
        auto parsed=studio::parseNumber(text);
        check("editable binary64 roundtrip "+text,std::bit_cast<uint64_t>(parsed)==std::bit_cast<uint64_t>(value),text);
    }
    check("adjacent editable doubles remain distinct",studio::editNumber(1.0000000000000002)!=studio::editNumber(1.0000000000000004));
    check("nonfinite defaults are rejected",rejected([]{studio::editNumber(std::numeric_limits<double>::infinity());}));
    auto step=studio::axisStep(1.000004-1.,800);
    std::set<std::string> unique;
    Json labels=Json::array();
    bool accurate=true;
    for(int i=1;i<8;++i) {
        double value=1.+i*step;
        auto label=studio::axisLabel(value,step);
        labels.push_back(label); unique.insert(label);
        accurate=accurate && std::abs(studio::parseNumber(label)-value)<step*.1;
    }
    check("800px narrow range has seven distinct accurate labels",step>0 && unique.size()==7 && accurate,
        {{"step",step},{"labels",labels}});
    check("axis quarter-step precision",studio::axisLabel(1.00000025,0.00000025)=="1.00000025");
    check("axis invalid span is rejected",studio::axisStep(0,800)==0 && studio::axisStep(-1,800)==0 &&
        studio::axisStep(std::numeric_limits<double>::infinity(),800)==0);
}
}
#if defined(_WIN32)
int wmain(int argc,wchar_t** argv) {
#else
int main(int argc,char** argv) {
#endif
    if(argc!=3) { std::cerr<<"presentation fixtures.json output-directory\n";return 2; }
#if defined(_WIN32)
    winrt::init_apartment(winrt::apartment_type::single_threaded);
#endif
    std::filesystem::path output(argv[2]);
    std::filesystem::create_directories(output);
    std::ifstream input{std::filesystem::path(argv[1])};
    Json fixtures;input>>fixtures;
    numbers();
    formulas(fixtures,output);
#if defined(_WIN32)
    surfaceSaveFailure(output);
    studio::Surface surface(800,400,1,studio::Theme{});
    studio::Graph graph;
    graph.bounds={1,1.000004,-1,1,800,400};
    graph.draw(surface,Json{{"settings",{{"showGrid",true}}}},false,false);
    surface.save(output/"NarrowAxis.png");
    char const* environment="Windows native DirectWrite/Direct2D/WIC";
#else
    char const* environment="Linux portable production layout with deterministic metrics; no Windows raster result";
#endif
    Json result={{"environment",environment},{"checks",report},{"failures",failures},{"passed",failures==0}};
    std::ofstream(output/"Presentation.json")<<result.dump(2)<<'\n';
    std::cout<<result.dump(2)<<'\n';
    return failures?1:0;
}
