#!/usr/bin/env python3
"""Verifier controls only; these synthetic dictionaries are not product evidence."""
import unittest
from test_tone_reference import check


class ToneCheckerTests(unittest.TestCase):
    def test_existing_exact_scalar_envelope(self):
        case = {'expected': {'exact': '21'}}
        self.assertEqual(check(case, {'value': {'exact': {'_0': {'numerator': '21', 'denominator': '1'}}}}, None), [])
        self.assertTrue(check(case, {'value': {'exact': {'_0': {'numerator': '20', 'denominator': '1'}}}}, None))

    def test_source_and_projection_must_both_match(self):
        case = {'expected': {'tone': {'frequency': '400', 'gain': '1/4'}}}
        tone = {'frequency': 400, 'gain': 0.25, 'maximumGain': 1.65, 'frequencySource': '400', 'gainSource': '1/4'}
        response = {'value': {'tone': {'_0': tone}}, 'exact': False}
        self.assertEqual(check(case, response, None), [])
        tone['frequencySource'] = '401'
        self.assertTrue(check(case, response, None))
        tone['frequencySource'] = '400'; tone['gain'] = 0
        self.assertTrue(check(case, response, None))

    def test_missing_members_and_wrong_errors_fail(self):
        self.assertTrue(check({'expected': {'list': [{'tone': {'frequency': '400', 'gain': '1/4'}}]}},
                              {'value': {'list': {'_0': []}}}, None))
        self.assertTrue(check({'expected': {'error': 'domain_error'}}, {}, {'code': 'unknown_function'}))

    def test_nonfinite_and_exactness_forgery_fail(self):
        case = {'expected': {'tone': {'frequency': '400', 'gain': '1/4'}}}
        tone = {'frequency': 400, 'gain': 0.25, 'maximumGain': 1.65, 'frequencySource': '400', 'gainSource': '1/4'}
        response = {'value': {'tone': {'_0': tone}}, 'exact': True}
        self.assertTrue(check(case, response, None))
        response['exact'] = False; tone['frequency'] = float('nan')
        self.assertTrue(check(case, response, None))


if __name__ == '__main__':
    unittest.main()
