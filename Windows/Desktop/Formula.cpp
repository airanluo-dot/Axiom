#include "pch.h"
#include "Formula.h"

namespace studio {
namespace {
struct Glyph { std::wstring value; Point origin; float size; };
struct Rule { Point a,b; float stroke; };
struct Box {
    float width=0,height=0,axis=0;
    std::vector<Glyph> glyphs;
    std::vector<Rule> lines;
    void paste(Box&& b,float x,float y) {
        for(auto& g:b.glyphs) {
            g.origin.x+=x; g.origin.y+=y;
            glyphs.push_back(std::move(g));
        }
        for(auto line:b.lines) {
            line.a.x+=x; line.a.y+=y;line.b.x+=x;line.b.y+=y;
            lines.push_back(line);
        }
    }
    void next(Box b,float gap=0) {
        float before=std::max(0.f,b.axis-axis);
        if(before>0) {
            for(auto& glyph:glyphs) glyph.origin.y+=before;
            for(auto& line:lines) { line.a.y+=before; line.b.y+=before; }
            height+=before;axis+=before;
        }
        float offset=axis-b.axis;
        height=std::max(height,b.height+offset);
        float start=width+gap;
        width=start+b.width;
        paste(std::move(b),start,offset);
    }
};
float scriptSize(float em) { return std::max(10.5f,em*.74f); }
std::wstring wide(std::string const& s) {return std::wstring(winrt::to_hstring(s));}
std::wstring pretty(std::string const& token) {
    if(token=="*")return L"·";
    if(token=="-")return L"−";
    if(token=="<=")return L"≤";
    if(token==">=")return L"≥";
    if(token=="!=")return L"≠";
    if(token=="==")return L"=";
    if(token=="pi")return L"π";
    if(token=="theta")return L"θ";
    if(token=="phi")return L"φ";
    if(token=="rho")return L"ρ";
    if(token=="infinity")return L"∞";
    return wide(token);
}
int strength(std::string const& op) {
    if(op=="^") return 5;
    if(op=="*" || op=="/" || op=="%") return 3;
    if(op=="+" || op=="-") return 2;
    return 1;
}
class Composer {
    Surface& metrics;
    size_t budget=768;
    Box literal(std::wstring const& s,float em) {
        auto size=metrics.measure(s,em,true);
        Box b;
        b.width=size.x; b.height=size.y;b.axis=size.y*.52f;
        b.glyphs.push_back({s,{0,0},em});
        return b;
    }
    Box fence(Box inside,float em,std::wstring const& open=L"(",std::wstring const& close=L")") {
        auto size=std::clamp(inside.height*.71f,em,em*2.5f);
        auto b=literal(open,size); b.next(std::move(inside),1); b.next(literal(close,size),1);
        return b;
    }
    Box script(Box base,Box detail,float em,bool sub) {
        float raise=sub?0:std::max(em*.22f,detail.height-base.axis*.72f);
        float y=sub?base.axis+em*.06f:0.f;
        Box result;
        result.width=base.width+detail.width+1;
        result.height=std::max(raise+base.height,y+detail.height);
        result.axis=base.axis+raise;
        result.paste(std::move(detail),base.width+1,y);
        result.paste(std::move(base),0,raise);
        return result;
    }
    Box fraction(Box a,Box b,float em) {
        Box result;
        float gap=em*.12f;
        result.width=std::max(a.width,b.width)+em*.44f;
        result.axis=a.height+gap;
        result.height=result.axis+b.height+gap;
        result.lines.push_back({{1,result.axis},{result.width-1,result.axis},std::max(1.f,.062f*em)});
        result.paste(std::move(a),(result.width-a.width)/2,0);
        result.paste(std::move(b),(result.width-b.width)/2,result.axis+gap);
        return result;
    }
    Box radical(Box child,float em) {
        Box b;
        float left=em*.72f;
        b.height=child.height+4; b.width=left+child.width+4; b.axis=child.axis+4;
        b.lines={{{0,b.axis},{left*.23f,b.axis-2},1.2f},
                 {{left*.23f,b.axis-2},{left*.5f,b.height-2},1.8f},
                 {{left*.5f,b.height-2},{left,1.5f},1.1f},{{left,1.5f},{b.width,1.5f},1.2f}};
        b.paste(std::move(child),left+2,4);
        return b;
    }
    Box matrix(Json const& rows,float em,int depth) {
        if (rows.empty() || rows.size()>16) throw std::length_error("matrix");
        size_t cols=member(rows[0],"arguments").size();
        if (!cols || cols>16) throw std::length_error("columns");
        std::vector<float> widths(cols), up(rows.size()), down(rows.size());
        std::vector<Box> parts;
        size_t i=0;
        for(auto const& row:rows) {
            auto const& cells=member(row,"arguments");
            if(text(row,"kind")!="list" || cells.size()!=cols) throw std::length_error("cells");
            for(size_t j=0;j<cols;++j) {
                auto part=compose(cells[j],em*.9f,0,depth+1);
                widths[j]=std::max(widths[j],part.width);
                up[i]=std::max(up[i],part.axis); down[i]=std::max(down[i],part.height-part.axis);
                parts.push_back(std::move(part));
            }
            ++i;
        }
        Box b;
        float y=1;
        for(i=0;i<rows.size();++i) {
            float x=em*.47f;
            for(size_t j=0;j<cols;++j) {
                auto& part=parts[i*cols+j];
                b.paste(std::move(part),x+(widths[j]-part.width)/2,y+up[i]-part.axis);
                x+=widths[j]+em*.7f;
            }
            b.width=x+em*.2f;
            y+=up[i]+down[i]+2;
        }
        b.height=y; b.axis=y/2;
        for(auto side:{-1,1}) {
            float x=side<0?1.f:b.width-1;
            b.lines.push_back({{x,1},{x,y-1},1.4f});
            b.lines.push_back({{x,1},{x-side*5.f,1},1.4f});
            b.lines.push_back({{x,y-1},{x-side*5.f,y-1},1.4f});
        }
        return b;
    }
public:
    explicit Composer(Surface& surface):metrics(surface){}
    Box compose(Json const& node,float em,int parent=0,int depth=0) {
        if (!budget-- || depth>64) throw std::length_error("formula");
        auto kind=text(node,"kind"), op=text(node,"operation"), name=text(node,"name");
        auto const& args=member(node,"arguments");
        if(kind=="number") {
            auto const& precise=member(node,"value");
            auto den=text(precise,"denominator");
            auto a=wide(text(precise,"numerator"));
            if(a.empty() || den.empty()) throw std::length_error("value");
            if(den=="1") return literal(a,em);
            return fraction(literal(a,em*.9f),literal(wide(den),em*.9f),em);
        }
        if(kind=="real") return literal(wide(member(node,"value").dump()),em);
        if(kind=="symbol") {
            auto i=name.find('_');
            if(i!=std::string::npos && i && i+1<name.size())
                return script(literal(pretty(name.substr(0,i)),em),literal(pretty(name.substr(i+1)),scriptSize(em)),em,true);
            return literal(pretty(name),em);
        }
        if(kind=="unary") {
            auto b=literal(pretty(op),em);
            b.next(compose(member(node,"value"),em,4,depth+1));
            return parent>=5?fence(std::move(b),em):b;
        }
        if(kind=="binary") {
            auto const& l=member(node,"left");
            auto const& r=member(node,"right");
            int level=strength(op);
            if(op=="/") return fraction(compose(l,std::max(11.f,em*.9f),0,depth+1),
                compose(r,std::max(11.f,em*.9f),0,depth+1),em);
            auto b=compose(l,em,op=="^"?6:level,depth+1);
            if(op=="^") b=script(std::move(b),compose(r,scriptSize(em),0,depth+1),em,false);
            else {
                b.next(literal(pretty(op),em),em*.2f);
                b.next(compose(r,em,level+(op=="-" || op=="%" || level==1),depth+1),em*.2f);
            }
            return level<parent?fence(std::move(b),em):b;
        }
        if(kind=="call" || kind=="list") {
            if(name=="sqrt" && args.size()==1) return radical(compose(args[0],em,0,depth+1),em);
            if(name=="matrix" && args.size()==1 && text(args[0],"kind")=="list")
                return matrix(member(args[0],"arguments"),em,depth+1);
            Box list;
            for(auto const& part:args) {
                if(list.width) list.next(literal(L", ",em));
                list.next(compose(part,em,0,depth+1));
            }
            if(kind=="list") return fence(std::move(list),em,L"[",L"]");
            if(name=="point") return fence(std::move(list),em);
            if(name=="abs" && args.size()==1) return fence(std::move(list),em,L"|",L"|");
            auto b=literal(pretty(name),em); b.next(fence(std::move(list),em),1);return b;
        }
        if(kind=="piecewise") {
            std::vector<Box> rows;
            for(auto const& piece:member(node,"branches")) {
                auto row=compose(member(piece,"value"),em*.9f,0,depth+1);
                row.next(literal(L",",em)); row.next(compose(member(piece,"condition"),em*.9f,0,depth+1),em*.6f);
                rows.push_back(std::move(row));
            }
            if(!member(node,"otherwise").is_null()) {
                auto row=compose(node["otherwise"],em*.9f,0,depth+1);
                row.next(literal(L",  其他",em*.75f)); rows.push_back(std::move(row));
            }
            Box group;
            for(auto& row:rows) {
                group.width=std::max(group.width,row.width); group.paste(std::move(row),0,group.height);
                group.height+=row.height+1;
            }
            group.axis=group.height/2;
            auto b=literal(L"{",group.height*.76f); b.next(std::move(group)); return b;
        }
        throw std::length_error("unsupported");
    }
};
}

std::unique_ptr<Surface> typeset(Json const& ast,float em,float maxWidth,float scale,Theme const& theme) {
    if (!ast.is_object()) return nullptr;
    try {
        Surface metrics(1,1,scale,theme,true);
        auto box=Composer(metrics).compose(ast,em);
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
