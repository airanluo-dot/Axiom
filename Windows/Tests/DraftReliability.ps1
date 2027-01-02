# Real WinUI edit/confirm/cancel sequences against the packaged studio process.
param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$Destination,[switch]$Baseline)
$ResultFile='draft-ui.json'
. "$PSScriptRoot\DesktopUITest.ps1"
function Read-Document([string]$Path) {Get-Content $Path -Raw -Encoding UTF8|ConvertFrom-Json}
function Save-Document([string]$Path,[switch]$New) {
    $revision=if(Test-Path $Path){(Read-Document $Path).revision}else{''}
    Click (Find-Control 'SaveFile')
    if($New){Save-Dialog $Path}
    Wait-For {(Test-Path $Path) -and (Read-Document $Path).revision-ne $revision} "Document was not saved: $Path"
}
function Field([string]$Prefix,[string]$Value) {
    $pattern='^'+[regex]::Escape($Prefix)
    Wait-For {Find-NamedMatch $pattern -Edit -Optional} "Dialog field is absent: $Prefix"
    (Find-NamedMatch $pattern -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Value)
}
function Summary-Dialog {Submenu '工具' '统计与概率' '描述统计…';Field '列号' '1'}
function Summary-Text {
    Wait-For {(Find-Control 'MathReport' -Optional) -or (Find-NamedMatch '(?m)^样本量' -Optional)} 'Statistics report did not appear'
    $element=Find-Control 'MathReport' -Optional
    if(!$element){$element=Find-NamedMatch '(?m)^样本量'}
    $element.Current.Name
}
function Close-Report {Click (Find-Control '关闭' -Name)}
function Apply-Current {
    $old=Operation-Count 'update'
    Click (Find-Control 'ApplyFormula')
    Wait-For {(Operation-Count 'update')-gt $old} 'The actual table update was not acknowledged'
}
function Binary64-Hex($Value) {
    [BitConverter]::DoubleToInt64Bits([double]$Value).ToString('X16')
}
Scenario 'TableDraftActions' {
    $csv="$Destination\DraftTable.csv"
    [IO.File]::WriteAllText($csv,"sample`n1`n2`n3`n",[Text.UTF8Encoding]::new($false))
    Open-App ('"'+$csv+'"')
    $document="$Destination\DraftTable.axiom"
    Save-Document $document -New
    $draft="sample`n1`n2`n9"
    Edit-Value 'MathInput' $draft
    Summary-Dialog
    Click (Find-Control '取消' -Name)
    Record 'Cancel statistics keeps the unapplied table draft' ((Normalize-Text (Text-Value 'MathInput'))-ceq $draft -and (Read-Document $document).blocks[0].table.rows[2][0]-eq '3') @{}
    Summary-Dialog
    Field '列号' '0'
    Click (Find-Control '确定' -Name)
    Wait-For {Find-Control '1' -Optional} 'An invalid table column was not rejected'
    Click (Find-Control '1')
    Record 'Invalid table column keeps the unapplied draft' ((Normalize-Text (Text-Value 'MathInput'))-ceq $draft -and (Read-Document $document).blocks[0].table.rows[2][0]-eq '3') @{}
    Summary-Dialog
    Click (Find-Control '确定' -Name)
    $summary=Summary-Text
    Record 'Statistics uses 1,2,9 from the latest draft and reports mean 4' ($summary-match '(?m)^均值\s+4\s*$' -and $summary-match '(?m)^总和\s+12\s*$') $summary
    Save-WindowImage $script:app.MainWindowHandle 'LatestDraftMean'
    Close-Report
    Save-Document $document
    Record 'Saving statistics preserves the value 9 in the actual document' ((Read-Document $document).blocks[0].table.rows[2][0]-eq '9') @{path=$document;sha256=(Get-FileHash $document).Hash}
    Close-App
    Open-App ('"'+$document+'"')
    Record 'Reopened table retains the value 9' ((Normalize-Text (Text-Value 'MathInput')).TrimEnd()-eq $draft) (Text-Value 'MathInput')

    # Recreate the independent histogram bug: the committed table contains 3,
    # then the user types 9 and opens the chart form without pressing Apply.
    Edit-Value 'MathInput' "sample`n1`n2`n3"
    Apply-Current
    Save-Document $document
    Edit-Value 'MathInput' $draft
    Menu '工具' '表格 · 直方图'
    Wait-For {Find-Control '取消' -Name -Optional} 'Histogram dialog did not open'
    Click (Find-Control '取消' -Name)
    Record 'Cancel histogram keeps the unapplied table draft' ((Normalize-Text (Text-Value 'MathInput'))-ceq $draft -and (Read-Document $document).blocks[0].table.rows[2][0]-eq '3') @{}
    Menu '工具' '表格 · 直方图'
    Field '列号' '15.9'
    Click (Find-Control '确定' -Name)
    Wait-For {Find-Control '1' -Optional} 'A fractional column index was not rejected'
    Click (Find-Control '1')
    Record 'Invalid histogram input does not swallow the table draft' ((Normalize-Text (Text-Value 'MathInput'))-ceq $draft) @{}
    $old=Operation-Count 'chart'
    Menu '工具' '表格 · 直方图'
    Field '列号' '1';Field '组距' '1'
    Click (Find-Control '确定' -Name)
    Wait-For {(Operation-Count 'chart')-gt $old} 'The actual histogram request did not complete'
    Wait-For {Find-Control 'Inspect' -Optional} 'Statistics pane did not return'
    Record 'Chart completion keeps the current draft instead of reloading 3' ((Normalize-Text (Text-Value 'MathInput')).TrimEnd()-eq $draft) (Text-Value 'MathInput')
    Save-WindowImage $script:app.MainWindowHandle 'LatestDraftHistogram'
    Click (Find-Control 'Inspect')
    Wait-For {(Find-Control 'MathReport' -Optional) -or (Find-NamedMatch '"histogram"' -Optional)} 'Histogram details did not appear'
    $details=Find-Control 'MathReport' -Optional
    if(!$details){$details=Find-NamedMatch '"histogram"'}
    $chart=[regex]::Match($details.Current.Name,'(?s)\{.*\}').Value|ConvertFrom-Json
    $nine=@($chart.histogram.bins|Where-Object {$_.center-eq 9 -and $_.count-eq 1})
    Record 'The actual histogram contains the sample at 9' ($chart.histogram.sampleCount-eq 3 -and $nine.Count-eq 1) $chart
    Close-Report
    Save-Document $document
    $saved=Read-Document $document
    Record 'Saved histogram retains row 9 and chart configuration' ($saved.blocks[0].table.rows[2][0]-eq '9' -and $saved.blocks[0].table.chart.kind-eq 'histogram') $saved.blocks[0].table
    Close-App
    Open-App ('"'+$document+'"')
    Record 'Reopen preserves the chart table draft that was applied' ((Normalize-Text (Text-Value 'MathInput')).TrimEnd()-eq $draft) (Text-Value 'MathInput')
    Close-App
}
Scenario 'DuplicateSubmitAndSave' {
    Open-App '--new'
    Edit-Value 'MathInput' '2+3'
    Pause-Studio
    Click (Find-Control 'ApplyFormula')
    Click (Find-Control 'ApplyFormula')
    Keys '^s'
    Edit-Value 'MathInput' '2+4'
    Record 'Typing remains possible while Apply and Save await a reply' ((Text-Value 'MathInput')-ceq '2+4') @{}
    [InkInput]::Resume($script:suspended)
    $pendingSave=$false
    try {Wait-For {Find-Control '1001' -Optional} 'The queued Save intent was lost' 10;$pendingSave=$true}catch{}
    Record 'Save intent survives duplicate Apply and newer typing' $pendingSave @{}
    if(!$pendingSave -and $Baseline){Keys '^s'}
    $document="$Destination\RapidSubmit.axiom"
    Save-Dialog $document
    Wait-For {Test-Path $document} 'The delayed Save did not produce a document'
    $saved=Read-Document $document
    Record 'One draft creates exactly one row with the latest 2+4 input' ($saved.blocks.Count-eq 1 -and $saved.blocks[0].source-ceq '2+4' -and (Text-Value 'MathInput')-ceq '2+4') @{
        rows=@($saved.blocks|ForEach-Object {[ordered]@{id=$_.id;source=$_.source}});editor=Text-Value 'MathInput'}
    Wait-For {(Find-Control 'MathReadout').Current.Name-eq '6'} 'Latest input does not evaluate to 6'
    Click (Find-Control 'AddNext')
    Wait-For {(Text-Value 'MathInput')-ceq ''} 'Explicit new row did not open a blank editor'
    Edit-Value 'MathInput' '2+4'
    $old=Operation-Count 'add'
    Click (Find-Control 'ApplyFormula')
    Wait-For {(Operation-Count 'add')-gt $old} 'The explicitly requested equal row was not added'
    Save-Document $document
    $saved=Read-Document $document
    Record 'An intentional new equal-valued row remains a separate row' ($saved.blocks.Count-eq 2 -and $saved.blocks[0].source-ceq '2+4' -and $saved.blocks[1].source-ceq '2+4' -and $saved.blocks[0].id-ne $saved.blocks[1].id) @{
        rows=@($saved.blocks|ForEach-Object {[ordered]@{id=$_.id;source=$_.source}})}
    Close-App
}
function Selection-Fixture([string]$Path,[bool]$Plot) {
    $seed=Get-Content "$Folder\Examples\Exact.axiom" -Raw -Encoding UTF8|ConvertFrom-Json
    $seed.id=[guid]::NewGuid().ToString();$seed.revision=[guid]::NewGuid().ToString();$seed.title='Explicit selection export'
    $blocks=@()
    foreach($index in 0,1) {
        $name=if($index-eq 0){'A'}else{'B'}
        $kind=if($Plot){'plot2D'}else{'table'}
        $source=if($Plot){if($index-eq 0){'y=x'}else{'y=3'}}else{if($index-eq 0){"alpha_a`talpha_b`n11`t12`n13`t14"}else{"beta_a`tbeta_b`n91`t92`n93`t94"}}
        $block=[ordered]@{id=[guid]::NewGuid().ToString();kind=$kind;source=$source;title="$kind $name";enabled=$true;
            style=[ordered]@{color=if($index-eq 0){'#0072C5'}else{'#DC532F'};lineWidth=2;opacity=1}}
        if(!$Plot){$block.table=if($index-eq 0){@{columns=@('alpha_a','alpha_b');rows=@(@('11','12'),@('13','14'))}}else{@{columns=@('beta_a','beta_b');rows=@(@('91','92'),@('93','94'))}}}
        $blocks+=@($block)
    }
    $seed.blocks=$blocks
    $seed|ConvertTo-Json -Depth 16|Set-Content $Path -Encoding UTF8
}
function Style-Other([string]$Title,[string]$ExpectedEditor) {
    $row=Find-NamedMatch ('^'+[regex]::Escape($Title)+'(?:\s|$)')
    Click $row -Right
    Wait-For {Find-Control '颜色和线宽…' -Name -Optional} 'The other row context menu did not appear'
    Click (Find-Control '颜色和线宽…' -Name)
    Field '线宽' '3'
    $old=Operation-Count 'style'
    Click (Find-Control '确定' -Name)
    Wait-For {(Operation-Count 'style')-gt $old} 'The other row style change was not acknowledged'
    Record 'Styling B preserves the explicitly selected A editor' ((Normalize-Text (Text-Value 'MathInput')).TrimEnd()-ceq $ExpectedEditor) (Text-Value 'MathInput')
}
function Export-Selected([string]$Extension,[string]$Path) {
    Submenu '文件' '导出' ('.'+$Extension)
    Save-Dialog $Path
    Wait-For {Test-Path $Path} "Selected export did not complete: $Extension"
}
Scenario 'ExplicitTableExportSelection' {
    $document="$Destination\TwoTables.axiom"
    Selection-Fixture $document $false
    Open-App ('"'+$document+'"')
    Style-Other 'table B' "alpha_a`talpha_b`n11`t12`n13`t14"
    foreach($extension in 'csv','tsv') {
        $path="$Destination\SelectedA.$extension"
        Export-Selected $extension $path
        $separator=if($extension-eq 'csv'){','}else{"`t"}
        $expected="alpha_a${separator}alpha_b`n11${separator}12`n13${separator}14"
        $actual=(Normalize-Text (Get-Content $path -Raw -Encoding UTF8)).TrimEnd()
        Record ("$extension exports A after B style changed engine selection") ($actual-ceq $expected) @{path=$path;content=$actual}
    }
    Save-Document $document
    $saved=Read-Document $document
    Record 'Only B received the requested line width' ($saved.blocks[0].style.lineWidth-eq 2 -and $saved.blocks[1].style.lineWidth-eq 3) @{}
    Close-App
}
Scenario 'ExplicitGraphExportSelection' {
    $document="$Destination\TwoGraphs.axiom"
    Selection-Fixture $document $true
    Open-App ('"'+$document+'"')
    Style-Other 'plot2D B' 'y=x'
    $path="$Destination\SelectedGraphA.svg"
    Export-Selected 'svg' $path
    [xml]$svg=Get-Content $path -Raw -Encoding UTF8
    $lines=@($svg.SelectNodes("//*[local-name()='polyline']")|Where-Object {$_.GetAttribute('stroke')-ieq '#0072C5'})
    $ys=@()
    foreach($line in $lines) {foreach($point in $line.GetAttribute('points').Split(' ')) {
        if($point){$ys+=[double]::Parse($point.Split(',')[1],[Globalization.CultureInfo]::InvariantCulture)}
    }}
    $extent=if($ys.Count){($ys|Measure-Object -Maximum).Maximum-($ys|Measure-Object -Minimum).Minimum}else{0}
    Record 'SVG contains the selected A diagonal geometry after styling B' ($lines.Count-gt 0 -and $ys.Count-gt 20 -and $extent-gt 100) @{path=$path;polylines=$lines.Count;points=$ys.Count;verticalExtent=$extent}
    Save-Document $document
    Close-App
}
Scenario 'DelayedSelectionEdit' {
    $document="$Destination\DelayedSelection.axiom"
    Selection-Fixture $document $true
    Open-App ('"'+$document+'"')
    $revision=(Read-Document $document).revision
    Pause-Studio
    Click (Find-NamedMatch '^plot2D B(?:\s|$)')
    # Baseline mode records the wrong editor but continues, so the evidence
    # includes the actual saved wrong-object write, not only a display mismatch.
    Record 'Selecting B binds its editor before the delayed select reply' ((Text-Value 'MathInput')-ceq 'y=3') (Text-Value 'MathInput')
    Edit-Value 'MathInput' 'y=7'
    $updates=Operation-Count 'update'
    Click (Find-Control 'ApplyFormula')
    Keys '^s'
    [InkInput]::Resume($script:suspended)
    Wait-For {(Operation-Count 'update')-gt $updates} 'The delayed edit was never acknowledged'
    $saved=$false
    try {Wait-For {(Read-Document $document).revision-ne $revision} 'Queued Save did not finish' 5;$saved=$true}catch{}
    if(!$saved -and $Baseline){Keys '^s';Wait-For {(Read-Document $document).revision-ne $revision} 'Cannot inspect the baseline wrong-object write'}
    $data=Read-Document $document
    Record 'Typing before the B selection reply edits only saved B' ($data.blocks[0].source-ceq 'y=x' -and $data.blocks[1].source-ceq 'y=7' -and $data.blocks.Count-eq 2) @{
        rows=@($data.blocks|ForEach-Object {[ordered]@{id=$_.id;title=$_.title;source=$_.source}});editor=Text-Value 'MathInput'}
    Record 'The late selection reply cannot overwrite the newer editor text' ((Text-Value 'MathInput')-ceq 'y=7') (Text-Value 'MathInput')
    Close-App
}
Scenario 'RapidSelectionOrder' {
    $document="$Destination\RapidSelection.axiom"
    Selection-Fixture $document $true
    Open-App ('"'+$document+'"')
    Click (Find-NamedMatch '^plot2D B(?:\s|$)')
    Wait-For {(Text-Value 'MathInput')-ceq 'y=3' -and (Operation-Count 'select')-ge 1} 'Initial B selection did not finish'
    Pause-Studio
    $selections=Operation-Count 'select'
    Click (Find-NamedMatch '^plot2D A(?:\s|$)')
    Click (Find-NamedMatch '^plot2D B(?:\s|$)')
    [InkInput]::Resume($script:suspended)
    $settled=$false
    try {Wait-For {(Operation-Count 'select')-ge ($selections+2) -and (Text-Value 'MathInput')-ceq 'y=3'} 'Latest B selection did not survive the pending A reply' 5;$settled=$true}catch{}
    Record 'Fast A then B selection remains B after both delayed replies' $settled @{
        editor=Text-Value 'MathInput';acknowledgedSelections=(Operation-Count 'select')-$selections}
    Close-App
}
Scenario 'UntouchedPrecisionDialogs' {
    $document="$Destination\UntouchedPrecision.axiom"
    # These numbers must reach the engine as raw JSON. Do not construct this
    # fixture through ConvertTo-Json: Windows PowerShell's serializer can itself
    # shorten a double and hide the loss that this UI regression must detect.
    $fixture=@'
{
  "schemaVersion":1,
  "id":"460EE658-789D-4D94-BF75-CE532B57383D",
  "revision":"93B3A3B2-D77D-4B03-9D2D-2B0B90E018B1",
  "title":"Dialog precision regression",
  "mode":"learning",
  "variables":{},
  "settings":{"angleMode":"radians","precision":15,"showGrid":true,
    "xMin":1.0000000000000002,"xMax":10,"yMin":1.0000000000000004,"yMax":10,"zMin":-10,"zMax":10},
  "blocks":[{"id":"743C1CB7-7493-4B41-9D52-1523B3765112","kind":"plot2D","title":"Precision row",
    "source":"y=x","enabled":true,
    "style":{"color":"#0072C5","lineWidth":1.0000000000000002,"opacity":0.9999999999999998}}]
}
'@
    [IO.File]::WriteAllText($document,$fixture,[Text.UTF8Encoding]::new($false))
    $before=Read-Document $document
    $expected=[ordered]@{xMin='3FF0000000000001';yMin='3FF0000000000002';lineWidth='3FF0000000000001';opacity='3FEFFFFFFFFFFFFE'}
    if((Binary64-Hex $before.settings.xMin)-cne $expected.xMin -or
       (Binary64-Hex $before.settings.yMin)-cne $expected.yMin -or
       (Binary64-Hex $before.blocks[0].style.lineWidth)-cne $expected.lineWidth -or
       (Binary64-Hex $before.blocks[0].style.opacity)-cne $expected.opacity) {
        throw 'The raw fixture did not preserve its intended binary64 values before UI interaction'
    }
    Open-App ('"'+$document+'"')
    Menu '视图' '坐标范围…'
    Wait-For {Find-NamedMatch '^x 最小值$' -Edit -Optional} 'Coordinate range dialog did not open'
    $shownX=(Find-NamedMatch '^x 最小值$' -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
    $shownY=(Find-NamedMatch '^y 最小值$' -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
    $settings=Operation-Count 'settings'
    # Deliberately do not set either textbox, including setting its old value.
    Click (Find-Control '确定' -Name)
    Wait-For {(Operation-Count 'settings')-gt $settings} 'Unchanged coordinate confirmation did not complete'
    Save-Document $document
    $saved=Read-Document $document
    $xBits=Binary64-Hex $saved.settings.xMin;$yBits=Binary64-Hex $saved.settings.yMin
    Record 'Unchanged coordinate dialog preserves both distinct binary64 minima' ($xBits-ceq $expected.xMin -and $yBits-ceq $expected.yMin -and $xBits-cne $yBits) @{
        displayedX=$shownX;displayedY=$shownY;xMinBits=$xBits;yMinBits=$yBits;expected=$expected;path=$document}
    $row=Find-NamedMatch '^Precision row(?:\s|$)'
    Click $row -Right
    Wait-For {Find-Control '颜色和线宽…' -Name -Optional} 'Precision row style menu did not open'
    Click (Find-Control '颜色和线宽…' -Name)
    Wait-For {Find-NamedMatch '^线宽$' -Edit -Optional} 'The existing style dialog did not open'
    $shownWidth=(Find-NamedMatch '^线宽$' -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
    $shownOpacity=(Find-NamedMatch '^不透明度' -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
    $styles=Operation-Count 'style'
    Click (Find-Control '确定' -Name)
    Wait-For {(Operation-Count 'style')-gt $styles} 'Unchanged style confirmation did not complete'
    Save-Document $document
    $saved=Read-Document $document
    $widthBits=Binary64-Hex $saved.blocks[0].style.lineWidth;$opacityBits=Binary64-Hex $saved.blocks[0].style.opacity
    Record 'Unchanged style dialog preserves line width and opacity binary64 values' ($widthBits-ceq $expected.lineWidth -and $opacityBits-ceq $expected.opacity) @{
        displayedWidth=$shownWidth;displayedOpacity=$shownOpacity;lineWidthBits=$widthBits;opacityBits=$opacityBits;expected=$expected;path=$document}
    Close-App
}
if($Baseline) {
    $report.notApplicable+=@([ordered]@{scenario='CancelAndRestart';reason='Build 85 has no cancel/restart commands. This scenario was not executed and is not counted as passing.'})
} else {
    Scenario 'CancelAndRestart' {
        Open-App '--new'
        Edit-Value 'MathInput' '2+3'
        Click (Find-Control 'ApplyFormula')
        Wait-For {(Find-Control 'MathReadout').Current.Name-eq '5'} 'Initial confirmed row did not evaluate to 5'
        $original="$Destination\BeforeHang.axiom"
        Save-Document $original -New
        $originalHash=(Get-FileHash $original).Hash
        $originalID=(Read-Document $original).id
        Edit-Value 'MathInput' '8+7'
        Pause-Studio
        Click (Find-Control 'ApplyFormula')
        $timer=[Diagnostics.Stopwatch]::StartNew()
        Menu '文件' '取消当前计算并保留草稿'
        Wait-For {@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($script:app.Id)"|Where-Object {$_.Name-ieq 'axiom.exe'}).Count-eq 0} 'Cancel did not stop the unresponsive studio process' 8
        $timer.Stop()
        [InkInput]::Resume($script:suspended)
        Record 'Cancel returns while the real engine is suspended and retains typing' ($timer.ElapsedMilliseconds-lt 8000 -and (Text-Value 'MathInput')-ceq '8+7') @{milliseconds=$timer.ElapsedMilliseconds}
        $recovery=Join-Path $env:LOCALAPPDATA 'Axiom\Recovery'
        $copies=@()
        foreach($file in Get-ChildItem $recovery -Filter '*.axiom') {
            $data=Read-Document $file.FullName
            if($data.id-eq $originalID -and @($data.blocks|Where-Object {$_.kind-eq 'note' -and $_.source-ceq '8+7'}).Count-eq 1){$copies+=@($file)}
        }
        $retained=if($copies.Count){Read-Document $copies[-1].FullName}else{$null}
        Record 'Cancel writes a readable recovery copy without waiting behind the hung request' ($copies.Count-gt 0 -and @($retained.blocks|Where-Object {$_.kind-eq 'expression' -and $_.source-ceq '2+3'}).Count-eq 1) @{
            files=@($copies|ForEach-Object {$_.FullName});document=$retained}
        $restores=Operation-Count 'restore'
        Menu '文件' '重启计算进程并恢复草稿'
        Wait-For {(Operation-Count 'restore')-gt $restores} 'Restart did not restore the last confirmed document'
        Record 'Restart keeps the draft and does not replay the unconfirmed write' ((Text-Value 'MathInput')-ceq '8+7' -and (Find-Control 'MathReadout').Current.Name-eq '5') @{
            editor=Text-Value 'MathInput';readout=(Find-Control 'MathReadout').Current.Name}
        Edit-Value 'MathInput' '8+8'
        $saved="$Destination\AfterRestart.axiom"
        Save-Document $saved -New
        $document=Read-Document $saved
        Record 'Typing and saving after restart updates one row with the new input' ($document.blocks.Count-eq 1 -and $document.blocks[0].source-ceq '8+8' -and (Text-Value 'MathInput')-ceq '8+8' -and (Find-Control 'MathReadout').Current.Name-eq '16') $document
        Record 'Recovery and restart leave the previously saved document unchanged' ((Get-FileHash $original).Hash-eq $originalHash) @{path=$original;sha256=$originalHash}
        Close-App
    }
}
$report.passed=$report.issues.Count-eq 0 -and @($report.checks|Where-Object {!$_.passed}).Count-eq 0
$report|ConvertTo-Json -Depth 16|Set-Content "$Destination\draft-ui.json" -Encoding UTF8
if(!$Baseline -and !$report.passed){throw 'Draft UI reliability regression failed; see draft-ui.json and live screenshots.'}
