#!/usr/bin/env python3
"""Check real Swift test discovery and the archived native SVG observations."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import xml.etree.ElementTree as ET

from version import ROOT

LISTING_TESTS = {
    'AxiomDocumentTests.CoordinatedPathTests': [
        'testResultsKeepEquivalentParentSpellingsButFollowSourceFiles',
        'testMissingParentHasAStableDomainErrorAndIsNotCreated',
        'testCoordinatedMoveNotifiesTheRegisteredPresenterOfTheActualNewFile',
    ],
    'AxiomDocumentTests.DocumentListingTests': [
        'testHiddenFilesAndDirectoriesKeepExistingEnumerationSemantics',
        'testFileSymlinkRetainsItsNameWithoutFollowingDirectoryLinks',
        'testListingDoesNotDecodeAnInProgressRegularDocument',
        'testNonrecursiveReturnsFilesWithoutDirectoriesNamedAxiom',
        'testRecursiveReturnsDescendantsWithoutDocumentNamedDirectories',
    ],
    'AxiomAutomationTests.DocumentListScopeTests': [
        'testOnlyUsableAliasesAreReturnedAndDepthIsExplicit',
    ],
    'AxiomAutomationTests.ListedPathSpellingTests': [
        'testDirectReaderKeepsTheRequestedParentAndTheAliasName',
        'testScopedReaderDoesNotRewriteAbsoluteOrRelativeDirectoryNames',
        'testDirectoryEntriesKeepTheSelectedNameAndReportLinkTypes',
        'testRetargetedRootDoesNotPublishPathsOutsideTheOriginalAuthorization',
    ],
    'AxiomDocumentTests.DocumentFileOperationsTests': [
        'testTrashUsesNativeServiceOrExplicitUnsupportedError',
        'testCopyPreservesOriginalBytesIdentityAndRevision',
        'testTypedListingsPreserveHiddenAndLinkSemantics',
    ],
}
XCTESTS = {
    **LISTING_TESTS,
    'AxiomAutomationTests.NativeSpatialExportContextTests': [
        'testNativePNGUsesOneCaptureAndNextExportReadsFreshDefinitions',
        'testNativePDFSharesOneCaptureAcrossTwoAndThreeDimensionalBlocks',
        'testTextOnlyNativeExportDoesNotCaptureUnusedGraphDefinitions',
        'testInvalidSpatialSpanStopsBeforeCapturingDefinitions',
    ],
    'AxiomAutomationTests.SpatialExportCaptureTests': [
        'testActualMixedPDFAndSpatialPNGKeepOneMeasurementPerExport',
    ],
    'AxiomAppTests.NativePointReadoutTests': [
        'testHostedPointReadoutHasNativeAXLabelValueAndSelectableCoordinates',
        'testHostedPointReadoutPreservesUpdatedNamesSignedZeroAndFullPrecision',
        'testHostedPointReadoutCopiesAdvertisedNativeSelectionTypes',
    ],
    'AxiomAutomationTests.StatisticalFenceRenderingTests': [
        'testNativeCoreGraphicsSeparatesTheOutlierFromTheWhisker',
    ],
    'AxiomAppTests.NativeToneTests': [
        'testActualRendererPreservesFrequencyGainAndStereoAtBothRangeEnds',
        'testActualRendererUpdatesControlsAndProducesZeroAfterMute',
        'testActualMixerRetainsIndependentRelativeGains',
        'testActualRendererLimitsHeadroomAndRejectsExcessVoices',
        'testCoordinateCueRendersTheSelectedStereoSideOffline',
        'testToneLayoutUsesTheNativeTypesetterAndRejectsWrongAudioFormats',
    ],
    'AxiomAutomationTests.WorkspaceToneTests': ['testNativeToneLayoutHasVisibleWidthAndHeight'],
}
SWIFT_TESTS = {
    'AxiomAppTests': [
        'nativeHelpLoadsTheInstalledLibraryAndBothActualWorkspaces()',
        'plotTracePublishesCoordinatesAndReplacesActionsWithTheLatestDocument()',
        'nativeStatisticNameAndSelectableValueUpdateIndependently()',
        'longStatisticalSourcePreservesEveryCommitDuringRapidInput()',
        'sourceTextRetainsCaretAcrossRepaintDuringTypingAndAppliesActualRevisions()',
        'sceneCameraAdjustsInertiaWithoutChangingTheDocumentPoseOrDisablingControls()',
        'documentCardRendersOpaqueAtBothScalesWithReducedTransparency()',
        'nativeSVGImageDecoderPreservesTheOriginalAssetColorsAndOrientation()',
    ],
    'AxiomRecognitionTests': ['nativeHandwritingRasterizationRetainsSourceCoordinateOrientation()'],
}


def require(ok, detail):
    if not ok:
        raise ValueError(detail)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check_cases(path, required):
    raw = path.read_bytes()
    report = ET.fromstring(raw)
    entries = report.findall('.//testcase')
    require(entries, f'Empty test results in {path}')
    for tag in ('error', 'failure', 'skipped'):
        require(not report.findall('.//'+tag), f'The native suite contains a {tag} in {path}')
    names = [(item.get('classname'), item.get('name')) for item in entries]
    for suite, methods in required.items():
        for method in methods:
            require(names.count((suite, method)) == 1, f'Expected one actual result for {suite}.{method}')
    return {'path': path.name, 'sha256': digest(raw), 'executed': len(entries), 'requiredMethods': required}


def check_svg(directory):
    original = json.loads((ROOT / 'Docs/ValidationCases/FormatRoundtrip.json').read_text())['assets']['svg'].encode()
    report = json.loads((directory / 'NativeSVGImageResults.json').read_text())
    require(report['sourceSHA256'] == digest(original), 'Wrong SVG input in the native rendering result')
    require([item['scale'] for item in report['results']] == [1, 2], 'Expected both native raster scales')
    files = {}
    for observation in report['results']:
        scale = int(observation['scale'])
        size = (320*scale, 240*scale)
        require((observation['width'], observation['height']) == size and observation['interiorSamples'] == 36
                and 0 <= observation['maximumChannelDifference'] <= 3, 'Native SVG comparison did not pass')
        for category in ('decoded', 'reference-input'):
            name = f'native-svg-{category}-{scale}x.png'
            data = (directory / name).read_bytes()
            require(data[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR'
                    and struct.unpack('>II', data[16:24]) == size, 'Unexpected raster dimensions: ' + name)
            files[name] = digest(data)
    return {'measurements': report, 'pngSHA256': files}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifacts', type=Path, default=ROOT / 'artifacts')
    directory = parser.parse_args().artifacts
    result = {'xctest': check_cases(directory / 'native-tests.xml', XCTESTS),
              'swiftTesting': check_cases(directory / 'native-tests-swift-testing.xml', SWIFT_TESTS),
              'svg': check_svg(directory / 'rendering'), 'physicalAcceptance': 'pending',
              'scope': 'Named native method execution and original sample comparisons only.'}
    (directory / 'NativeMethods.json').write_text(json.dumps(result, indent=2)+'\n')
    print('Verified native test discovery and both SVG raster sizes.')


if __name__ == '__main__':
    main()
