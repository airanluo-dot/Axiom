#pragma once
#include <algorithm>
#include <charconv>
#include <cmath>
#include <limits>
#include <stdexcept>
#include <string>
#include <string_view>

namespace studio {
/// Numeric property editors accept a decimal literal, including an exponent.
/// Mathematical expression editors must use the shared parser/evaluator instead.
inline double parseNumber(std::string_view input,
    double minimum=-std::numeric_limits<double>::max(),
    double maximum=std::numeric_limits<double>::max()) {
    auto begin=input.find_first_not_of(" \t\r\n");
    auto end=input.find_last_not_of(" \t\r\n");
    constexpr auto invalid="请输入完整的有限数值（可用小数或科学计数法）；此数值框不接受算式或单位。";
    if(begin==std::string_view::npos) throw std::invalid_argument(invalid);
    input=input.substr(begin,end-begin+1);
    if(input.front()=='+') {
        input.remove_prefix(1);
        if(input.empty() || input.front()=='-' || input.front()=='+') throw std::invalid_argument(invalid);
    }
    double value=0;
    auto parsed=std::from_chars(input.data(),input.data()+input.size(),value,std::chars_format::general);
    if(parsed.ec!=std::errc() || parsed.ptr!=input.data()+input.size() || !std::isfinite(value))
        throw std::invalid_argument(invalid);
    if(!(minimum<=value && value<=maximum)) throw std::out_of_range("数值超出此设置允许的范围。");
    return value;
}

inline int parseInteger(std::string_view input,int minimum,int maximum) {
    auto begin=input.find_first_not_of(" \t\r\n");
    auto end=input.find_last_not_of(" \t\r\n");
    constexpr auto invalid="请输入完整的十进制整数，不能含小数部分、指数或算式。";
    if(begin==std::string_view::npos) throw std::invalid_argument(invalid);
    input=input.substr(begin,end-begin+1);
    if(input.front()=='+') {
        input.remove_prefix(1);
        if(input.empty() || input.front()=='-' || input.front()=='+') throw std::invalid_argument(invalid);
    }
    int value=0;
    auto parsed=std::from_chars(input.data(),input.data()+input.size(),value,10);
    if(parsed.ec!=std::errc() || parsed.ptr!=input.data()+input.size()) throw std::invalid_argument(invalid);
    if(value<minimum || value>maximum) throw std::out_of_range("整数超出此设置允许的范围。");
    return value;
}

/// Shortest decimal text that round-trips to the same binary64 value. Use this
/// in editable fields; presentation-only significant-digit rounding loses data.
inline std::string editNumber(double value) {
    if(!std::isfinite(value)) throw std::invalid_argument("数值必须有限。");
    char buffer[64];
    auto result=std::to_chars(buffer,buffer+sizeof(buffer),value,std::chars_format::general);
    if(result.ec!=std::errc()) throw std::runtime_error("无法格式化数值。");
    return {buffer,result.ptr};
}

inline double axisStep(double span,float pixels) {
    if(!(span>0 && std::isfinite(span) && pixels>0 && std::isfinite(pixels))) return 0;
    double desired=span/std::max(2.,pixels/73.);
    double unit=std::pow(10.,std::floor(std::log10(desired)));
    if(!(unit>0 && std::isfinite(unit))) return 0;
    for(double multiplier:{1.,2.,2.5,5.,10.}) if(multiplier*unit>=desired) return multiplier*unit;
    return desired;
}

/// Reserve enough significant digits to distinguish adjacent grid lines even
/// when a small visible interval is far from zero. Keep at most binary64's
/// round-trip precision; never manufacture extra decimal accuracy.
inline std::string axisLabel(double value,double step) {
    if(!std::isfinite(value)) return editNumber(value);
    if(value==0) return "0";
    if(!(step>0 && std::isfinite(step))) return editNumber(value);
    double digits=std::ceil(std::log10(std::abs(value))-std::log10(step))+2;
    int precision=static_cast<int>(std::clamp(digits,6.,double(std::numeric_limits<double>::max_digits10)));
    char buffer[64];
    auto result=std::to_chars(buffer,buffer+sizeof(buffer),value,std::chars_format::general,precision);
    if(result.ec!=std::errc()) return editNumber(value);
    return {buffer,result.ptr};
}
}
