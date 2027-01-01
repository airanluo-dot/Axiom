#include "Vision.h"
#include <windows.h>
#include <bcrypt.h>
#include <roapi.h>
#include <winrt/base.h>
#include <cstring>
#include <mutex>
extern "C" IMAGE_DOS_HEADER __ImageBase;

namespace axvision {
std::string sha256(View bytes) {
    BCRYPT_ALG_HANDLE algorithm=nullptr;
    if (bytes.size()>UINT32_MAX || BCryptOpenAlgorithmProvider(&algorithm,BCRYPT_SHA256_ALGORITHM,nullptr,0)<0)
        throw std::runtime_error("Could not open Windows SHA256 provider");
    std::array<uint8_t,32> digest{};
    auto status=BCryptHash(algorithm,nullptr,0,const_cast<PUCHAR>(bytes.data()),
        static_cast<ULONG>(bytes.size()),digest.data(),static_cast<ULONG>(digest.size()));
    BCryptCloseAlgorithmProvider(algorithm,0);
    if(status<0) throw std::runtime_error("Could not check offline file digest");
    char const* digits="0123456789abcdef";
    std::string text;
    for(uint8_t b:digest) { text+=digits[b>>4];text+=digits[b&15]; }
    return text;
}
namespace {
Path modelDirectory() {
    std::wstring path(32768,0);
    auto n=GetModuleFileNameW(reinterpret_cast<HMODULE>(&__ImageBase),path.data(),static_cast<DWORD>(path.size()));
    if(!n || n>=path.size()) throw std::runtime_error("Unable to locate AxiomVision.dll");
    path.resize(n);
    return Path(path).parent_path();
}
struct Apartment {
    Apartment() { winrt::check_hresult(RoInitialize(RO_INIT_MULTITHREADED)); }
    ~Apartment(){RoUninitialize();}
};
Json recognize(View payload,bool drawing,bool math,int steps,double seconds,char const* languages) {
    Apartment apartment;
    if(payload.empty() || payload.size()>64*1024*1024) throw std::runtime_error("Invalid recognition source");
    if(!math && !drawing) return plainText(payload,Json::parse(languages));
    auto began=Clock::now();
    Bytes png;
    Json reply=Json::object();
    if(drawing) { png=ink(payload,reply["drawing"]); payload=View(png); }
    auto raster=decode(payload);
    Json metadata;
    auto pixels=prepare(raster,metadata);
    auto imageHash=sha256(payload);
    auto preparation=elapsed(began);
    auto output=formula(modelDirectory(),pixels,steps,seconds,began);
    output["preprocessingMilliseconds"]=preparation;
    output["preprocessing"]=std::move(metadata);
    output["imageSHA256"]=imageHash;
    reply["formula"]=std::move(output);
    return reply;
}
}
}

extern "C" __declspec(dllexport) char* axiom_vision_recognize_v1(
    const uint8_t* data,size_t count,int drawing,int formula,int steps,double seconds,const char* languages) noexcept {
    using namespace axvision;
    try {
        Json response;
        try {
            response=recognize({data,count},drawing!=0,formula!=0,steps,seconds,languages);
        } catch(winrt::hresult_error const& e) {
            response={{"error",winrt::to_string(e.message())+" ("+std::to_string(e.code().value)+")"}};
        } catch(std::exception const& e) {
            response={{"error",e.what()}};
        }
        auto encoded=response.dump(-1,' ',false,Json::error_handler_t::replace);
        auto* result=static_cast<char*>(HeapAlloc(GetProcessHeap(),0,encoded.size()+1));
        if(result) std::memcpy(result,encoded.c_str(),encoded.size()+1);
        return result;
    } catch(...) { return nullptr; }
}
