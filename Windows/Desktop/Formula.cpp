#include "pch.h"
#include "Formula.h"

namespace studio {
FormulaBox layoutFormula(Json const& ast,float em,float scale,Theme const& theme) {
    Surface metrics(1,1,scale,theme,true);
    FormulaComposer composer([&](std::wstring const& text,float size) {
        auto measured=metrics.measure(text,size,true);
        return FormulaPoint{measured.x,measured.y};
    },[](std::string const& text) { return std::wstring(winrt::to_hstring(text)); });
    return composer.compose(ast,em);
}

std::unique_ptr<Surface> typeset(Json const& ast,float em,float maxWidth,float scale,Theme const& theme) {
    if (!ast.is_object()) return nullptr;
    try {
        auto box=layoutFormula(ast,em,scale,theme);
        if(!std::isfinite(box.width) || !std::isfinite(box.height) || box.width<=0 || box.height<=0 ||
           box.width+6>maxWidth || box.height>210) return nullptr;
        float w=std::ceil(box.width+6),h=std::ceil(box.height+4);
        auto buffer=std::make_unique<Surface>(w,h,scale,theme,true);
        for(auto& glyph:box.glyphs)
            buffer->label(glyph.value,{glyph.origin.x+3,glyph.origin.y+2},glyph.size,theme.foreground,true);
        for(auto l:box.lines) buffer->line({l.a.x+3,l.a.y+2},{l.b.x+3,l.b.y+2},theme.foreground,l.stroke);
        return buffer;
    } catch (std::length_error const&) { return nullptr; }
}

#if !defined(AXIOM_RENDER_LIBRARY)
winrt::Microsoft::UI::Xaml::Controls::Image formula(Json const& ast,std::wstring const& source,
    float em,float maxWidth,float scale,Theme const& theme) {
    using namespace winrt::Microsoft::UI::Xaml;
    if(source.size()>2048) return nullptr;
    auto buffer=typeset(ast,em,maxWidth,scale,theme);
    if(!buffer)return nullptr;
    Controls::Image image;
    image.Source(buffer->image());
    image.Width(buffer->width); image.Height(buffer->height);
    image.Stretch(Media::Stretch::Fill);
    image.HorizontalAlignment(HorizontalAlignment::Left);
    Automation::AutomationProperties::SetName(image,source);
    Controls::ToolTipService::SetToolTip(image,winrt::box_value(winrt::hstring(source)));
    return image;
}
#endif
}
