#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <vector>

namespace axvision {
using PixelBox = std::array<unsigned,4>;

/// A conservative split on wide whitespace. Ignore tiny detached margins
/// and single specks. A spanning fraction bar or radical joins its columns.
/// Coordinates are always pixels of the original upright input.
inline std::vector<PixelBox> separatedRegions(std::vector<unsigned> const& columns,
    std::vector<unsigned> const& rows,PixelBox bounds) {
    const auto [left,top,width,height]=bounds;
    auto cuts=[](std::vector<unsigned> const& profile, unsigned first,unsigned span,unsigned cross,bool vertical) {
        std::vector<std::array<unsigned,2>> gaps;
        const auto minimumInk=std::max(1u,cross/256);
        const auto smallestSide=std::max(3u,std::min(cross,span)/9);
        auto end=first+span;
        for(unsigned i=first;i<end;) {
            if(profile[i]>=minimumInk) {++i;continue;}
            auto from=i;
            while(i<end && profile[i]<minimumInk) ++i;
            auto before=from-first,after=end-i;
            if(before<smallestSide || after<smallestSide)continue;
            // For separate lines, demand a gap taller than the rest of
            // either line. Small vertical gaps in stacked math stay joined.
            auto comparison=vertical?cross:std::max(before,after);
            if(i-from>=std::max(8u,comparison)) gaps.push_back({from,i});
        }
        return gaps;
    };
    auto horizontal=cuts(columns,left,width,height,true);
    auto vertical=cuts(rows,top,height,width,false);
    bool across=!horizontal.empty();
    auto const& gaps=across?horizontal:vertical;
    if(gaps.empty()) return {};
    std::vector<PixelBox> result;
    auto start=across?left:top;
    auto emit=[&](unsigned end){
        if(start<end)result.push_back(across?PixelBox{start,top,end-start,height}:PixelBox{left,start,width,end-start});
    };
    for(auto gap:gaps) {emit(gap[0]);start=gap[1];}
    emit(across?left+width:top+height);
    return result;
}
}
