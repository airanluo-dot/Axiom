#include "AxiomComplexMatrixInverse.h"
#include "AxiomRationalProjection.h"
#include <gmp.h>
#include <flint/flint.h>
#include <flint/fmpq.h>
#include <flint/fmpq_mat.h>
#include <flint/fmpz.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <new>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
constexpr size_t maximum_dimension = 1024;
constexpr size_t maximum_input_bytes = 64 * 1024 * 1024;
constexpr size_t maximum_integer_digits = 100000;
constexpr uint64_t maximum_input_bits = uint64_t(1) << 24;
constexpr uint64_t maximum_work = 5000000;
constexpr uint64_t maximum_expanded_bytes = 256 * 1024 * 1024;

struct Rational {
    fmpq_t value;
    Rational() { fmpq_init(value); }
    ~Rational() { fmpq_clear(value); }
    Rational(const Rational &) = delete;
    Rational &operator=(const Rational &) = delete;
};
struct Integer {
    fmpz_t value;
    Integer() { fmpz_init(value); }
    ~Integer() { fmpz_clear(value); }
    Integer(const Integer &) = delete;
    Integer &operator=(const Integer &) = delete;
};
struct MPQRational {
    mpq_t value;
    MPQRational() { mpq_init(value); }
    ~MPQRational() { mpq_clear(value); }
    MPQRational(const MPQRational &) = delete;
    MPQRational &operator=(const MPQRational &) = delete;
};
struct Matrix {
    fmpq_mat_t value;
    Matrix(slong rows, slong columns) { fmpq_mat_init(value, rows, columns); }
    ~Matrix() { fmpq_mat_clear(value); }
    Matrix(const Matrix &) = delete;
    Matrix &operator=(const Matrix &) = delete;
};

