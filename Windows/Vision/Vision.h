#pragma once
#include <nlohmann/json.hpp>
#include <array>
#include <algorithm>
#include <cmath>
#include <chrono>
#include <cstdint>
#include <filesystem>
#include <memory>
#include <span>
#include <stdexcept>
#include <string>
#include <vector>

namespace axvision {
using Bytes=std::vector<uint8_t>;
using View=std::span<uint8_t const>;
using Json=nlohmann::json;
using Clock=std::chrono::steady_clock;
using Path=std::filesystem::path;
inline double elapsed(Clock::time_point start) {
    return std::chrono::duration<double,std::milli>(Clock::now()-start).count();
}
std::string sha256(View bytes);
Bytes verified(Path const& path,std::string const& expected,size_t count);
Json formula(Path const& directory, std::vector<float>& image, int limit, double timeout,
             Clock::time_point start);
struct RGB {
    unsigned width=0,height=0;
    Bytes rgb;
};
RGB decode(View image);
Bytes ink(View strokes, Json& metadata);
std::vector<float> prepare(RGB& image,Json& evidence);
Json plainText(View data,Json const& languages);
}
