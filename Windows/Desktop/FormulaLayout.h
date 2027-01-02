#pragma once
#include <algorithm>
#include <cmath>
#include <functional>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>
#include <json.hpp>
#include "Presentation.h"

namespace studio {
// These are the same glyph positions consumed by the native DirectWrite /
// Direct2D renderer. Keeping composition independent of the platform permits
// geometry assertions without evaluating expressions or reparsing their text.
struct FormulaPoint { float x=0,y=0; };
using FormulaMeasure=std::function<FormulaPoint(std::wstring const&,float)>;
using FormulaWide=std::function<std::wstring(std::string const&)>;
struct FormulaGlyph { std::wstring value; FormulaPoint origin; float size; };
struct FormulaRule { FormulaPoint a,b; float stroke; };
struct FormulaBox {
    float width=0,height=0,axis=0;
    std::vector<FormulaGlyph> glyphs;
    std::vector<FormulaRule> lines;
    void paste(FormulaBox&& b,float x,float y) {
        for(auto& g:b.glyphs) {
            g.origin.x+=x; g.origin.y+=y;
            glyphs.push_back(std::move(g));
        }
        for(auto line:b.lines) {
            line.a.x+=x; line.a.y+=y;line.b.x+=x;line.b.y+=y;
            lines.push_back(line);
        }
    }
    void next(FormulaBox b,float gap=0) {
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
inline float scriptSize(float em) { return std::max(10.5f,em*.74f); }

inline int formulaStrength(std::string const& op) {
    // Binding powers mirror AxiomMath/Parser.swift. This only chooses visible
    // fences for an existing AST; it does not parse or evaluate local source.
    if(op=="~") return 0;
    if(op=="or") return 1;
    if(op=="and") return 2;
    if(op=="=" || op=="==" || op=="!=" || op=="<" || op==">" || op=="<=" || op==">=") return 3;
    if(op=="...") return 4;
    if(op=="+" || op=="-") return 5;
    if(op=="*" || op=="/") return 6;
    if(op=="^") return 8;
    throw std::length_error("unsupported binary operation");
}
class FormulaComposer {
    FormulaMeasure measure;
    FormulaWide convert;
    std::wstring wide(std::string const& s) const { return convert(s); }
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

    size_t budget=768;
    FormulaBox literal(std::wstring const& s,float em) {
        auto size=measure(s,em);
        FormulaBox b;
        b.width=size.x; b.height=size.y;b.axis=size.y*.52f;
        b.glyphs.push_back({s,{0,0},em});
        return b;
    }
    FormulaBox fence(FormulaBox inside,float em,std::wstring const& open=L"(",std::wstring const& close=L")") {
        auto size=std::clamp(inside.height*.71f,em,em*2.5f);
        auto b=literal(open,size); b.next(std::move(inside),1); b.next(literal(close,size),1);
        return b;
    }
    FormulaBox script(FormulaBox base,FormulaBox detail,float em,bool sub) {
        float raise=sub?0:std::max(em*.22f,detail.height-base.axis*.72f);
        float y=sub?base.axis+em*.06f:0.f;
        FormulaBox result;
        result.width=base.width+detail.width+1;
        result.height=std::max(raise+base.height,y+detail.height);
        result.axis=base.axis+raise;
        result.paste(std::move(detail),base.width+1,y);
        result.paste(std::move(base),0,raise);
        return result;
    }
    FormulaBox fraction(FormulaBox a,FormulaBox b,float em) {
        FormulaBox result;
        float gap=em*.12f;
        result.width=std::max(a.width,b.width)+em*.44f;
        result.axis=a.height+gap;
        result.height=result.axis+b.height+gap;
        result.lines.push_back({{1,result.axis},{result.width-1,result.axis},std::max(1.f,.062f*em)});
        result.paste(std::move(a),(result.width-a.width)/2,0);
        result.paste(std::move(b),(result.width-b.width)/2,result.axis+gap);
        return result;
    }
    FormulaBox radical(FormulaBox child,float em) {
        FormulaBox b;
        float left=em*.72f;
        b.height=child.height+4; b.width=left+child.width+4; b.axis=child.axis+4;
        b.lines={{{0,b.axis},{left*.23f,b.axis-2},1.2f},
                 {{left*.23f,b.axis-2},{left*.5f,b.height-2},1.8f},
                 {{left*.5f,b.height-2},{left,1.5f},1.1f},{{left,1.5f},{b.width,1.5f},1.2f}};
        b.paste(std::move(child),left+2,4);
        return b;
    }
    FormulaBox matrix(Json const& rows,float em,int depth) {
        if (rows.empty() || rows.size()>16) throw std::length_error("matrix");
        size_t cols=member(rows[0],"arguments").size();
        if (!cols || cols>16) throw std::length_error("columns");
        std::vector<float> widths(cols), up(rows.size()), down(rows.size());
        std::vector<FormulaBox> parts;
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
        FormulaBox b;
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
    FormulaComposer(FormulaMeasure measure,FormulaWide convert):measure(std::move(measure)),convert(std::move(convert)){}
    FormulaBox compose(Json const& node,float em,int parent=0,int depth=0) {
        if (!budget-- || depth>64) throw std::length_error("formula");
        auto kind=text(node,"kind"), op=text(node,"operation"), name=text(node,"name");
        auto const& args=member(node,"arguments");
        if(kind=="number") {
            auto const& precise=member(node,"value");
            auto den=text(precise,"denominator");
            auto a=wide(text(precise,"numerator"));
            if(a.empty() || den.empty()) throw std::length_error("value");
            if(den=="1") {
                auto b=literal(a,em);
                return a.front()==L'-' && parent>7?fence(std::move(b),em):b;
            }
            return fraction(literal(a,em*.9f),literal(wide(den),em*.9f),em);
        }
        if(kind=="real") {
            auto value=wide(member(node,"value").dump());
            auto b=literal(value,em);
            return !value.empty() && value.front()==L'-' && parent>7?fence(std::move(b),em):b;
        }
        if(kind=="symbol") {
            auto i=name.find('_');
            if(i!=std::string::npos && i && i+1<name.size())
                return script(literal(pretty(name.substr(0,i)),em),literal(pretty(name.substr(i+1)),scriptSize(em)),em,true);
            return literal(pretty(name),em);
        }
        if(kind=="unary") {
            bool postfix=op=="!" || op=="%";
            int level=postfix?10:(op=="not"?3:7);
            FormulaBox b;
            if(postfix) {
                b=compose(member(node,"value"),em,level,depth+1);
                b.next(literal(pretty(op),em));
            } else {
                b=literal(pretty(op),em);
                b.next(compose(member(node,"value"),em,level,depth+1),op=="not"?em*.2f:0);
            }
            return level<parent?fence(std::move(b),em):b;
        }
        if(kind=="binary") {
            auto const& l=member(node,"left");
            auto const& r=member(node,"right");
            int level=formulaStrength(op);
            if(op=="/") return fraction(compose(l,std::max(11.f,em*.9f),0,depth+1),
                compose(r,std::max(11.f,em*.9f),0,depth+1),em);
            // A left power needs fences because ^ is right-associative. A
            // nested comparison must not become an implicit comparison chain.
            auto b=compose(l,em,(op=="^" || level==3)?level+1:level,depth+1);
            if(op=="^") b=script(std::move(b),compose(r,scriptSize(em),0,depth+1),em,false);
            else {
                b.next(literal(pretty(op),em),em*.2f);
                b.next(compose(r,em,level+1,depth+1),em*.2f);
            }
            return level<parent?fence(std::move(b),em):b;
        }
        if(kind=="call" || kind=="list") {
            if(name=="sqrt" && args.size()==1) return radical(compose(args[0],em,0,depth+1),em);
            if(name=="matrix" && args.size()==1 && text(args[0],"kind")=="list")
                return matrix(member(args[0],"arguments"),em,depth+1);
            FormulaBox list;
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
            std::vector<FormulaBox> rows;
            for(auto const& piece:member(node,"branches")) {
                auto row=compose(member(piece,"value"),em*.9f,0,depth+1);
                row.next(literal(L",",em)); row.next(compose(member(piece,"condition"),em*.9f,0,depth+1),em*.6f);
                rows.push_back(std::move(row));
            }
            if(!member(node,"otherwise").is_null()) {
                auto row=compose(node["otherwise"],em*.9f,0,depth+1);
                row.next(literal(L",  其他",em*.75f)); rows.push_back(std::move(row));
            }
            FormulaBox group;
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