AxiomNativeStatus parse_component(const char *bytes, size_t length,
                                  MPQRational &parsed, uint64_t &input_bits)
{
    if (!length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    size_t slash = length;
    for (size_t index = 0; index < length; ++index) {
        const char byte = bytes[index];
        if (byte >= '0' && byte <= '9') continue;
        if (byte == '-' && index == 0 && length > 1) continue;
        if (byte == '/' && index > 0 && index + 1 < length && slash == length) {
            slash = index;
            continue;
        }
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    }
    const size_t sign = bytes[0] == '-' ? 1 : 0;
    if (slash <= sign) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (slash - sign > maximum_integer_digits
        || (slash != length && length - slash - 1 > maximum_integer_digits))
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    const std::string token(bytes, length);
    if (mpq_set_str(parsed.value, token.c_str(), 10) != 0)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (mpz_sgn(mpq_denref(parsed.value)) == 0) return AXIOM_NATIVE_DOMAIN;
    mpq_canonicalize(parsed.value);
    input_bits += mpz_sizeinbase(mpq_numref(parsed.value), 2)
                + mpz_sizeinbase(mpq_denref(parsed.value), 2);
    if (input_bits > maximum_input_bits) return AXIOM_NATIVE_RESOURCE_LIMIT;
    return AXIOM_NATIVE_SUCCESS;
}

std::string integer_text(const fmpz_t value)
{
    std::vector<char> bytes(fmpz_sizeinbase(value, 10) + 3);
    fmpz_get_str(bytes.data(), 10, value);
    return std::string(bytes.data());
}

AxiomNativeStatus project(const fmpq_t value, double &output)
{
    if (fmpq_is_zero(value)) { output = 0; return AXIOM_NATIVE_SUCCESS; }
    const std::string numerator = integer_text(fmpq_numref(value));
    const std::string denominator = integer_text(fmpq_denref(value));
    uint32_t precision = 0;
    const auto status = axiom_rational_project_binary64(
        "identity", numerator.c_str(), numerator.size(), denominator.c_str(),
        denominator.size(), 0, 1048576, &output, &precision);
    if (status != AXIOM_NATIVE_SUCCESS) return status;
    if (!std::isfinite(output) || output == 0) return AXIOM_NATIVE_UNSUPPORTED;
    return AXIOM_NATIVE_SUCCESS;
}

void set_double(fmpq_t output, double value, MPQRational &temporary)
{
    mpq_set_d(temporary.value, value);
    fmpq_set_mpq(output, temporary.value);
}

void infinity_norm(fmpq_t result, const fmpq_mat_t matrix)
{
    Rational row_sum, magnitude;
    fmpq_zero(result);
    for (slong row = 0; row < matrix->r; ++row) {
        fmpq_zero(row_sum.value);
        for (slong column = 0; column < matrix->c; ++column) {
            fmpq_abs(magnitude.value, fmpq_mat_entry(matrix, row, column));
            fmpq_add(row_sum.value, row_sum.value, magnitude.value);
        }
        if (fmpq_cmp(row_sum.value, result) > 0) fmpq_set(result, row_sum.value);
    }
}

bool within_expanded_bit_budget(const fmpq_mat_t matrix)
{
    // FLINT's inverse clears each row's rational denominators. Bound the
    // resulting determinant/cofactors by exact denominator LCMs and row
    // integer bit heights before asking the library to allocate that work.
    Integer common;
    uint64_t determinant_bits = 1, largest_denominator = 1;
    uint64_t ceil_log_dimension = 0;
    for (uint64_t n = 1; n < static_cast<uint64_t>(matrix->r); n <<= 1)
        ++ceil_log_dimension;
    for (slong row = 0; row < matrix->r; ++row) {
        fmpz_one(common.value);
        for (slong column = 0; column < matrix->c; ++column)
            fmpz_lcm(common.value, common.value,
                     fmpq_denref(fmpq_mat_entry(matrix, row, column)));
        const uint64_t denominator_bits = fmpz_bits(common.value);
        largest_denominator = std::max(largest_denominator, denominator_bits);
        uint64_t row_bits = 1;
        for (slong column = 0; column < matrix->c; ++column) {
            const fmpq *entry = fmpq_mat_entry(matrix, row, column);
            if (fmpq_is_zero(entry)) continue;
            const uint64_t height = fmpz_bits(fmpq_numref(entry))
                                  + denominator_bits - fmpz_bits(fmpq_denref(entry)) + 1;
            row_bits = std::max(row_bits, height);
        }
        determinant_bits += row_bits + ceil_log_dimension;
    }
    const uint64_t component_bits = 2 * determinant_bits + largest_denominator + 2;
    const uint64_t cells = static_cast<uint64_t>(matrix->r) * matrix->c;
    const uint64_t reserved_bits = 12 * cells * (component_bits + 8 * sizeof(fmpq));
    return reserved_bits <= 8 * maximum_expanded_bytes;
}

AxiomNativeStatus invert_block(const fmpq_mat_t original, slong complex_size,
                                double tolerance, std::vector<double> &components)
{
    if (!within_expanded_bit_budget(original)) return AXIOM_NATIVE_RESOURCE_LIMIT;
    const slong dimension = 2 * complex_size;
    Matrix inverse(dimension, dimension), verification(dimension, dimension),
           rounded(dimension, dimension);
    if (!fmpq_mat_inv(inverse.value, original)) return AXIOM_NATIVE_DOMAIN;

    // Library success alone is not used as a substitute for the exact
    // identity. Keep both products and the complex-block structure explicit.
    fmpq_mat_mul(verification.value, original, inverse.value);
    if (!fmpq_mat_is_one(verification.value)) return AXIOM_NATIVE_INTERNAL_FAILURE;
    fmpq_mat_mul(verification.value, inverse.value, original);
    if (!fmpq_mat_is_one(verification.value)) return AXIOM_NATIVE_INTERNAL_FAILURE;
    Rational sum;
    MPQRational temporary;
    components.resize(static_cast<size_t>(complex_size) * complex_size * 2);
    for (slong row = 0; row < complex_size; ++row) {
        for (slong column = 0; column < complex_size; ++column) {
            const fmpq *real = fmpq_mat_entry(inverse.value, row, column);
            const fmpq *imaginary = fmpq_mat_entry(inverse.value, row + complex_size, column);
            if (!fmpq_equal(real, fmpq_mat_entry(inverse.value, row + complex_size, column + complex_size)))
                return AXIOM_NATIVE_INTERNAL_FAILURE;
            fmpq_add(sum.value, imaginary, fmpq_mat_entry(inverse.value, row, column + complex_size));
            if (!fmpq_is_zero(sum.value)) return AXIOM_NATIVE_INTERNAL_FAILURE;
            const size_t offset = 2 * (static_cast<size_t>(row) * complex_size + column);
            auto status = project(real, components[offset]);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
            status = project(imaginary, components[offset + 1]);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
            set_double(fmpq_mat_entry(rounded.value, row, column), components[offset], temporary);
            set_double(fmpq_mat_entry(rounded.value, row + complex_size, column), components[offset + 1], temporary);
            fmpq_set(fmpq_mat_entry(rounded.value, row + complex_size, column + complex_size),
                     fmpq_mat_entry(rounded.value, row, column));
            fmpq_neg(fmpq_mat_entry(rounded.value, row, column + complex_size),
                     fmpq_mat_entry(rounded.value, row + complex_size, column));
        }
    }
    Rational original_norm, inverse_norm, threshold, actual, tolerance_exact;
    infinity_norm(original_norm.value, original);
    infinity_norm(inverse_norm.value, rounded.value);
    fmpq_mul(threshold.value, original_norm.value, inverse_norm.value);
    if (fmpq_cmp_ui(threshold.value, 1) < 0) fmpq_one(threshold.value);
    set_double(tolerance_exact.value, tolerance, temporary);
    fmpq_mul(threshold.value, threshold.value, tolerance_exact.value);
    for (int direction = 0; direction < 2; ++direction) {
        if (direction == 0) fmpq_mat_mul(verification.value, original, rounded.value);
        else fmpq_mat_mul(verification.value, rounded.value, original);
        for (slong index = 0; index < dimension; ++index)
            fmpq_sub_ui(fmpq_mat_entry(verification.value, index, index),
                        fmpq_mat_entry(verification.value, index, index), 1);
        infinity_norm(actual.value, verification.value);
        if (fmpq_cmp(actual.value, threshold.value) > 0) return AXIOM_NATIVE_NON_CONVERGENCE;
    }
    return AXIOM_NATIVE_SUCCESS;
}

void block_entry(fmpq_mat_t block, slong row, slong column, slong size,
                 const fmpq_t real, const fmpq_t imaginary)
{
    fmpq_set(fmpq_mat_entry(block, row, column), real);
    fmpq_set(fmpq_mat_entry(block, row + size, column + size), real);
    fmpq_set(fmpq_mat_entry(block, row + size, column), imaginary);
    fmpq_neg(fmpq_mat_entry(block, row, column + size), imaginary);
}
} // namespace

