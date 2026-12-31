#include "AxiomGaussianMatrix.h"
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

// Every Gaussian matrix operation uses this one first-initialization guard.
// FLINT's context method table is then read-only; all matrix scratch is local.
gr_ctx_struct *gaussian_ring() {
    static GaussianRing integers;
    return integers.context;
}

struct GaussianMatrix {
    gr_ctx_struct *ring;
    gr_mat_t matrix;
    fmpzi_t value;
    GaussianMatrix(slong rows, slong columns, gr_ctx_t ctx) : ring(ctx) {
        gr_mat_init(matrix, rows, columns, ring);
        fmpzi_init(value);
    }
    GaussianMatrix(slong n, gr_ctx_t ctx) : GaussianMatrix(n, n, ctx) {}
    ~GaussianMatrix() {
        fmpzi_clear(value);
        gr_mat_clear(matrix, ring);
    }
    GaussianMatrix(const GaussianMatrix &) = delete;
    GaussianMatrix &operator=(const GaussianMatrix &) = delete;
};

std::string decimal(const fmpz_t value) {
    std::vector<char> buffer(fmpz_sizeinbase(value, 10) + 3);
    fmpz_get_str(buffer.data(), 10, value);
    return std::string(buffer.data());
}

std::string pair_text(const fmpzi_t entry) {
    return decimal(fmpzi_realref(entry)) + ";" + decimal(fmpzi_imagref(entry));
}

AxiomNativeStatus invert(GaussianMatrix &work, slong order, std::string &result) {
    GaussianMatrix identity(order, work.ring), numerator(order, work.ring), check(order, work.ring);
    if (gr_mat_one(identity.matrix, work.ring) != GR_SUCCESS) return AXIOM_NATIVE_INTERNAL_FAILURE;
    const int status = gr_mat_nonsingular_solve_den_fflu(numerator.matrix, work.value,
                                                        work.matrix, identity.matrix, work.ring);
    if (status == GR_DOMAIN) return AXIOM_NATIVE_DOMAIN;
    if (status != GR_SUCCESS || fmpzi_is_zero(work.value)) return AXIOM_NATIVE_NON_CONVERGENCE;
    if (gr_mat_mul_scalar(identity.matrix, identity.matrix, work.value, work.ring) != GR_SUCCESS)
        return AXIOM_NATIVE_NON_CONVERGENCE;
    for (bool right : {false, true}) {
        const int ok = right
            ? gr_mat_mul(check.matrix, numerator.matrix, work.matrix, work.ring)
            : gr_mat_mul(check.matrix, work.matrix, numerator.matrix, work.ring);
        if (ok != GR_SUCCESS || gr_mat_equal(check.matrix, identity.matrix, work.ring) != T_TRUE)
            return AXIOM_NATIVE_NON_CONVERGENCE;
    }
    result = pair_text(work.value);
    for (slong row = 0; row < order; ++row) {
        for (slong column = 0; column < order; ++column) {
            const auto *entry = static_cast<const fmpzi_struct *>(
                gr_mat_entry_srcptr(numerator.matrix, row, column, work.ring));
            result.push_back(';');
            result += pair_text(entry);
            if (result.size() > 16777216) return AXIOM_NATIVE_RESOURCE_LIMIT;
        }
    }
    return AXIOM_NATIVE_SUCCESS;
}

