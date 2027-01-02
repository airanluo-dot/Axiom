# Actual WinUI input, real local recognition and pixels from the live window.
# Baseline mode records failures in the old binary without making them a gate;
# the same assertions are mandatory for the fixed binary. No recognition output
# or document value is injected into the app.
param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$Destination,[switch]$Baseline)
$ResultFile="ink-ui.json"
. "$PSScriptRoot\DesktopUITest.ps1"
$report['recognitionResults']=@()
function Draw-Fraction([string]$Evidence) {
    Keys '^i'
    $canvas=Find-Control 'MathGraph'
    $r=$canvas.Current.BoundingRectangle
    $fixturePath="$PSScriptRoot\..\..\Docs\ValidationCases\HandwritingFraction.strokes.json"
    $fixture=Get-Content -Raw -Encoding UTF8 $fixturePath|ConvertFrom-Json
    $scale=[Math]::Min(2.6,$r.Height/135)
    $plan=@()
    $xy=[System.Collections.Generic.List[double]]::new()
    $counts=[System.Collections.Generic.List[int]]::new()
    foreach($stroke in $fixture.strokes) {
        $points=@()
        foreach($point in $stroke.points) {
            $x=[int]($r.Left+$r.Width*.22+($point.x-98)*$scale)
            $y=[int]($r.Top+$r.Height*.17+($point.y-36)*$scale)
            $points+=@([pscustomobject]@{x=$x;y=$y})
            $xy.Add($x-[int]$r.Left);$xy.Add($y-[int]$r.Top)
        }
        $plan+=@([pscustomobject]@{points=$points})
        $counts.Add($points.Count)
    }
    $reference="$Destination\$Evidence-FixtureReference.png"
    [InkInput]::SaveFixtureReference($reference,[int]$r.Width,[int]$r.Height,$xy.ToArray(),$counts.ToArray())
    for($strokeIndex=0;$strokeIndex-lt $plan.Count;$strokeIndex++) {
        $points=$plan[$strokeIndex].points
        $down=$false
        try {
            for($pointIndex=0;$pointIndex-lt $points.Count;$pointIndex++) {
                $point=$points[$pointIndex]
                $timer=[Diagnostics.Stopwatch]::StartNew()
                [InkInput]::MovePointer($point.x,$point.y)
                if(!$down){[InkInput]::LeftButton($true);$down=$true}
                # Observe the actual canvas before sending the next sample. The
                # previous SetCursorPos-only driver drew endpoint chords, even
                # though the accessible stroke count correctly reported three.
                try {Wait-For {[InkInput]::HasInkAt($point.x,$point.y)} 'A real MOVE sample did not appear on the handwriting canvas' 5}
                catch {
                    Trace-UI 'ink-point-missing' @{stroke=$strokeIndex;point=$pointIndex;x=$point.x;y=$point.y;milliseconds=$timer.ElapsedMilliseconds}
                    throw
                }
                Trace-UI 'ink-point-visible' @{stroke=$strokeIndex;point=$pointIndex;x=$point.x;y=$point.y;milliseconds=$timer.ElapsedMilliseconds}
            }
        } finally {if($down){[InkInput]::LeftButton($false)}}
        Start-Sleep -Milliseconds 100
    }
    Wait-For {(Find-Control 'MathGraph').Current.Name -match '3 笔'} 'The UI did not receive three real pointer strokes'
    $actual="$Destination\$Evidence.png"
    Capture-Element (Find-Control 'MathGraph') $actual
    $coverage=[InkInput]::Compare($reference,$actual)
    $shapeOK=$coverage[0]-gt .9 -and $coverage[1]-gt .9
    Record 'Real mouse input draws the fraction fixture curves before recognition' $shapeOK @{
        reference=$reference;actual=$actual;coverage=$coverage;fixture=(Get-FileHash $fixturePath).Hash;points=$counts.ToArray();input='SendInput MOVE | MOVE_NOCOALESCE | ABSOLUTE | VIRTUALDESK'}
    # An invalid input fixture is a harness failure in either mode. Do not run
    # the remaining fraction assertions and call them a successful reproduction.
    if(!$shapeOK){throw 'Mouse input did not draw the fixture shape; recognition assertions are not applicable'}
    $script:drawnFraction=@{fixture=$fixture;actual=$actual;reference=$reference}
}
function Normalize-InkDrawing($Drawing) {
    $points=@($Drawing.strokes|ForEach-Object {$_.points})
    $x=$points|Measure-Object x -Minimum -Maximum
    $y=$points|Measure-Object y -Minimum -Maximum
    $width=$x.Maximum-$x.Minimum;$height=$y.Maximum-$y.Minimum
    if($width-le 0 -or $height-le 0){throw 'The recorded drawing has no two-dimensional extent'}
    [pscustomobject]@{strokes=@($Drawing.strokes|ForEach-Object {
        [pscustomobject]@{points=@($_.points|ForEach-Object {
            [pscustomobject]@{x=($_.x-$x.Minimum)/$width;y=($_.y-$y.Minimum)/$height}
        })}
    })}
}
function Measure-FractionDrawing($Drawing) {
    $result=[ordered]@{complete=$false;strokes=@();actualCounts=@($Drawing.strokes|ForEach-Object {$_.points.Count})}
    if(@($Drawing.strokes).Count-ne 3){return [pscustomobject]$result}
    $expected=Normalize-InkDrawing $script:drawnFraction.fixture
    $observed=Normalize-InkDrawing $Drawing
    for($index=0;$index-lt 3;$index++) {
        $wanted=$expected.strokes[$index].points
        $actual=$observed.strokes[$index].points
        $landmarks=0;$onCurve=0
        foreach($point in $wanted) {
            foreach($sample in $actual) {
                $dx=$point.x-$sample.x;$dy=$point.y-$sample.y
                if($dx*$dx+$dy*$dy-le .0004){$landmarks++;break}
            }
        }
        foreach($sample in $actual) {
            for($segment=1;$segment-lt $wanted.Count;$segment++) {
                $a=$wanted[$segment-1];$b=$wanted[$segment]
                $dx=$b.x-$a.x;$dy=$b.y-$a.y
                $t=(($sample.x-$a.x)*$dx+($sample.y-$a.y)*$dy)/($dx*$dx+$dy*$dy)
                $t=[Math]::Max(0,[Math]::Min(1,$t))
                $ex=$sample.x-($a.x+$t*$dx);$ey=$sample.y-($a.y+$t*$dy)
                if($ex*$ex+$ey*$ey-le .0004){$onCurve++;break}
            }
        }
        $result.strokes+=@([ordered]@{expectedPoints=$wanted.Count;actualPoints=$actual.Count;
            retainedLandmarks=$landmarks;pointsOnFixtureCurve=$onCurve;
            complete=$actual.Count-ge $wanted.Count -and $landmarks-eq $wanted.Count -and $onCurve-eq $actual.Count})
    }
    $result.complete=@($result.strokes|Where-Object {!$_.complete}).Count-eq 0
    [pscustomobject]$result
}
Scenario 'DispatchOriginal' {
    $expectedRows=(Get-Content "$Folder\Examples\Exact.axiom" -Raw -Encoding UTF8|ConvertFrom-Json).blocks.Count+1
    Open-App '--example Exact'
    Draw-Fraction 'BeforeRecognition'
    $before="$Destination\BeforeRecognition.png"
    Capture-Element (Find-Control 'MathGraph') $before
    $processes=@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($script:app.Id)"|Where-Object {$_.Name -ieq 'axiom.exe'})
    if($processes.Count-ne 1){throw 'Cannot identify the real studio process for controlled delay'}
    $script:suspended=[InkInput]::Pause([int]$processes[0].ProcessId)
    Click (Find-Control 'RecognizeFormula')
    Keys '^2'
    Edit-Value 'MathInput' '7+8'
    Capture-Element (Find-Control 'MathGraph') "$Destination\WhileRecognitionPending.png"
    [InkInput]::Resume($script:suspended)
    Wait-For {Find-Control 'RecognitionCorrection' -Optional} 'Recognition did not reach the real review dialog' 150
    $rawRecognition=Text-Value 'RecognitionCorrection'
    $rawObservation=[ordered]@{phase='review before manual correction';text=$rawRecognition;baseline=[bool]$Baseline;original=$before}
    $report.recognitionResults+=@($rawObservation)
    $rawObservation|ConvertTo-Json -Depth 6|Set-Content "$Destination\RecognitionRaw.json" -Encoding UTF8
    Trace-UI 'recognition-raw-result' $rawObservation
    $original=Find-Control 'RecognitionOriginal' -Optional
    if(!$original){$original=Find-Control '识别原件' -Name}
    $after="$Destination\ReviewOriginal.png"
    Capture-Element $original $after
    $coverage=[InkInput]::Compare($before,$after)
    Record 'Review uses captured handwriting after switching to 2D' ($coverage[0]-gt .82 -and $coverage[1]-gt .82) @{coverage=$coverage;before=$before;review=$after}
    Save-WindowImage $script:app.MainWindowHandle 'DelayedRecognitionReview'
    (Find-Control 'RecognitionCorrection').GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('2/4')
    $adoptions=Operation-Count 'adopt'
    Click (Find-Control '添加到工作表' -Name)
    Wait-For {(Operation-Count 'adopt')-gt $adoptions} 'The reviewed correction was not adopted'
    Wait-For {Select-String $env:AXIOM_DESKTOP_LOG -Pattern " $($script:app.Id) Presented $expectedRows rows," -Quiet} 'The adopted row did not reach the real UI'
    Record 'Adopting recognition preserves input typed while recognition was pending' ((Text-Value 'MathInput')-ceq '7+8') (Text-Value 'MathInput')
    $document="$Destination\CorrectedInk.axiom"
    Keys '^s'
    Save-Dialog $document
    Wait-For {Test-Path $document} 'The corrected document was not saved'
    $saved=Get-Content $document -Raw -Encoding UTF8|ConvertFrom-Json
    $block=@($saved.blocks|Where-Object {$_.source -ceq '2/4'})
    if($block.Count-ne 1){throw 'The correction did not create exactly one expression'}
    Record 'Saving retains both the newer editor draft and the recognized row' (@($saved.blocks|Where-Object {$_.source -ceq '7+8'}).Count-eq 1 -and $block.Count-eq 1) @{
        sources=@($saved.blocks|ForEach-Object {$_.source});editor=Text-Value 'MathInput'}
    $receipt=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($block[0].asset.data))|ConvertFrom-Json
    $shape=Measure-FractionDrawing $receipt.sourceResult.sourceDrawing
    $receipt|ConvertTo-Json -Depth 32|Set-Content "$Destination\SavedRecognitionReceipt.json" -Encoding UTF8
    Record 'Saved correction retains every original curve landmark and unmodified recognition result' ($receipt.reviewedSource -ceq '2/4' -and $receipt.sourceResult.text -ceq $rawRecognition -and $shape.complete) @{
        rawText=$rawRecognition;savedRawText=$receipt.sourceResult.text;reviewedSource=$receipt.reviewedSource;shape=$shape;receipt="$Destination\SavedRecognitionReceipt.json"}
    $hash=(Get-FileHash $document).Hash
    Close-App
    Open-App ('"'+$document+'"')
    Record 'Reopen retains the independent editor draft that was later saved' ((Text-Value 'MathInput')-ceq '7+8' -and (Find-Control 'MathReadout').Current.Name-eq '15') @{
        editor=Text-Value 'MathInput';value=(Find-Control 'MathReadout').Current.Name}
    Keys '^f'
    Wait-For {Find-NamedMatch '^公式、数据或名称$' -Edit -Optional} 'The worksheet search did not open'
    (Find-NamedMatch '^公式、数据或名称$' -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue('2/4')
    Click (Find-Control '确定' -Name)
    Wait-For {(Find-Control 'MathReadout').Current.Name -eq '1/2' -and (Text-Value 'MathInput')-ceq '2/4'} 'The reopened corrected result is not 1/2'
    Record 'Reopen retains exact 1/2 and byte-identical evidence file' ((Text-Value 'MathInput')-ceq '2/4' -and (Get-FileHash $document).Hash-eq $hash) @{sha256=$hash;value=(Find-Control 'MathReadout').Current.Name}
    Save-WindowImage $script:app.MainWindowHandle 'CorrectedInkReopened'
    Close-App
}
Scenario 'ClearThenSelectedImageOCR' {
    $image="$Destination\SelectedWords.png"
    $bitmap=[System.Drawing.Bitmap]::new(700,180)
    $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
    $font=[System.Drawing.Font]::new('Arial',42,[System.Drawing.FontStyle]::Regular,[System.Drawing.GraphicsUnit]::Pixel)
    try {
        $graphics.Clear([System.Drawing.Color]::White)
        $graphics.DrawString('ORANGE LEMON',$font,[System.Drawing.Brushes]::Black,35,55)
        $bitmap.Save($image,[System.Drawing.Imaging.ImageFormat]::Png)
    }finally{$font.Dispose();$graphics.Dispose();$bitmap.Dispose()}
    Open-App ('"'+$image+'"')
    Wait-For {$p=Find-Control '识别原图' -Name -Optional;$p -and !$p.Current.IsOffscreen} 'The selected image preview did not load'
    Click (Find-Control '新建书写区' -Name)
    Menu '工具' '识别所选图片中的文字…'
    $found=$false
    try {Wait-For {Find-Control 'RecognitionCorrection' -Optional} 'No selected-image OCR review after Clear' 15;$found=$true}catch{}
    $words=if($found){Text-Value 'RecognitionCorrection'}else{''}
    Record 'Text OCR after Clear reads the explicitly selected image' ($found -and $words -match 'ORANGE' -and $words -match 'LEMON') @{text=$words;image=$image}
    if($found){Save-WindowImage $script:app.MainWindowHandle 'SelectedImageAfterClear';Click (Find-Control '取消' -Name)}
    Close-App
}
Scenario 'UnsavedInkSwitch' {
    Open-App '--example Exact'
    $source=Text-Value 'MathInput'
    Draw-Fraction 'BeforeSwitch'
    Menu '帮助' '示例 · 抛物线与直线'
    $cancel=$null
    try {Wait-For {Find-Control '2' -Optional} 'No unsaved-ink switch prompt' 4;$cancel=Find-Control '2'}catch{}
    Record 'Document switch offers Cancel for unsaved handwriting' ([bool]$cancel) @{source=$source}
    if($cancel) {
        Click $cancel
        Keys '^i'
        Record 'Cancel preserves the document and all pen strokes' ((Text-Value 'MathInput')-ceq $source -and (Find-Control 'MathGraph').Current.Name -match '3 笔') @{}
        Menu '帮助' '示例 · 抛物线与直线'
        Wait-For {Find-Control '6' -Optional} 'Save-before-switch choice not shown'
        Click (Find-Control '6')
        $strokes="$Destination\BeforeSwitch.strokes.json"
        Save-Dialog $strokes
        Wait-For {Test-Path $strokes} 'Saving the pen draft before switch failed'
        $saved=Get-Content $strokes -Raw|ConvertFrom-Json
        $shape=Measure-FractionDrawing $saved
        Record 'Save-before-switch preserves every original curve landmark' $shape.complete @{path=$strokes;sha256=(Get-FileHash $strokes).Hash;shape=$shape}
    }
    Wait-For {(Text-Value 'MathInput')-cne $source} 'The requested example did not open'
    Keys '^i'
    Record 'Successful document switch clears the previous document canvas' ((Find-Control 'MathGraph').Current.Name -match '0 笔') (Find-Control 'MathGraph').Current.Name
    if(!$Baseline){Close-App}
}
Scenario 'InkWriteFailure' {
    Open-App '--example Exact'
    Draw-Fraction 'BeforeInkWriteFailure'
    $target="$Destination\Occupied.strokes.json"
    [IO.File]::WriteAllBytes($target,[Text.Encoding]::UTF8.GetBytes("existing file must survive`r`n"))
    $before=(Get-FileHash $target).Hash
    # Let the file picker check ordinary write access, but deny DELETE/rename
    # during the actual atomic commit. A truncating baseline writer can damage
    # this file; the fixed writer must fail while preserving it byte-for-byte.
    $locked=[IO.FileStream]::new($target,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
    try {
        Click (Find-Control 'Inspect')
        Save-Dialog $target
        Wait-For {Find-Control '6' -Optional} 'The file picker did not ask before replacing the occupied destination'
        Click (Find-Control '6')
        $reported=$false;$failure=@{notice=$null}
        try {Wait-For {$failure.notice=Find-NativeNotice;[bool]$failure.notice} 'The failed pen-file write was not reported' 4;$reported=$true}catch{}
        $status=Find-Control 'Status' -Optional
        $errorDetails=@{message=if($reported){$failure.notice.message}else{''};status=if($status){$status.Current.Name}else{''};
            buttonId=if($reported){$failure.notice.button.Current.AutomationId}else{''}}
        Record 'Occupied pen-file replacement reports an error instead of success' $reported $errorDetails
        if($reported){Save-WindowImage $script:app.MainWindowHandle 'InkWriteFailure';Click $failure.notice.button}
        Record 'Occupied pen-file failure leaves old bytes unchanged' ((Get-FileHash $target).Hash-eq $before) @{path=$target;sha256=$before}
        [void]$script:app.CloseMainWindow()
        $preserved=$false
        try {Wait-For {Find-Control '2' -Optional} 'Failed export cleared the unsaved handwriting warning' 4;$preserved=$true}catch{}
        if($preserved){Click (Find-Control '2')}
        $script:app.Refresh()
        Record 'Failed pen-file export preserves the dirty draft and allows Cancel' ($preserved -and !$script:app.HasExited -and (Find-Control 'MathGraph').Current.Name -match '3 笔') @{}
    }finally{$locked.Dispose()}
    if($script:app.HasExited){return}
    [void]$script:app.CloseMainWindow()
    Wait-For {Find-Control '7' -Optional} 'Unsaved pen draft was not retained for the final close choice'
    Click (Find-Control '7')
    if(!$script:app.WaitForExit(12000) -or $script:app.ExitCode){throw 'Window did not close after the explicit discard choice'}
}
$report.passed=$report.issues.Count-eq 0 -and @($report.checks|Where-Object {!$_.passed}).Count-eq 0
$report|ConvertTo-Json -Depth 16|Set-Content "$Destination\ink-ui.json" -Encoding UTF8
if(!$Baseline -and !$report.passed){throw 'Ink UI reliability regression failed; see ink-ui.json and the real screenshots.'}
