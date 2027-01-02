# Actual WinUI input, real local recognition and pixels from the live window.
# Baseline mode records failures in the old binary without making them a gate;
# the same assertions are mandatory for the fixed binary. No recognition output
# or document value is injected into the app.
param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$Destination,[switch]$Baseline)
$ResultFile="ink-ui.json"
. "$PSScriptRoot\DesktopUITest.ps1"
function Draw-Fraction {
    Keys '^i'
    $canvas=Find-Control 'MathGraph'
    $r=$canvas.Current.BoundingRectangle
    $fixture=Get-Content -Raw -Encoding UTF8 "$PSScriptRoot\..\..\Docs\ValidationCases\HandwritingFraction.strokes.json"|ConvertFrom-Json
    $scale=[Math]::Min(2.6,$r.Height/135)
    foreach($stroke in $fixture.strokes) {
        $first=$true
        foreach($point in $stroke.points) {
            [void][InkInput]::SetCursorPos([int]($r.Left+$r.Width*.22+($point.x-98)*$scale),[int]($r.Top+$r.Height*.17+($point.y-36)*$scale))
            if($first){[InkInput]::mouse_event(2,0,0,0,[UIntPtr]::Zero);$first=$false}
            Start-Sleep -Milliseconds 40
        }
        [InkInput]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
        Start-Sleep -Milliseconds 140
    }
    Wait-For {(Find-Control 'MathGraph').Current.Name -match '3 笔'} 'The UI did not receive three real pointer strokes'
}
Scenario 'DispatchOriginal' {
    $expectedRows=(Get-Content "$Folder\Examples\Exact.axiom" -Raw -Encoding UTF8|ConvertFrom-Json).blocks.Count+1
    Open-App '--example Exact'
    Draw-Fraction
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
    Record 'Saved correction retains original strokes and review receipt' ($receipt.reviewedSource -ceq '2/4' -and $receipt.sourceResult.sourceDrawing.strokes.Count-eq 3) $receipt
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
    Draw-Fraction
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
        Record 'Save-before-switch preserves the original three strokes' ($saved.strokes.Count-eq 3) @{path=$strokes;sha256=(Get-FileHash $strokes).Hash}
    }
    Wait-For {(Text-Value 'MathInput')-cne $source} 'The requested example did not open'
    Keys '^i'
    Record 'Successful document switch clears the previous document canvas' ((Find-Control 'MathGraph').Current.Name -match '0 笔') (Find-Control 'MathGraph').Current.Name
    if(!$Baseline){Close-App}
}
Scenario 'InkWriteFailure' {
    Open-App '--example Exact'
    Draw-Fraction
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
        $reported=$false
        try {Wait-For {Find-Control '1' -Optional} 'The failed pen-file write was not reported' 4;$reported=$true}catch{}
        Record 'Occupied pen-file replacement reports an error instead of success' $reported @{}
        if($reported){Save-WindowImage $script:app.MainWindowHandle 'InkWriteFailure';Click (Find-Control '1')}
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