AxiomNativeStatus calculate(size_t order, const char *input, size_t length, char **output,
                            size_t *output_length, bool inverse) noexcept {
    if (output) *output = nullptr;
    if (output_length) *output_length = 0;
    if (!output || !output_length || !order || !input || !length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (order > 128 || length > 4194304) return AXIOM_NATIVE_RESOURCE_LIMIT;
    if (inverse && 8 * order * order * order > 5000000) return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        GaussianMatrix work(static_cast<slong>(order), gaussian_ring());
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
        std::string result;
        if (inverse) {
            const auto status = invert(work, static_cast<slong>(order), result);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
        } else {
            if (gr_mat_det_fflu(work.value, work.matrix, work.ring) != GR_SUCCESS)
                return AXIOM_NATIVE_NON_CONVERGENCE;
            result = pair_text(work.value);
            if (result.size() > 200002) return AXIOM_NATIVE_RESOURCE_LIMIT;
        }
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


AxiomNativeStatus reduce(GaussianMatrix &work, slong rows, slong columns, std::string &result) {
    GaussianMatrix reduced(rows, columns, work.ring);
    // FLINT's zero-input shortcut sets rank and denominator but not R.
    if (gr_mat_zero(reduced.matrix, work.ring) != GR_SUCCESS)
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    slong rank = -1;
    const int status = gr_mat_rref_den_fflu(&rank, reduced.matrix, work.value,
                                           work.matrix, work.ring);
    if (status != GR_SUCCESS || rank < 0 || rank > std::min(rows, columns)
            || fmpzi_is_zero(work.value))
        return AXIOM_NATIVE_NON_CONVERGENCE;

    std::vector<slong> pivots;
    slong previous = -1;
    for (slong row = 0; row < rows; ++row) {
        slong first = columns;
        for (slong column = 0; column < columns; ++column) {
            const auto *entry = static_cast<const fmpzi_struct *>(
                gr_mat_entry_srcptr(reduced.matrix, row, column, work.ring));
            if (!fmpzi_is_zero(entry)) { first = column; break; }
        }
        if (row >= rank) {
            if (first != columns) return AXIOM_NATIVE_NON_CONVERGENCE;
            continue;
        }
        if (first <= previous || first == columns) return AXIOM_NATIVE_NON_CONVERGENCE;
        const auto *pivot = static_cast<const fmpzi_struct *>(
            gr_mat_entry_srcptr(reduced.matrix, row, first, work.ring));
        if (!fmpzi_equal(pivot, work.value)) return AXIOM_NATIVE_NON_CONVERGENCE;
        for (slong other = 0; other < rows; ++other) {
            if (other == row) continue;
            const auto *entry = static_cast<const fmpzi_struct *>(
                gr_mat_entry_srcptr(reduced.matrix, other, first, work.ring));
            if (!fmpzi_is_zero(entry)) return AXIOM_NATIVE_NON_CONVERGENCE;
        }
        pivots.push_back(first);
        previous = first;
    }

    if (rank == 0) {
        if (gr_mat_is_zero(work.matrix, work.ring) != T_TRUE)
            return AXIOM_NATIVE_NON_CONVERGENCE;
    } else {
        GaussianMatrix coefficients(rows, rank, work.ring);
        GaussianMatrix leading(rank, columns, work.ring);
        GaussianMatrix product(rows, columns, work.ring);
        GaussianMatrix scaled(rows, columns, work.ring);
        for (slong row = 0; row < rows; ++row) {
            for (slong column = 0; column < rank; ++column) {
                auto *target = static_cast<fmpzi_struct *>(
                    gr_mat_entry_ptr(coefficients.matrix, row, column, work.ring));
                const auto *source = static_cast<const fmpzi_struct *>(
                    gr_mat_entry_srcptr(work.matrix, row, pivots[column], work.ring));
                fmpzi_set(target, source);
            }
        }
        for (slong row = 0; row < rank; ++row) {
            for (slong column = 0; column < columns; ++column) {
                auto *target = static_cast<fmpzi_struct *>(
                    gr_mat_entry_ptr(leading.matrix, row, column, work.ring));
                const auto *source = static_cast<const fmpzi_struct *>(
                    gr_mat_entry_srcptr(reduced.matrix, row, column, work.ring));
                fmpzi_set(target, source);
            }
        }
        // Prove that the chosen input columns are independent, then verify
        // A[:,P] * N = den*A exactly. Together with canonical pivots this
        // certifies both row-space inclusions and the exact rank.
        slong column_rank = -1;
        if (gr_mat_rank_fflu(&column_rank, coefficients.matrix, work.ring) != GR_SUCCESS
                || column_rank != rank)
            return AXIOM_NATIVE_NON_CONVERGENCE;
        if (gr_mat_mul(product.matrix, coefficients.matrix, leading.matrix, work.ring) != GR_SUCCESS
                || gr_mat_mul_scalar(scaled.matrix, work.matrix, work.value, work.ring) != GR_SUCCESS
                || gr_mat_equal(product.matrix, scaled.matrix, work.ring) != T_TRUE)
            return AXIOM_NATIVE_NON_CONVERGENCE;
    }

    result = std::to_string(rank) + ";" + pair_text(work.value);
    for (slong row = 0; row < rows; ++row) {
        for (slong column = 0; column < columns; ++column) {
            const auto *entry = static_cast<const fmpzi_struct *>(
                gr_mat_entry_srcptr(reduced.matrix, row, column, work.ring));
            result.push_back(';');
            result += pair_text(entry);
            if (result.size() > 16777216) return AXIOM_NATIVE_RESOURCE_LIMIT;
        }
    }
    return AXIOM_NATIVE_SUCCESS;
}

AxiomNativeStatus calculate_rref(size_t rows, size_t columns, const char *input, size_t length,
                                 char **output, size_t *output_length) noexcept {
    if (output) *output = nullptr;
    if (output_length) *output_length = 0;
    if (!output || !output_length || !rows || !columns || !input || !length)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (rows > 1024 || columns > 1024 || length > 4194304)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    const auto smaller = std::min(rows, columns);
    if (8ULL * rows * columns * smaller > 5000000ULL)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        GaussianMatrix work(static_cast<slong>(rows), static_cast<slong>(columns), gaussian_ring());
        const size_t expected = 2 * rows * columns;
        size_t begin = 0, count = 0, row_bits = 0, total_bits = 0;
        for (size_t end = 0; end <= length; ++end) {
            if (end != length && input[end] != ';') continue;
            if (end == begin || count >= expected) return AXIOM_NATIVE_INVALID_ARGUMENT;
            const size_t sign = input[begin] == '-' ? 1 : 0;
            if (end - begin - sign > 100000) return AXIOM_NATIVE_RESOURCE_LIMIT;
            size_t i = begin + sign;
            if (i == end) return AXIOM_NATIVE_INVALID_ARGUMENT;
            for (; i < end; ++i) {
                if (input[i] < '0' || input[i] > '9') return AXIOM_NATIVE_INVALID_ARGUMENT;
            }
            const std::string text(input + begin, end - begin);
            auto *entry = static_cast<fmpzi_struct *>(gr_mat_entry_ptr(
                work.matrix, (count / 2) / columns, (count / 2) % columns, work.ring));
            fmpz *part = count % 2 ? fmpzi_imagref(entry) : fmpzi_realref(entry);
            if (fmpz_set_str(part, text.c_str(), 10)) return AXIOM_NATIVE_INVALID_ARGUMENT;
            row_bits = std::max(row_bits, static_cast<size_t>(fmpz_bits(part)));
            if (++count % (2 * columns) == 0) {
                total_bits += row_bits;
                if (total_bits > 131072) return AXIOM_NATIVE_RESOURCE_LIMIT;
                row_bits = 0;
            }
            begin = end + 1;
        }
        if (count != expected) return AXIOM_NATIVE_INVALID_ARGUMENT;

        // Hadamard row heights bound the minors used by fraction-free
        // elimination. Reserve double that height for multiplication
        // intermediates, all live matrices, and bounded string storage.
        size_t column_bits = 0;
        for (size_t n = columns; n; n >>= 1) ++column_bits;
        const auto height = total_bits + smaller * (column_bits + 2) + 32;
        const auto cells = 8ULL * rows * columns + 2ULL * rows + 2ULL * columns;
        const auto bytes = 2ULL * cells * ((2ULL * height + 7) / 8 + 32) + 50331648ULL;
        if (bytes > 268435456ULL) return AXIOM_NATIVE_RESOURCE_LIMIT;

        std::string result;
        const auto status = reduce(work, static_cast<slong>(rows), static_cast<slong>(columns), result);
        if (status != AXIOM_NATIVE_SUCCESS) return status;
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

} // namespace

extern "C" AxiomNativeStatus axiom_gaussian_integer_determinant(
    size_t order, const char *input, size_t length, char **output, size_t *output_length) noexcept {
    return calculate(order, input, length, output, output_length, false);
}

extern "C" AxiomNativeStatus axiom_gaussian_integer_inverse(
    size_t order, const char *input, size_t length, char **output, size_t *output_length) noexcept {
    return calculate(order, input, length, output, output_length, true);
}

extern "C" AxiomNativeStatus axiom_gaussian_integer_rref(
    size_t rows, size_t columns, const char *input, size_t length,
    char **output, size_t *output_length) noexcept {
    return calculate_rref(rows, columns, input, length, output, output_length);
}
