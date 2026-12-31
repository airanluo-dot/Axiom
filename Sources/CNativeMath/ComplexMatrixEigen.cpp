#include "AxiomComplexMatrixEigen.h"
#include "AxiomRationalProjection.h"
#include <flint/flint.h>
#include <flint/fmpq.h>
#include <flint/fmpz_vec.h>
#include <flint/gr.h>
#include <flint/gr_mat.h>
#include <flint/gr_poly.h>
#include <flint/gr_vec.h>
#include <flint/qqbar.h>
#include <flint/acb.h>
#include <gmp.h>
#include <mpfr.h>
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <new>
#include <numeric>
#include <string>
#include <vector>

namespace {
constexpr size_t maximum_dimension = 4;
constexpr size_t maximum_input_bytes = 4 * 1024 * 1024;
constexpr size_t maximum_digits = 100000;
constexpr slong maximum_input_height = 131072;
constexpr slong maximum_algebraic_degree = 64;
constexpr slong maximum_algebraic_height = 262144;
constexpr uint32_t maximum_projection_precision = 32768;

struct Failure { AxiomNativeStatus status; };
void require(bool condition, AxiomNativeStatus status) {
    if (!condition) throw Failure{status};
}
void checked(int status) {
    if (status == GR_SUCCESS) return;
    if (status & GR_UNABLE) throw Failure{AXIOM_NATIVE_RESOURCE_LIMIT};
    throw Failure{AXIOM_NATIVE_INTERNAL_FAILURE};
}
struct SavedFlags {
    mpfr_flags_t flags = mpfr_flags_save();
    ~SavedFlags() { mpfr_flags_restore(flags, MPFR_FLAGS_ALL); }
};
struct AlgebraicField {
    gr_ctx_t context;
    AlgebraicField() {
        gr_ctx_init_complex_qqbar(context);
        _gr_ctx_qqbar_set_limits(context, maximum_algebraic_degree, maximum_algebraic_height);
    }
    ~AlgebraicField() { gr_ctx_clear(context); }
    AlgebraicField(const AlgebraicField &) = delete;
    AlgebraicField &operator=(const AlgebraicField &) = delete;
};
gr_ctx_struct *field() {
    // One C++ initialization guard owns the qqbar method table. It is distinct
    // from the existing Gaussian-integer table; no determinant ABI is duplicated.
    // Thereafter all context settings are immutable and each call owns scratch.
    static AlgebraicField value;
    return value.context;
}
struct Algebraic {
    qqbar_t value;
    Algebraic() { qqbar_init(value); }
    ~Algebraic() { qqbar_clear(value); }
    Algebraic(const Algebraic &) = delete;
    Algebraic &operator=(const Algebraic &) = delete;
    Algebraic(Algebraic &&other) noexcept { qqbar_init(value); qqbar_swap(value, other.value); }
};
struct Rational {
    fmpq_t value;
    Rational() { fmpq_init(value); }
    ~Rational() { fmpq_clear(value); }
};
struct GMP {
    mpq_t value;
    GMP() { mpq_init(value); }
    ~GMP() { mpq_clear(value); }
};
struct Matrix {
    gr_ctx_struct *context;
    gr_mat_t value;
    Matrix(slong rows, slong columns, gr_ctx_t ctx) : context(ctx) { gr_mat_init(value, rows, columns, context); }
    ~Matrix() { gr_mat_clear(value, context); }
    qqbar_ptr at(slong row, slong column) { return static_cast<qqbar_ptr>(gr_mat_entry_ptr(value, row, column, context)); }
    Matrix(const Matrix &) = delete;
    Matrix &operator=(const Matrix &) = delete;
};
struct Polynomial {
    gr_ctx_struct *context;
    gr_poly_t value;
    explicit Polynomial(gr_ctx_t ctx) : context(ctx) { gr_poly_init(value, context); }
    ~Polynomial() { gr_poly_clear(value, context); }
};
struct Spectrum {
    gr_ctx_struct *context;
    gr_vec_t roots;
    fmpz_vec_t multiplicities;
    explicit Spectrum(gr_ctx_t ctx) : context(ctx) { gr_vec_init(roots, 0, context); fmpz_vec_init(multiplicities, 0); }
    ~Spectrum() { gr_vec_clear(roots, context); fmpz_vec_clear(multiplicities); }
    qqbar_ptr at(slong index) { return static_cast<qqbar_ptr>(gr_vec_entry_ptr(roots, index, context)); }
};
void bound(const qqbar_t value) {
    require(qqbar_degree(value) <= maximum_algebraic_degree
            && qqbar_height_bits(value) <= maximum_algebraic_height, AXIOM_NATIVE_RESOURCE_LIMIT);
}
void parse(const char *bytes, size_t length, fmpq_t output) {
    require(length > 0, AXIOM_NATIVE_INVALID_ARGUMENT);
    size_t slash = length;
    for (size_t i = 0; i < length; ++i) {
        char c = bytes[i];
        if (c >= '0' && c <= '9') continue;
        if (c == '-' && i == 0 && length > 1) continue;
        if (c == '/' && i > 0 && i + 1 < length && slash == length) { slash = i; continue; }
        throw Failure{AXIOM_NATIVE_INVALID_ARGUMENT};
    }
    size_t sign = bytes[0] == '-' ? 1 : 0;
    require(slash > sign, AXIOM_NATIVE_INVALID_ARGUMENT);
    require(slash - sign <= maximum_digits && (slash == length || length - slash - 1 <= maximum_digits),
            AXIOM_NATIVE_RESOURCE_LIMIT);
    GMP temporary;
    const std::string text(bytes, length);
    require(mpq_set_str(temporary.value, text.c_str(), 10) == 0, AXIOM_NATIVE_INVALID_ARGUMENT);
    require(mpz_sgn(mpq_denref(temporary.value)) != 0, AXIOM_NATIVE_DOMAIN);
    mpq_canonicalize(temporary.value);
    require(mpz_sizeinbase(mpq_numref(temporary.value), 2) <= maximum_input_height
            && mpz_sizeinbase(mpq_denref(temporary.value), 2) <= maximum_input_height, AXIOM_NATIVE_RESOURCE_LIMIT);
    fmpq_set_mpq(output, temporary.value);
}
void set_pair(qqbar_t output, const fmpq_t real, const fmpq_t imaginary, gr_ctx_t context) {
    Algebraic a, b, unit;
    qqbar_set_fmpq(a.value, real); qqbar_set_fmpq(b.value, imaginary); qqbar_i(unit.value);
    checked(gr_mul(b.value, b.value, unit.value, context));
    checked(gr_add(output, a.value, b.value, context));
    bound(output);
}
void set_double_pair(qqbar_t output, double real, double imaginary, gr_ctx_t context) {
    GMP temporary;
    Rational a, b;
    mpq_set_d(temporary.value, real); fmpq_set_mpq(a.value, temporary.value);
    mpq_set_d(temporary.value, imaginary); fmpq_set_mpq(b.value, temporary.value);
    set_pair(output, a.value, b.value, context);
}
std::string decimal(const fmpz_t value) {
    std::vector<char> data(fmpz_sizeinbase(value, 10) + 3);
    fmpz_get_str(data.data(), 10, value);
    return std::string(data.data());
}
double project_real(const qqbar_t value, uint32_t &used) {
    bound(value);
    require(qqbar_is_real(value), AXIOM_NATIVE_INTERNAL_FAILURE);
    if (qqbar_is_zero(value)) return 0;
    double result = 0;
    if (qqbar_is_rational(value)) {
        // An exactly rational midpoint cannot be settled by an interval that
        // straddles the rounding boundary. The existing directed MPFR bridge
        // handles that exact source without changing its local ABI contract.
        Rational rational;
        qqbar_get_fmpq(rational.value, value);
        const std::string num = decimal(fmpq_numref(rational.value));
        const std::string den = decimal(fmpq_denref(rational.value));
        uint32_t precision = 0;
        const auto status = axiom_rational_project_binary64(
            "identity", num.c_str(), num.size(), den.c_str(), den.size(), 0,
            maximum_projection_precision, &result, &precision);
        used = std::max(used, precision);
        require(status == AXIOM_NATIVE_SUCCESS, status);
    } else {
        struct Enclosure {
            acb_t value;
            mpfr_t low, high;
            Enclosure() { acb_init(value); mpfr_init2(low, 128); mpfr_init2(high, 128); }
            ~Enclosure() { acb_clear(value); mpfr_clear(low); mpfr_clear(high); }
        } enclosure;
        bool settled = false;
        for (uint32_t precision = 128; precision <= maximum_projection_precision; precision *= 2) {
            mpfr_set_prec(enclosure.low, precision); mpfr_set_prec(enclosure.high, precision);
            qqbar_get_acb(enclosure.value, value, precision);
            arb_get_interval_mpfr(enclosure.low, enclosure.high, acb_realref(enclosure.value));
            used = std::max(used, precision);
            double low = mpfr_get_d(enclosure.low, MPFR_RNDN);
            double high = mpfr_get_d(enclosure.high, MPFR_RNDN);
            if (low == high && (low != 0 || std::signbit(low) == std::signbit(high))) {
                result = low; settled = true; break;
            }
        }
        require(settled, AXIOM_NATIVE_INDETERMINATE);
    }
    require(std::isfinite(result) && result != 0, AXIOM_NATIVE_UNSUPPORTED);
    return result;
}
void project_pair(const qqbar_t value, double &real, double &imaginary, uint32_t &used, gr_ctx_t context) {
    Algebraic a, b;
    checked(gr_re(a.value, value, context)); checked(gr_im(b.value, value, context));
    real = project_real(a.value, used); imaginary = project_real(b.value, used);
}
void absolute_one(qqbar_t output, const qqbar_t value, gr_ctx_t context) {
    Algebraic a, b;
    checked(gr_re(a.value, value, context)); checked(gr_im(b.value, value, context));
    checked(gr_abs(a.value, a.value, context)); checked(gr_abs(b.value, b.value, context));
    checked(gr_add(output, a.value, b.value, context)); bound(output);
}
void max_assign(qqbar_t target, const qqbar_t value, gr_ctx_t context) {
    int order = 0;
    checked(gr_cmp(&order, value, target, context));
    if (order > 0) qqbar_set(target, value);
}
void matrix_norm(qqbar_t output, Matrix &matrix, gr_ctx_t context) {
    qqbar_zero(output);
    Algebraic sum, term;
    for (slong row = 0; row < gr_mat_nrows(matrix.value, context); ++row) {
        qqbar_zero(sum.value);
        for (slong column = 0; column < gr_mat_ncols(matrix.value, context); ++column) {
            absolute_one(term.value, matrix.at(row, column), context);
            checked(gr_add(sum.value, sum.value, term.value, context));
        }
        max_assign(output, sum.value, context);
    }
}
void certify_projection(const qqbar_t exact, const qqbar_t rounded, const qqbar_t tolerance, gr_ctx_t context) {
    Algebraic error, scale;
    checked(gr_sub(error.value, exact, rounded, context));
    absolute_one(error.value, error.value, context);
    absolute_one(scale.value, rounded, context);
    Algebraic one; qqbar_one(one.value); max_assign(scale.value, one.value, context);
    checked(gr_mul(scale.value, scale.value, tolerance, context));
    require(gr_le(error.value, scale.value, context) == T_TRUE, AXIOM_NATIVE_NON_CONVERGENCE);
}
void normalize(Matrix &basis, gr_ctx_t context) {
    Algebraic sum, term, conjugate, magnitude, denominator, factor;
    for (slong column = 0; column < gr_mat_ncols(basis.value, context); ++column) {
        qqbar_zero(sum.value); slong first = -1;
        for (slong row = 0; row < gr_mat_nrows(basis.value, context); ++row) {
            if (first == -1 && !qqbar_is_zero(basis.at(row, column))) first = row;
            checked(gr_conj(conjugate.value, basis.at(row, column), context));
            checked(gr_mul(term.value, basis.at(row, column), conjugate.value, context));
            checked(gr_add(sum.value, sum.value, term.value, context));
        }
        require(first >= 0 && qqbar_is_real(sum.value) && qqbar_sgn_re(sum.value) > 0,
                AXIOM_NATIVE_INTERNAL_FAILURE);
        checked(gr_sqrt(sum.value, sum.value, context)); bound(sum.value);
        checked(gr_abs(magnitude.value, basis.at(first, column), context)); bound(magnitude.value);
        checked(gr_mul(denominator.value, sum.value, magnitude.value, context));
        checked(gr_conj(conjugate.value, basis.at(first, column), context));
        checked(gr_div(factor.value, conjugate.value, denominator.value, context)); bound(factor.value);
        for (slong row = 0; row < gr_mat_nrows(basis.value, context); ++row) {
            checked(gr_mul(basis.at(row, column), basis.at(row, column), factor.value, context));
            bound(basis.at(row, column));
        }
        require(qqbar_is_real(basis.at(first, column)) && qqbar_sgn_re(basis.at(first, column)) > 0,
                AXIOM_NATIVE_INTERNAL_FAILURE);
        qqbar_zero(sum.value);
        for (slong row = 0; row < gr_mat_nrows(basis.value, context); ++row) {
            checked(gr_conj(conjugate.value, basis.at(row, column), context));
            checked(gr_mul(term.value, basis.at(row, column), conjugate.value, context));
            checked(gr_add(sum.value, sum.value, term.value, context));
        }
        require(qqbar_is_one(sum.value), AXIOM_NATIVE_INTERNAL_FAILURE);
    }
}

AxiomNativeStatus calculate(const char *input, size_t length, size_t dimension, bool vectors,
                            double tolerance, double **output, size_t *count,
                            int32_t *geometric_dimension, uint32_t &precision, int32_t &stage) {
    auto context = field();
    const slong n = static_cast<slong>(dimension);
    Matrix original(n, n, context);
    Rational real, imaginary;
    size_t cursor = 0;
    for (size_t component = 0; component < 2*dimension*dimension; ++component) {
        size_t end = cursor;
        while (end < length && input[end] != ';') ++end;
        parse(input + cursor, end - cursor, (component & 1) ? imaginary.value : real.value);
        if (component & 1) set_pair(original.at((component/2)/dimension, (component/2)%dimension),
                                   real.value, imaginary.value, context);
        if (component + 1 < 2*dimension*dimension) require(end < length, AXIOM_NATIVE_INVALID_ARGUMENT);
        else require(end == length, AXIOM_NATIVE_INVALID_ARGUMENT);
        cursor = end + 1;
    }
    Algebraic requested;
    require(qqbar_set_d(requested.value, tolerance) != 0, AXIOM_NATIVE_INTERNAL_FAILURE);

    stage = 1;
    Spectrum spectrum(context);
    checked(gr_mat_eigenvalues(spectrum.roots, spectrum.multiplicities, original.value, 0, context));
    const slong distinct = gr_vec_length(spectrum.roots, context);
    require(distinct > 0 && distinct <= n && fmpz_vec_length(spectrum.multiplicities) == distinct,
            AXIOM_NATIVE_INTERNAL_FAILURE);
    std::vector<slong> order(static_cast<size_t>(distinct));
    std::iota(order.begin(), order.end(), 0);
    std::sort(order.begin(), order.end(), [&](slong a, slong b) {
        int comparison = qqbar_cmp_re(spectrum.at(a), spectrum.at(b));
        return comparison < 0 || (comparison == 0 && qqbar_cmp_im(spectrum.at(a), spectrum.at(b)) < 0);
    });
    slong total = 0;
    std::vector<slong> multiplicities;
    for (slong index : order) {
        bound(spectrum.at(index));
        auto value = fmpz_vec_entry_ptr(spectrum.multiplicities, index);
        require(fmpz_fits_si(value), AXIOM_NATIVE_INTERNAL_FAILURE);
        slong multiplicity = fmpz_get_si(value);
        require(multiplicity > 0 && multiplicity <= n, AXIOM_NATIVE_INTERNAL_FAILURE);
        multiplicities.push_back(multiplicity); total += multiplicity;
    }
    require(total == n, AXIOM_NATIVE_INTERNAL_FAILURE);

    stage = 2;
    Polynomial characteristic(context), reconstruction(context), linear(context);
    checked(gr_mat_charpoly(characteristic.value, original.value, context));
    checked(gr_poly_one(reconstruction.value, context));
    Algebraic negative;
    for (slong k = 0; k < distinct; ++k) {
        checked(gr_neg(negative.value, spectrum.at(order[k]), context));
        checked(gr_poly_set_coeff_scalar(linear.value, 0, negative.value, context));
        checked(gr_poly_set_coeff_si(linear.value, 1, 1, context));
        for (slong repeat = 0; repeat < multiplicities[k]; ++repeat)
            checked(gr_poly_mul(reconstruction.value, reconstruction.value, linear.value, context));
    }
    require(gr_poly_equal(characteristic.value, reconstruction.value, context) == T_TRUE,
            AXIOM_NATIVE_INTERNAL_FAILURE);
    for (slong k = 1; k < distinct; ++k)
        require(!qqbar_equal(spectrum.at(order[k-1]), spectrum.at(order[k])), AXIOM_NATIVE_INTERNAL_FAILURE);

    std::vector<double> result(2*dimension + (vectors ? 2*dimension*dimension : 0));
    std::vector<Algebraic> rounded_roots(dimension);
    slong offset = 0;
    std::vector<std::pair<double, double>> distinct_projections;
    for (slong k = 0; k < distinct; ++k) {
        stage = 3;
        double r, i;
        project_pair(spectrum.at(order[k]), r, i, precision, context);
        stage = 4;
        for (const auto &previous : distinct_projections)
            require(r != previous.first || i != previous.second, AXIOM_NATIVE_NON_CONVERGENCE);
        distinct_projections.emplace_back(r, i);
        Algebraic rounded;
        set_double_pair(rounded.value, r, i, context);
        stage = 5; certify_projection(spectrum.at(order[k]), rounded.value, requested.value, context);
        for (slong repeat = 0; repeat < multiplicities[k]; ++repeat) {
            result[2*offset] = r; result[2*offset+1] = i;
            qqbar_set(rounded_roots[offset].value, rounded.value);
            ++offset;
        }
    }
    slong geometric = 0;
    if (vectors) {
        Matrix rounded_vectors(n, n, context);
        Algebraic norm_original;
        matrix_norm(norm_original.value, original, context);
        offset = 0;
        for (slong k = 0; k < distinct; ++k) {
            stage = 6;
            Matrix shifted(n, n, context), basis(0, 0, context);
            checked(gr_mat_set(shifted.value, original.value, context));
            for (slong row = 0; row < n; ++row)
                checked(gr_sub(shifted.at(row, row), shifted.at(row, row), spectrum.at(order[k]), context));
            checked(gr_mat_nullspace(basis.value, shifted.value, context));
            const slong nullity = gr_mat_ncols(basis.value, context);
            require(gr_mat_nrows(basis.value, context) == n && nullity >= 1 && nullity <= multiplicities[k],
                    AXIOM_NATIVE_INTERNAL_FAILURE);
            slong rank = -1;
            checked(gr_mat_rank(&rank, basis.value, context));
            require(rank == nullity, AXIOM_NATIVE_INTERNAL_FAILURE);
            geometric += nullity;
            normalize(basis, context);
            // gr_mat_mul requires an already correctly shaped destination.
            Matrix exact_check(n, nullity, context);
            checked(gr_mat_mul(exact_check.value, shifted.value, basis.value, context));
            require(gr_mat_is_zero(exact_check.value, context) == T_TRUE, AXIOM_NATIVE_INTERNAL_FAILURE);
            for (slong repeat = 0; repeat < multiplicities[k]; ++repeat) {
                const slong column = offset + repeat;
                const slong direction = repeat % nullity;
                stage = 3;
                for (slong row = 0; row < n; ++row) {
                    double r, i;
                    project_pair(basis.at(row, direction), r, i, precision, context);
                    const size_t location = 2*dimension + 2*(row*dimension + column);
                    result[location] = r; result[location+1] = i;
                    set_double_pair(rounded_vectors.at(row, column), r, i, context);
                }
            }
            offset += multiplicities[k];
        }
        stage = 7;
        slong rounded_rank = -1;
        checked(gr_mat_rank(&rounded_rank, rounded_vectors.value, context));
        require(rounded_rank == geometric, AXIOM_NATIVE_NON_CONVERGENCE);
        stage = 5;
        Matrix product(n, n, context);
        checked(gr_mat_mul(product.value, original.value, rounded_vectors.value, context));
        Algebraic residual, term, error, norm_vector, scale, root_norm;
        for (slong column = 0; column < n; ++column) {
            qqbar_zero(residual.value); qqbar_zero(norm_vector.value);
            for (slong row = 0; row < n; ++row) {
                checked(gr_mul(term.value, rounded_roots[column].value, rounded_vectors.at(row, column), context));
                checked(gr_sub(error.value, product.at(row, column), term.value, context));
                absolute_one(error.value, error.value, context); max_assign(residual.value, error.value, context);
                absolute_one(term.value, rounded_vectors.at(row, column), context); max_assign(norm_vector.value, term.value, context);
            }
            absolute_one(root_norm.value, rounded_roots[column].value, context);
            checked(gr_add(scale.value, norm_original.value, root_norm.value, context));
            checked(gr_mul(scale.value, scale.value, norm_vector.value, context));
            checked(gr_mul(scale.value, scale.value, requested.value, context));
            require(gr_le(residual.value, scale.value, context) == T_TRUE, AXIOM_NATIVE_NON_CONVERGENCE);
        }
    }
    auto memory = static_cast<double *>(std::malloc(result.size()*sizeof(double)));
    require(memory != nullptr, AXIOM_NATIVE_ALLOCATION_FAILURE);
    std::memcpy(memory, result.data(), result.size()*sizeof(double));
    *output = memory; *count = result.size();
    *geometric_dimension = vectors ? static_cast<int32_t>(geometric) : -1;
    stage = 0;
    return AXIOM_NATIVE_SUCCESS;
}
} // namespace

extern "C" AxiomNativeStatus axiom_complex_matrix_eigen(
    const char *input, size_t input_length, size_t dimension, int32_t vectors,
    double tolerance, double **output, size_t *count,
    int32_t *geometric_dimension, uint32_t *working_precision,
    int32_t *failure_stage) noexcept {
    if (output) *output = nullptr;
    if (count) *count = 0;
    if (geometric_dimension) *geometric_dimension = -1;
    if (working_precision) *working_precision = 0;
    if (failure_stage) *failure_stage = 0;
    if (!input || !output || !count || !geometric_dimension || !working_precision || !failure_stage
        || input_length == 0 || dimension == 0 || (vectors != 0 && vectors != 1)
        || !std::isfinite(tolerance) || tolerance <= 0 || tolerance >= 1)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (dimension > maximum_dimension || input_length > maximum_input_bytes)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        SavedFlags flags;
        return calculate(input, input_length, dimension, vectors != 0, tolerance,
                         output, count, geometric_dimension, *working_precision, *failure_stage);
    } catch (const Failure &failure) { return failure.status; }
    catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}
extern "C" const char *axiom_complex_matrix_eigen_flint_version(void) noexcept {
    return flint_version;
}
