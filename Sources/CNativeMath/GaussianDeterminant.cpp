#include "AxiomGaussianDeterminant.h"
#include <flint/gr.h>
#include <flint/gr_mat.h>
#include <flint/fmpzi.h>
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <new>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
struct GaussianRing {
    gr_ctx_t context;
    GaussianRing() { gr_ctx_init_fmpzi(context); }
    ~GaussianRing() { gr_ctx_clear(context); }
    GaussianRing(const GaussianRing &) = delete;
    GaussianRing &operator=(const GaussianRing &) = delete;
};

struct Determinant {
    gr_ctx_struct *ring;
    gr_mat_t matrix;
    fmpzi_t value;
    Determinant(slong n, gr_ctx_t ctx) : ring(ctx) {
        gr_mat_init(matrix, n, n, ring);
        fmpzi_init(value);
    }
    ~Determinant() {
        fmpzi_clear(value);
        gr_mat_clear(matrix, ring);
    }
    Determinant(const Determinant &) = delete;
    Determinant &operator=(const Determinant &) = delete;
};

std::string decimal(const fmpz_t value) {
    std::vector<char> buffer(fmpz_sizeinbase(value, 10) + 3);
    fmpz_get_str(buffer.data(), 10, value);
    return std::string(buffer.data());
}
}

extern "C" AxiomNativeStatus axiom_gaussian_integer_determinant(
    size_t order, const char *input, size_t length, char **output, size_t *output_length) noexcept {
    if (output) *output = nullptr;
    if (output_length) *output_length = 0;
    if (!output || !output_length || !order || !input || !length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (order > 128 || length > 4194304) return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        // FLINT 3.6 initializes its method table lazily. C++ serializes
        // the first initialization. No matrix or scratch value is shared.
        static GaussianRing integers;
        Determinant work(static_cast<slong>(order), integers.context);
        const size_t expected = 2 * order * order;
        size_t begin = 0, count = 0, row_bits = 0, total_bits = 0;
        for (size_t end = 0; end <= length; ++end) {
            if (end != length && input[end] != ';') continue;
            if (end == begin || count >= expected) return AXIOM_NATIVE_INVALID_ARGUMENT;
            if (end - begin > 2468) return AXIOM_NATIVE_RESOURCE_LIMIT;
            size_t i = begin + (input[begin] == '-' ? 1 : 0);
            if (i == end) return AXIOM_NATIVE_INVALID_ARGUMENT;
            for (; i < end; ++i) {
                if (input[i] < '0' || input[i] > '9') return AXIOM_NATIVE_INVALID_ARGUMENT;
            }
            const std::string text(input + begin, end - begin);
            auto *entry = static_cast<fmpzi_struct *>(gr_mat_entry_ptr(
                work.matrix, (count / 2) / order, (count / 2) % order, work.ring));
            fmpz *part = count % 2 ? fmpzi_imagref(entry) : fmpzi_realref(entry);
            if (fmpz_set_str(part, text.c_str(), 10)) return AXIOM_NATIVE_INVALID_ARGUMENT;
            row_bits = std::max(row_bits, static_cast<size_t>(fmpz_bits(part)));
            if (row_bits > 8192) return AXIOM_NATIVE_RESOURCE_LIMIT;
            if (++count % (2 * order) == 0) {
                total_bits += row_bits;
                // Bound coefficient growth and the expanded matrix footprint.
                if (total_bits > 131072 || total_bits * order * order > 134217728)
                    return AXIOM_NATIVE_RESOURCE_LIMIT;
                row_bits = 0;
            }
            begin = end + 1;
        }
        if (count != expected) return AXIOM_NATIVE_INVALID_ARGUMENT;
        const int status = gr_mat_det_fflu(work.value, work.matrix, work.ring);
        if (status != GR_SUCCESS) return AXIOM_NATIVE_NON_CONVERGENCE;
        const std::string result = decimal(fmpzi_realref(work.value)) + ";" + decimal(fmpzi_imagref(work.value));
        if (result.size() > 200002) return AXIOM_NATIVE_RESOURCE_LIMIT;
        auto *buffer = static_cast<char *>(std::malloc(result.size() + 1));
        if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
        std::memcpy(buffer, result.c_str(), result.size() + 1);
        *output = buffer;
        *output_length = result.size();
        return AXIOM_NATIVE_SUCCESS;
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (const std::length_error &) {
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}