extern "C" {
const char *axiom_complex_matrix_inverse_backend_version(void) noexcept
{
    return flint_version;
}

AxiomNativeStatus axiom_complex_matrix_inverse(
    const char *components, size_t length, size_t dimension, double tolerance,
    double **output, size_t *output_count) noexcept
{
    if (output) *output = nullptr;
    if (output_count) *output_count = 0;
    if (!components || !length || !dimension || !output || !output_count
        || !std::isfinite(tolerance) || tolerance <= 0 || tolerance >= 1)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (dimension > maximum_dimension || length > maximum_input_bytes)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        const size_t count = 2 * dimension * dimension;
        if (length < 2 * count - 1) return AXIOM_NATIVE_INVALID_ARGUMENT;
        Matrix real(static_cast<slong>(dimension), static_cast<slong>(dimension)),
               imaginary(static_cast<slong>(dimension), static_cast<slong>(dimension));
        MPQRational parsed;
        uint64_t input_bits = 0;
        size_t begin = 0, seen = 0;
        bool diagonal = true;
        for (size_t end = 0; end <= length; ++end) {
            if (end != length && components[end] != ';') continue;
            if (seen >= count) return AXIOM_NATIVE_INVALID_ARGUMENT;
            const auto status = parse_component(components + begin, end - begin, parsed, input_bits);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
            const slong row = static_cast<slong>((seen / 2) / dimension);
            const slong column = static_cast<slong>((seen / 2) % dimension);
            fmpq_set_mpq(fmpq_mat_entry(seen % 2 ? imaginary.value : real.value, row, column), parsed.value);
            if (row != column && mpq_sgn(parsed.value) != 0) diagonal = false;
            ++seen;
            begin = end + 1;
        }
        if (seen != count) return AXIOM_NATIVE_INVALID_ARGUMENT;
        const uint64_t expanded = diagonal ? 2 : 2 * dimension;
        const uint64_t block_count = diagonal ? dimension : 1;
        const uint64_t estimated_work = count + block_count * 6 * expanded * expanded * expanded;
        if (estimated_work > maximum_work) return AXIOM_NATIVE_RESOURCE_LIMIT;

        std::vector<double> result(count, 0);
        if (diagonal) {
            // Exact diagonal structure is a direct sum of scalar complex
            // maps. Each 2x2 block uses the same mature inverse/proof path,
            // so valid 1024x1024 input does not become an illegal 2048 matrix.
            Matrix block(2, 2);
            std::vector<double> values;
            for (size_t index = 0; index < dimension; ++index) {
                const slong at = static_cast<slong>(index);
                block_entry(block.value, 0, 0, 1,
                             fmpq_mat_entry(real.value, at, at), fmpq_mat_entry(imaginary.value, at, at));
                const auto status = invert_block(block.value, 1, tolerance, values);
                if (status != AXIOM_NATIVE_SUCCESS) return status;
                result[2 * (index * dimension + index)] = values[0];
                result[2 * (index * dimension + index) + 1] = values[1];
            }
        } else {
            Matrix block(static_cast<slong>(expanded), static_cast<slong>(expanded));
            for (size_t row = 0; row < dimension; ++row)
                for (size_t column = 0; column < dimension; ++column)
                    block_entry(block.value, static_cast<slong>(row), static_cast<slong>(column),
                                 static_cast<slong>(dimension),
                                 fmpq_mat_entry(real.value, static_cast<slong>(row), static_cast<slong>(column)),
                                 fmpq_mat_entry(imaginary.value, static_cast<slong>(row), static_cast<slong>(column)));
            const auto status = invert_block(block.value, static_cast<slong>(dimension), tolerance, result);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
        }
        auto *buffer = static_cast<double *>(std::malloc(count * sizeof(double)));
        if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
        std::memcpy(buffer, result.data(), count * sizeof(double));
        *output = buffer;
        *output_count = count;
        return AXIOM_NATIVE_SUCCESS;
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (const std::length_error &) {
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}
}
