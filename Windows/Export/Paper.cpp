#include "Paper.h"
#include <hpdf.h>

namespace studio {
static void require(bool valid) {
    if (!valid) throw std::runtime_error("Could not encode the PDF document");
}
Paper::Paper() :handle(HPDF_New(nullptr,nullptr)) {
    require(handle!=nullptr);
    if(HPDF_SetCompressionMode(static_cast<HPDF_Doc>(handle),HPDF_COMP_ALL)!=HPDF_OK) {
        HPDF_Free(static_cast<HPDF_Doc>(handle));
        throw std::runtime_error("The PDF encoder with zlib compression is required");
    }
}
Paper::~Paper() { HPDF_Free(static_cast<HPDF_Doc>(handle)); }
void Paper::page(Encoded const& rgb, unsigned width, unsigned height) {
    auto doc=static_cast<HPDF_Doc>(handle);
    require(width>=1 && height>=1 && width<=16384 && height<=16384 && rgb.size()==3ULL*width*height);
    auto page=HPDF_AddPage(doc);
    require(page!=nullptr);
    float w=612, h=w*float(height)/float(width);
    require(HPDF_Page_SetWidth(page,w)==HPDF_OK && HPDF_Page_SetHeight(page,h)==HPDF_OK);
    auto bitmap=HPDF_LoadRawImageFromMem(doc,rgb.data(),width,height,HPDF_CS_DEVICE_RGB,8);
    require(bitmap!=nullptr);
    require(HPDF_Page_DrawImage(page,bitmap,0,0,w,h)==HPDF_OK);
}
Encoded Paper::bytes() {
    auto doc=static_cast<HPDF_Doc>(handle);
    require(HPDF_SaveToStream(doc)==HPDF_OK);
    HPDF_UINT32 size=HPDF_GetStreamSize(doc);
    require(size>0 && size<=512*1024*1024);
    Encoded out(size);
    require(HPDF_ResetStream(doc)==HPDF_OK);
    require(HPDF_ReadFromStream(doc,out.data(),&size)==HPDF_OK && size==out.size());
    return out;
}
}
