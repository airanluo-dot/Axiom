#!/usr/bin/env python3
"""Run every independent executable reference suite and retain each outcome.

A failed mathematical suite still fails this command, but does not prevent the
remaining independent suites from producing evidence for the same source.
"""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import time
import uuid

from release_gate import source_fingerprint
from test_formula_context_reference import git_metadata
from version import ROOT, version


SUITES = (
    'test_interfaces.py',
    'test_installed_examples_reference.py',
    'test_precision_reference.py',
    'test_rational_projection_reference.py',
    'test_scientific_functions_reference.py',
    'test_linear_algebra_reference.py',
    'test_matrix_operations_reference.py',
    'test_matrix_input_reference.py',
    'test_distribution_moments_reference.py',
    'test_distribution_density_reference.py',
    'test_normal_tail_reference.py',
    'test_normal_interval_reference.py',
    'test_student_interval_reference.py',
    'test_inference_reference.py',
    'test_descriptive_reference.py',
    'test_statistical_plot_fences_reference.py',
    'test_statistical_plot_expressions_reference.py',
    'test_statistical_bin_edges_reference.py',
    'test_statistical_bin_projection_reference.py',
    'test_formula_context_reference.py',
    'test_recognized_latex_reference.py',
    'test_handwriting_diagnostics.py',
    'test_scope_boundary_reference.py',
    'test_exact_geometry_reference.py',
    'test_spatial_entities_reference.py',
    'test_complex_hyperbolic_reference.py',
    'test_complex_elementary_reference.py',
    'test_complex_arithmetic_reference.py',
    'test_polynomial_factor_reference.py',
    'test_native_polynomial_solve_reference.py',
    'test_sturm_zero_root_solve_reference.py',
    'test_rational_partial_fractions_reference.py',
    'test_polynomial_exclusions_reference.py',
    'test_quadratic_projection_reference.py',
    'test_list_control_reference.py',
    'test_conditional_component_shapes.py',
    'test_nested_control_shapes.py',
    'test_collection_control_shapes.py',
    'test_arc_intersections_reference.py',
    'test_conic_precision_reference.py',
    'test_factored_conic_reference.py',
    'test_centered_rank_one_reference.py',
    'test_small_eigen_reference.py',
    'test_planar_geometry_reference.py',
    'test_matrix_quadrature_reference.py',
    'test_inference_quantile_reference.py',
    'test_matrix_range_reference.py',
    'test_radian_reference.py',
    'test_graph_contact_reference.py',
    'test_reciprocal_domain_reference.py',
    'test_elementary_graph_reference.py',
    'test_radian_propagation_reference.py',
    'test_discrete_distribution_reference.py',
    'test_discrete_exact_reference.py',
    'test_geometry_measurement_reference.py',
    'test_geometry_constraint_residual_reference.py',
    'test_geometry_linear_projection_reference.py',
    'test_workspace_radians.py',
    'test_format_roundtrip_reference.py',
    'test_tone_reference.py',
    'test_natural_precision_reference.py',
    'test_conic_transform_reference.py',
    'test_centered_affine_reference.py',
    'test_formula_insertion_boundary_reference.py',
    'test_drag_source_reference.py',
    'test_document_list_reference.py',
    'test_statistical_plot_persistence_reference.py',
    'test_document_file_reference.py',
    'test_document_compatibility_reference.py',
    'test_batch_reference.py',
    'test_complex_determinant_reference.py',
    'test_complex_matrix_inverse_reference.py',
    'test_complex_matrix_inverse_unified_reference.py',
    'test_complex_matrix_rref_reference.py',
    'test_complex_matrix_spaces_reference.py',
    'test_conic_area_reference.py',
    'test_conic_perimeter_reference.py',
    'test_student_workflow.py',
)


def main():
    directory = ROOT / 'artifacts/protocol/reference-logs'
    directory.mkdir(parents=True, exist_ok=True)
    run_identifier = uuid.uuid4().hex
    receipt = {
        'schemaVersion': 1,
        'startedAt': datetime.now(timezone.utc).isoformat(),
        'sourceCommit': git_metadata('rev-parse', 'HEAD'),
        'sourceFingerprint': source_fingerprint(),
        'version': version(),
        'worktreeChanges': git_metadata('status', '--porcelain').splitlines(),
        'results': [],
        'scope': 'Independent actual executable checks; not native UI or complete feature acceptance.',
    }
    for name in SUITES:
        log = directory / (Path(name).stem + '.log')
        command = [sys.executable, str(ROOT / 'script' / name)]
        if name == 'test_formula_insertion_boundary_reference.py':
            command += ['--exercise-editor']
        if name == 'test_handwriting_diagnostics.py':
            command += ['--binary-dir', str(ROOT / '.build/debug')]
        if name == 'test_student_workflow.py':
            command += ['--output', str(ROOT / 'artifacts/student-workflow/runs' / run_identifier)]
        began = time.monotonic()
        with log.open('w') as stream:
            result = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT)
        entry = {
            'script': 'script/' + name,
            'command': command,
            'exitCode': result.returncode,
            'elapsedSeconds': time.monotonic() - began,
            'log': str(log.relative_to(ROOT)),
            'logSHA256': hashlib.sha256(log.read_bytes()).hexdigest(),
        }
        receipt['results'].append(entry)
        print(name + ': exit ' + str(result.returncode), flush=True)
        if result.returncode != 0:
            print('\n'.join(log.read_text(errors='replace').splitlines()[-30:]), flush=True)
    receipt['finishedAt'] = datetime.now(timezone.utc).isoformat()
    receipt['passed'] = all(item['exitCode'] == 0 for item in receipt['results'])
    (directory.parent / 'ReferenceSuiteResults.json').write_text(json.dumps(receipt, indent=2) + '\n')
    return 0 if receipt['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
