#pragma once
#include <cstdint>
#include <stdexcept>
#include <vector>
namespace studio {
using Encoded=std::vector<uint8_t>;
class Paper {
public:
    Paper();
    ~Paper();
    Paper(Paper const&)=delete;
    Paper& operator=(Paper const&)=delete;
    void page(Encoded const& rgb, unsigned width, unsigned height);
    Encoded bytes();
private:
    void* handle;
};
}
