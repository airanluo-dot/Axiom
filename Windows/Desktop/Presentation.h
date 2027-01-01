#pragma once
namespace studio {
using Json = nlohmann::json;
using Path = std::filesystem::path;

inline Json const& member(Json const& item, char const* key) {
    static Json const empty;
    auto found = item.find(key);
    return found == item.end() ? empty : *found;
}
inline std::string text(Json const& item, char const* key, std::string fallback = {}) {
    auto const& value = member(item,key);
    return value.is_string() ? value.get<std::string>() : fallback;
}
inline double number(Json const& item, char const* key, double fallback = 0) {
    auto const& value = member(item,key);
    return value.is_number() ? value.get<double>() : fallback;
}
inline bool flag(Json const& item, char const* key, bool fallback = false) {
    auto const& value = member(item,key);
    return value.is_boolean() ? value.get<bool>() : fallback;
}
}
