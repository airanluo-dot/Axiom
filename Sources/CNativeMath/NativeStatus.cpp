#include "AxiomNativeStatus.h"
#include <cstdlib>

extern "C" void axiom_native_free(void *buffer) noexcept
{
    std::free(buffer);
}
