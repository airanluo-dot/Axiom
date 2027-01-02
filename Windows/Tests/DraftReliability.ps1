# Real WinUI edit/confirm/cancel sequences against the packaged studio process.
param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$Destination,[switch]$Baseline)
$ResultFile='draft-ui.json'
. "$PSScriptRoot\DesktopUITest.ps1"
function Read-Document([string]$Path) {Get-Content $Path -Raw -Encoding UTF8|ConvertFrom-Json}
function Save-Document([string]$Path,[switch]$New) {
    $revision=if(Test-Path $Path){(Read-Document $Path).revision}else{''}
    $saves=Operation-Count 'save';$saveErrors=Operation-Count 'save' -Errors
    Click (Find-Control 'SaveFile')
    if($New){Save-Dialog $Path}
    Wait-SaveReceipt $saves $saveErrors
    if(!(Test-Path $Path) -or (Read-Document $Path).revision-eq $revision){throw "Successful Save did not update the requested document: $Path"}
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
function Find-NativePrompt([string]$Text) {
    $condition=[System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$script:app.Id),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ClassNameProperty,'#32770'))
    foreach($window in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)) {
        if(!$window.Current.IsOffscreen -and $window.Current.IsEnabled -and (Find-Control $Text -Name -Within $window -Optional)){return $window}
    }
}
function Wait-SaveOnClose {
    $choice=@{prompt=$null;exited=$false;exitCode=$null}
    Wait-For {
        $script:app.Refresh()
        if($script:app.HasExited){$choice.exited=$true;$choice.exitCode=$script:app.ExitCode;return $true}
        $choice.prompt=Find-NativePrompt '要保存对文档的更改吗？'
        [bool]$choice.prompt
    } 'Close produced neither the document-save prompt nor a process exit' 12
    $choice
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
Scenario 'TableDraftColumnNames' {
    $document="$Destination\ReorderedColumns.axiom"
    Selection-Fixture $document $false
    $original=Read-Document $document
    Open-App ('"'+$document+'"')
    $draft="renamed_b`trenamed_a`n12`t11`n14`t13"
    Edit-Value 'MathInput' $draft
    $updates=Operation-Count 'update'
    Summary-Dialog
    $label=(Find-NamedMatch '^列号' -Edit).Current.Name
    Record 'Statistics form names and numbers follow the unapplied reordered column draft' ($label-match '^列号\s+1 renamed_b\s+2 renamed_a\s*$') @{
        label=$label;draft=$draft;committedColumns=$original.blocks[0].table.columns}
    Click (Find-Control '取消' -Name)
    Record 'Inspecting and cancelling draft column names does not submit the draft' ((Operation-Count 'update')-eq $updates -and
        (Normalize-Text (Text-Value 'MathInput'))-ceq $draft) @{updateRequests=(Operation-Count 'update')-$updates;editor=Text-Value 'MathInput'}
    Summary-Dialog
    Click (Find-Control '确定' -Name)
    $summary=Summary-Text
    Record 'Column one statistics uses the renamed reordered values 12 and 14' ($summary-match '(?m)^均值\s+13\s*$' -and $summary-match '(?m)^总和\s+26\s*$') $summary
    Save-WindowImage $script:app.MainWindowHandle 'ReorderedColumnMean'
    Close-Report
    Save-Document $document
    $saved=Read-Document $document
    Record 'Saving preserves the reordered names and values without changing table B' ($saved.blocks[0].table.columns[0]-ceq 'renamed_b' -and
        $saved.blocks[0].table.columns[1]-ceq 'renamed_a' -and $saved.blocks[0].table.rows[0][0]-eq '12' -and
        $saved.blocks[0].table.rows[0][1]-eq '11' -and $saved.blocks[0].table.rows[1][0]-eq '14' -and
        $saved.blocks[0].table.rows[1][1]-eq '13' -and $saved.blocks[1].id-eq $original.blocks[1].id -and
        $saved.blocks[1].table.rows[0][0]-eq '91' -and $saved.blocks[1].table.rows[1][0]-eq '93') @{
        columns=$saved.blocks[0].table.columns;rows=$saved.blocks[0].table.rows;otherTable=$saved.blocks[1].table}
    Close-App
}
Scenario 'PendingApplySelectionAndStatistics' {
    $document="$Destination\PendingTableSelection.axiom"
    Selection-Fixture $document $false
    $original=Read-Document $document
    Open-App ('"'+$document+'"')
    $draft="alpha_a`talpha_b`n1`t101`n2`t102`n9`t109"
    Edit-Value 'MathInput' $draft
    Pause-Studio
    $updates=Operation-Count 'update';$selections=Operation-Count 'select';$tools=Operation-Count 'tool'
    Click (Find-Control 'ApplyFormula')
    Click (Find-NamedMatch '^table B(?:\s|$)')
    $discardPrompt=Find-NativePrompt '放弃尚未应用的输入？'
    if($discardPrompt) {
        # Build 85 does not coordinate an in-flight Apply with selection. Follow
        # its visible prompt explicitly; never bypass it through private state.
        Trace-UI 'confirm selection after dispatched apply' @{prompt='Discard unapplied input';baseline=[bool]$Baseline}
        Click (Find-Control '6' -Within $discardPrompt)
    }
    Submenu '工具' '统计与概率' '描述统计…'
    $earlyForm=Find-NamedMatch '^列号' -Edit -Optional
    $earlyLabel=if($earlyForm){$earlyForm.Current.Name}else{''}
    if($earlyForm){Field '列号' '1';Click (Find-Control '确定' -Name)}
    [InkInput]::Resume($script:suspended)
    Wait-For {(Operation-Count 'update')-gt $updates -and (Operation-Count 'select')-gt $selections} 'The delayed Apply and requested B selection did not complete'
    $outcome=@{kind='';text='';lateForm=''}
    $cancellation=@{dialog=$null}
    Wait-For {
        $result=Find-Control 'MathReport' -Optional
        if(!$result){$result=Find-NamedMatch '(?m)^样本量' -Optional}
        if($result){$outcome.kind='result';$outcome.text=$result.Current.Name;return $true}
        $form=Find-NamedMatch '^列号' -Edit -Optional
        if($form){$outcome.kind='form';$outcome.lateForm=$form.Current.Name;return $true}
        $notice=Find-NativePrompt '表格草稿或选择已改变，请重新打开工具。'
        if($notice){$cancellation.dialog=$notice;$outcome.kind='cancelled';$outcome.text='表格草稿或选择已改变，请重新打开工具。';return $true}
        $false
    } 'The queued statistics intent produced neither a report, a form nor an explicit cancellation'
    if($outcome.kind-eq 'form') {
        Field '列号' '1';Click (Find-Control '确定' -Name)
        $outcome.kind='result';$outcome.text=Summary-Text
    }
    $rightTable=$outcome.kind-eq 'result' -and $outcome.text-match '(?m)^均值\s+4\s*$' -and $outcome.text-match '(?m)^总和\s+12\s*$'
    $cancelled=$outcome.kind-eq 'cancelled' -and (Operation-Count 'tool')-eq $tools
    Record 'Statistics requested from pending A uses A or explicitly cancels after queued selection B' ($rightTable -or $cancelled) @{
        outcome=$outcome;earlyForm=$earlyLabel;toolRequests=(Operation-Count 'tool')-$tools;expectedAMean=4;wrongBMean=92}
    Save-WindowImage $script:app.MainWindowHandle 'PendingTableToolOutcome'
    if($outcome.kind-eq 'result'){Close-Report}
    if($outcome.kind-eq 'cancelled'){Click (Find-Control '1' -Within $cancellation.dialog)}
    Wait-For {(Normalize-Text (Text-Value 'MathInput')).TrimEnd()-ceq "beta_a`tbeta_b`n91`t92`n93`t94"} 'The queued B selection was not preserved after the tool outcome'
    Save-Document $document
    $saved=Read-Document $document
    Record 'Pending table operations save A once and preserve B values and identity' ($saved.blocks.Count-eq 2 -and
        $saved.blocks[0].id-eq $original.blocks[0].id -and $saved.blocks[0].table.rows.Count-eq 3 -and
        $saved.blocks[0].table.rows[0][0]-eq '1' -and $saved.blocks[0].table.rows[1][0]-eq '2' -and $saved.blocks[0].table.rows[2][0]-eq '9' -and
        $saved.blocks[1].id-eq $original.blocks[1].id -and $saved.blocks[1].table.rows.Count-eq 2 -and
        $saved.blocks[1].table.rows[0][0]-eq '91' -and $saved.blocks[1].table.rows[1][0]-eq '93') @{
        tableA=$saved.blocks[0].table;tableB=$saved.blocks[1].table;editor=Text-Value 'MathInput'}
    Close-App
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
    $saves=Operation-Count 'save';$saveErrors=Operation-Count 'save' -Errors
    Keys '^s'
    [InkInput]::Resume($script:suspended)
    Wait-For {(Operation-Count 'update')-gt $updates} 'The delayed edit was never acknowledged'
    $saved=$false
    try {Wait-SaveReceipt $saves $saveErrors 5;$saved=$true}
    catch {if((Operation-Count 'save' -Errors)-gt $saveErrors -or !$Baseline){throw}}
    if(!$saved -and $Baseline){Keys '^s';Wait-SaveReceipt $saves $saveErrors}
    $data=Read-Document $document
    if($data.revision-eq $revision){throw 'A successful save receipt did not change the actual saved document revision'}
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
Scenario 'CloseSaveThenSettings' {
    $document="$Destination\CloseSaveSettings.axiom"
    Copy-Item -LiteralPath "$Folder\Examples\Exact.axiom" -Destination $document
    $original=Read-Document $document
    $recoveryFolder=Join-Path $env:LOCALAPPDATA 'Axiom\Recovery'
    $olderCopies=@()
    if(Test-Path $recoveryFolder){$olderCopies=@(Get-ChildItem $recoveryFolder -File -Filter '*.axiom'|ForEach-Object {$_.FullName})}
    Open-App ('"'+$document+'"')
    Edit-Value 'MathInput' '8+7'
    $updates=Operation-Count 'update'
    Click (Find-Control 'ApplyFormula')
    Wait-For {(Operation-Count 'update')-gt $updates -and (Find-Control 'MathReadout').Current.Name-eq '15'} 'The edit was not applied before the close/save race'
    $copy=@{path=''}
    Wait-For {
        if(!(Test-Path $recoveryFolder)){return $false}
        foreach($file in Get-ChildItem $recoveryFolder -File -Filter '*.axiom') {
            if($file.FullName-in $olderCopies){continue}
            $data=Read-Document $file.FullName
            if($data.id-eq $original.id -and $data.blocks[0].source-ceq '8+7'){$copy.path=$file.FullName;return $true}
        }
        $false
    } 'The applied edit did not produce a recovery file before the close/save race' 20
    Wait-For {Select-String $env:AXIOM_DESKTOP_LOG -Pattern " $($script:app.Id) Recovery checkpoint created" -Quiet} 'The recovery callback did not finish before pausing the engine'
    # No request is outstanding when the engine is paused: the first close
    # therefore opens the ordinary document-save prompt, not fault recovery.
    Pause-Studio
    $saves=Operation-Count 'save';$settings=Operation-Count 'settings'
    if(!$script:app.CloseMainWindow()){throw 'The close/save test could not send the window close request'}
    $choice=Wait-SaveOnClose
    if(!$choice.prompt){throw 'The dirty document did not offer Save before the controlled delayed response'}
    Click (Find-Control '6' -Within $choice.prompt)
    Wait-For {!(Find-NativePrompt '要保存对文档的更改吗？')} 'The Save choice did not return control to the window'
    Menu '视图' '坐标范围…'
    Field 'x 最小值' '-8'
    Click (Find-Control '确定' -Name)
    Record 'A setting can be submitted while close-save awaits a reply without changing Source' ((Text-Value 'MathInput')-ceq '8+7') @{
        requestedXMin=-8;editor=Text-Value 'MathInput';recovery=$copy.path}
    [InkInput]::Resume($script:suspended)
    Wait-For {
        $script:app.Refresh()
        $script:app.HasExited -or ((Operation-Count 'save')-gt $saves -and (Operation-Count 'settings')-gt $settings)
    } 'The delayed save/settings sequence did not complete or produce an observable exit'
    # Engine logs precede their dispatcher callbacks. Let those already queued
    # UI callbacks run before checking whether the obsolete close was accepted.
    Start-Sleep -Milliseconds 700
    $script:app.Refresh()
    $savedFirst=Read-Document $document
    Record 'The old close-save reply cannot close the window over a newer setting' (!$script:app.HasExited) @{
        exited=$script:app.HasExited;saveReplies=(Operation-Count 'save')-$saves;settingReplies=(Operation-Count 'settings')-$settings;
        savedXMin=$savedFirst.settings.xMin;requestedXMin=-8;path=$document;remaining=if($script:app.HasExited){'The newer setting was not saved again because the real process exited'}else{'Window remains open'}}
    if($script:app.HasExited){return}
    $retained=$null
    if(Test-Path $copy.path){$retained=Read-Document $copy.path}
    Record 'The save reply preserves the existing recovery path for the newer unsaved setting' ($null-ne $retained -and
        $retained.id-eq $original.id -and $retained.blocks[0].source-ceq '8+7') @{path=$copy.path;exists=(Test-Path $copy.path)}
    Menu '视图' '坐标范围…'
    Wait-For {Find-NamedMatch '^x 最小值$' -Edit -Optional} 'The still-open window could not show its changed coordinate range'
    $shown=(Find-NamedMatch '^x 最小值$' -Edit).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
    Record 'The newer coordinate setting remains active after the delayed save response' ($shown-ceq '-8') @{displayedXMin=$shown}
    Click (Find-Control '取消' -Name)
    if(!$script:app.CloseMainWindow()){throw 'The final close request could not be sent after preserving the newer setting'}
    $choice=Wait-SaveOnClose
    if(!$choice.prompt){throw 'The newer setting did not retain its own unsaved-document prompt'}
    Click (Find-Control '6' -Within $choice.prompt)
    Wait-For {$script:app.Refresh();$script:app.HasExited} 'The second, current save did not finish closing the window'
    $saved=Read-Document $document
    Record 'A second confirmed close-save persists both the expression and newer setting' ($script:app.ExitCode-eq 0 -and
        $saved.id-eq $original.id -and $saved.blocks[0].source-ceq '8+7' -and $saved.settings.xMin-eq -8) @{
        path=$document;sha256=(Get-FileHash $document).Hash;source=$saved.blocks[0].source;xMin=$saved.settings.xMin;exitCode=$script:app.ExitCode}
}
Scenario 'ReopenOwnRecoveryAndSave' {
    $formal="$Destination\BeforeRecovery.axiom"
    Copy-Item -LiteralPath "$Folder\Examples\Exact.axiom" -Destination $formal
    $original=Read-Document $formal
    $formalHash=(Get-FileHash $formal).Hash
    $recoveryFolder=Join-Path $env:LOCALAPPDATA 'Axiom\Recovery'
    $olderCopies=@()
    if(Test-Path $recoveryFolder){$olderCopies=@(Get-ChildItem $recoveryFolder -File -Filter '*.axiom'|ForEach-Object {$_.FullName})}
    Open-App ('"'+$formal+'"')
    Edit-Value 'MathInput' '8+7'
    $updates=Operation-Count 'update'
    Click (Find-Control 'ApplyFormula')
    Wait-For {(Operation-Count 'update')-gt $updates -and (Find-Control 'MathReadout').Current.Name-eq '15'} 'The unsaved applied expression did not reach the window'
    $copy=@{path='';sha256='';stable=0}
    Wait-For {
        if(!(Test-Path $recoveryFolder)){return $false}
        $candidateCopies=@()
        foreach($file in Get-ChildItem $recoveryFolder -File -Filter '*.axiom') {
            if($file.FullName-in $olderCopies){continue}
            $data=Read-Document $file.FullName
            if($data.id-eq $original.id -and $data.blocks[0].id-eq $original.blocks[0].id -and $data.blocks[0].source-ceq '8+7'){$candidateCopies+=@($file.FullName)}
        }
        if($candidateCopies.Count-gt 1){throw 'More than one new recovery file matches this window; the test cannot identify its own copy safely'}
        if($candidateCopies.Count-ne 1){return $false}
        $digest=(Get-FileHash $candidateCopies[0]).Hash
        if($copy.path-ceq $candidateCopies[0] -and $copy.sha256-ceq $digest){$copy.stable++}else{$copy.stable=0}
        $copy.path=$candidateCopies[0];$copy.sha256=$digest
        $copy.stable-ge 2
    } 'The applied, unsaved edit did not create a stable recovery copy for this window' 20
    Record 'Applied but unsaved edit creates a readable recovery copy without changing the formal document' ((Get-FileHash $formal).Hash-ceq $formalHash) @{
        formal=$formal;formalSHA256=$formalHash;recovery=$copy.path;recoverySHA256=$copy.sha256}

    $readies=@(Select-String $env:AXIOM_DESKTOP_LOG -Pattern " $($script:app.Id) Workspace ready").Count
    Menu '文件' '打开自动恢复副本…'
    Open-Dialog $copy.path '打开自动恢复副本'
    Wait-For {Find-NativePrompt '当前文档有未保存的更改，继续将放弃这些更改。'} 'Opening the recovery copy did not ask to switch the unsaved document'
    $switchPrompt=Find-NativePrompt '当前文档有未保存的更改，继续将放弃这些更改。'
    Click (Find-Control '1' -Within $switchPrompt)
    Wait-For {
        @(Select-String $env:AXIOM_DESKTOP_LOG -Pattern " $($script:app.Id) Workspace ready").Count-gt $readies -and
        (Text-Value 'MathInput')-ceq '8+7' -and (Find-Control 'MathReadout').Current.Name-eq '15'
    } 'The selected recovery copy did not finish opening in the real window'
    # A recovered dirty document will checkpoint again after 1900 ms. Check
    # beyond that interval so reusing and rewriting its input file cannot pass.
    Start-Sleep -Milliseconds 2300
    $retained=(Test-Path $copy.path) -and (Get-FileHash $copy.path).Hash-ceq $copy.sha256
    Record 'Opening this window recovery copy preserves its exact bytes through the next checkpoint' $retained @{
        path=$copy.path;expectedSHA256=$copy.sha256;exists=(Test-Path $copy.path)}
    Save-WindowImage $script:app.MainWindowHandle 'OwnRecoveryReopened'
    if(!$script:app.CloseMainWindow()){throw 'The test could not send the real window close request'}
    $choice=Wait-SaveOnClose
    $hasSaveChoice=$choice.prompt -and (Find-Control '6' -Within $choice.prompt -Optional) -and
        (Find-Control '7' -Within $choice.prompt -Optional) -and (Find-Control '2' -Within $choice.prompt -Optional)
    if($choice.prompt -and !$hasSaveChoice){throw 'Save prompt text appeared, but the driver could not identify all three native choice buttons'}
    Record 'Closing a recovered unsaved document offers Save, Discard and Cancel' ([bool]$hasSaveChoice) @{
        exited=$choice.exited;exitCode=$choice.exitCode;recovery=$copy.path;remaining=if($choice.exited){'Cancel and Save As were not executed because the real process exited'}else{'Save prompt observed'}}
    if($choice.exited){return}
    Click (Find-Control '2' -Within $choice.prompt)
    Wait-For {!(Find-NativePrompt '要保存对文档的更改吗？')} 'Cancel did not dismiss the close prompt'
    $script:app.Refresh()
    Record 'Cancel keeps the recovered edit and the original recovery bytes available' (!$script:app.HasExited -and
        (Text-Value 'MathInput')-ceq '8+7' -and (Find-Control 'MathReadout').Current.Name-eq '15' -and
        (Test-Path $copy.path) -and (Get-FileHash $copy.path).Hash-ceq $copy.sha256) @{
        recovery=$copy.path;sha256=$copy.sha256;editor=Text-Value 'MathInput'}
    if(!$script:app.CloseMainWindow()){throw 'The second real close request could not be sent'}
    $choice=Wait-SaveOnClose
    if(!$choice.prompt){throw 'The second close lost the recovered-document save choice'}
    Click (Find-Control '6' -Within $choice.prompt)
    $savedPath="$Destination\RecoveredSavedAs.axiom"
    Save-Dialog $savedPath
    Wait-For {$script:app.Refresh();(Test-Path $savedPath) -and $script:app.HasExited} 'Save on close did not write the requested new document and exit'
    $saved=Read-Document $savedPath
    Record 'Saving the recovered document on close writes the new path with the edited row and original identities' ($script:app.ExitCode-eq 0 -and
        $saved.id-eq $original.id -and $saved.blocks.Count-eq $original.blocks.Count -and
        $saved.blocks[0].id-eq $original.blocks[0].id -and $saved.blocks[0].source-ceq '8+7') @{
        path=$savedPath;sha256=(Get-FileHash $savedPath).Hash;id=$saved.id;source=$saved.blocks[0].source;exitCode=$script:app.ExitCode}
    Record 'Recovery, Cancel and Save As leave the original formal document byte-identical' ((Get-FileHash $formal).Hash-ceq $formalHash) @{
        path=$formal;sha256=$formalHash}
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
