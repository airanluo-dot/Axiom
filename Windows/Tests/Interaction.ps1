# Windows UI Automation, run only against the disposable test account and
# editable examples. No app-private test commands or expected-result injection.
param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$Destination,
      [string]$ReviewedDocument='')
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Use a disposable hosted Windows desktop.'
}
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
$env:AXIOM_DESKTOP_LOG = "$Destination\window.log"
. "$PSScriptRoot\WindowCapture.ps1"
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$log = [ordered]@{ system=(Get-CimInstance Win32_OperatingSystem).Caption; architecture=$env:PROCESSOR_ARCHITECTURE; events=@(); issues=@(); passed=$false }
function Record-Result([string]$Name,$Value) {
    $log.events+=@([ordered]@{action=$Name;result=$Value})
    $log | ConvertTo-Json -Depth 12 | Set-Content "$Destination\UI.json" -Encoding UTF8
}
function Wait-Until([scriptblock]$Check,[string]$Message,[int]$Seconds=30) {
    $stop = (Get-Date).AddSeconds($Seconds)
    do {
        if (& $Check) {return}
        Start-Sleep -Milliseconds 175
    } while ((Get-Date) -lt $stop)
    throw $Message
}
function Find-Element([string]$Id) {
    $condition=[System.Windows.Automation.PropertyCondition]::new(
        [System.Windows.Automation.AutomationElement]::AutomationIdProperty,$Id)
    $element=$script:rootElement.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
    if (!$element) { throw "Control not found: $Id" }
    return $element
}
function Invoke-ItemById([string]$Id) {
    $element=Find-Element $Id
    if (!$element.Current.IsEnabled) { throw "Disabled control: $Id" }
    $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Record-Result ('invoke '+$Id) $element.Current.Name
}
function Read-TextValue([string]$Id) {
    $element=Find-Element $Id
    return $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
}
function Edit-TextValue([string]$Id,[string]$Text) {
    $element=Find-Element $Id
    $element.SetFocus()
    $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Text)
    Wait-Until { (Read-TextValue $Id) -eq $Text } 'Editor rejected input'
    Record-Result ('editor '+$Id) (Read-TextValue $Id)
    Start-Sleep -Milliseconds 350
}
function Open-Window([string]$Arguments) {
    $script:app=Start-AxiomWindow "$Folder\Axiom.exe" $Arguments
    Wait-Until {
        $script:app.Refresh()
        if ($script:app.HasExited) {throw "Early exit $($script:app.ExitCode)"}
        $script:app.MainWindowHandle -and (Test-Path $env:AXIOM_DESKTOP_LOG) -and
            (Select-String -Path $env:AXIOM_DESKTOP_LOG -Pattern "$($script:app.Id) Workspace ready" -Quiet)
    } "Cannot open Axiom $Arguments" 65
    [void][AxiomScreen]::SetForegroundWindow($script:app.MainWindowHandle)
    Start-Sleep -Milliseconds 550
    $script:rootElement=[System.Windows.Automation.AutomationElement]::FromHandle($script:app.MainWindowHandle)
    Record-Result 'open' $script:rootElement.Current.Name
}
function Close-Window {
    if (!$script:app.CloseMainWindow() -or !$script:app.WaitForExit(15000) -or $script:app.ExitCode) {throw 'Window failed to exit normally'}
    Record-Result 'exit' $script:app.ExitCode
}
function Describe-Window {
    $elements=$script:rootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
    $nodes=@()
    foreach($node in $elements) {
        try {
            $c=$node.Current
            $nodes+=@([ordered]@{name=$c.Name;id=$c.AutomationId;class=$c.ClassName;type=$c.ControlType.ProgrammaticName;
                focusable=$c.IsKeyboardFocusable;offscreen=$c.IsOffscreen;rect=$c.BoundingRectangle.ToString()})
        }catch{}
    }
    $nodes | ConvertTo-Json -Depth 5 | Set-Content "$Destination\Accessibility-$($script:app.Id).json" -Encoding UTF8
}
function Check-Window([string]$Title,[scriptblock]$Action) {
    $script:app=$null
    try {
        & $Action
    } catch {
        $log.issues+=@([ordered]@{title=$Title;message=($_|Out-String);where=$_.ScriptStackTrace})
        Record-Result ('failure '+$Title) $_.Exception.Message
        if($script:app -and !$script:app.HasExited) {
            try { Describe-Window } catch {}
            try { Save-WindowImage $script:app.MainWindowHandle ("Failure-"+$Title) } catch {}
        }
    } finally {
        if($script:app -and !$script:app.HasExited){$script:app.Kill()}
    }
}
$sample=Join-Path $Destination ('Student '+[char]0x8bfe+[char]0x4ef6+'.axiom')
$original=Get-Content -Encoding UTF8 -Raw "$Folder\Examples\Intersections.axiom"|ConvertFrom-Json
Copy-Item "$Folder\Examples\Intersections.axiom" $sample
function Check-Points([string]$Second) {
    Wait-Until {
        $name=(Find-Element 'MathReadout').Current.Name
        $name.Contains('(-2, 0)') -and $name.Contains($Second)
    } "Expected intersection $Second was not accessible"
    Record-Result 'intersections' (Find-Element 'MathReadout').Current.Name
}
function Save-ReplyCount([string]$Outcome) {
    if(!(Test-Path $env:AXIOM_DESKTOP_LOG)){return 0}
    @(Select-String -LiteralPath $env:AXIOM_DESKTOP_LOG -Pattern (" $($script:app.Id) save "+$Outcome+" ")).Count
}
function Save-Checked([string]$Source) {
    $before=(Get-Content -Encoding UTF8 -Raw $sample|ConvertFrom-Json).revision
    $successes=Save-ReplyCount 'OK'
    $failures=Save-ReplyCount 'error'
    Invoke-ItemById 'SaveFile'
    # Observe the actual engine receipt before reopening the destination. A
    # polling Get-Content handle can block ordinary replacement of an open file;
    # the observer must not become an unrequested occupied-file fault injector.
    Wait-Until {
        if((Save-ReplyCount 'error')-gt $failures) {
            throw ('The engine rejected Save: '+(Find-Element 'Status').Current.Name)
        }
        (Save-ReplyCount 'OK')-gt $successes
    } 'The actual Save did not return a successful receipt'
    Wait-Until {
        $current=Get-Content -Encoding UTF8 -Raw $sample|ConvertFrom-Json
        $current.revision -ne $before -and $current.blocks[0].source -ceq $Source
    } 'The actual saved document did not change as expected'
    $saved=Get-Content -Encoding UTF8 -Raw $sample|ConvertFrom-Json
    if ($saved.id -ne $original.id -or $saved.blocks[0].id -ne $original.blocks[0].id -or
        $saved.blocks[1].source -cne $original.blocks[1].source -or
        $saved.blocks[0].style.color -ne $original.blocks[0].style.color) {throw 'Save lost document identity or peer data'}
    Record-Result 'saved' @{source=$Source;id=$saved.id;revision=$saved.revision}
    Start-Sleep -Milliseconds 350
}
Check-Window 'EditReopen' {
    Open-Window ('"'+$sample+'"')
    Describe-Window
    Check-Points '(4, 6)'
    Edit-TextValue 'MathInput' 'y=x^2-4'
    Invoke-ItemById 'ApplyFormula'
    Check-Points '(3, 5)'
    Save-Checked 'y=x^2-4'
    Invoke-ItemById 'Undo'
    Check-Points '(4, 6)'
    Invoke-ItemById 'Redo'
    Check-Points '(3, 5)'
    Save-Checked 'y=x^2-4'
    Close-Window
    Open-Window ('"'+$sample+'"')
    Check-Points '(3, 5)'
    if((Read-TextValue 'MathInput') -cne 'y=x^2-4'){throw 'Reopened formula is different'}
    Save-WindowImage $script:app.MainWindowHandle 'EditedReopened'
    Edit-TextValue 'MathInput' $original.blocks[0].source
    Invoke-ItemById 'ApplyFormula'
    Check-Points '(4, 6)'
    Save-Checked $original.blocks[0].source
    Close-Window
    Open-Window ('"'+$sample+'"')
    Check-Points '(4, 6)'
    Save-WindowImage $script:app.MainWindowHandle 'RestoredReopened'
    Copy-Item -LiteralPath $sample -Destination (Join-Path (Split-Path $Destination) 'Interop\UI.axiom')
    Close-Window
}
if ($ReviewedDocument) {
    Check-Window 'InkEditedReopened' {
        $reviewed=Get-Content -LiteralPath $ReviewedDocument -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($reviewed.blocks.Count -ne 1 -or $reviewed.blocks[0].kind -ne 'expression') {
            throw 'The reviewed handwriting document is not the saved expression document'
        }
        $before=(Get-FileHash -LiteralPath $ReviewedDocument).Hash
        Open-Window ('"'+$ReviewedDocument+'"')
        Wait-Until { (Find-Element 'MathReadout').Current.Name -eq '1/2' } 'The reopened handwriting correction is not displayed as 1/2'
        $source=Read-TextValue 'MathInput'
        if ($source -cne $reviewed.blocks[0].source) { throw 'The reopened handwriting source differs from the saved correction' }
        Record-Result 'reviewed handwriting reopened' ([ordered]@{
            document=$ReviewedDocument; sha256=$before; source=$source; readout=(Find-Element 'MathReadout').Current.Name })
        Describe-Window
        Save-WindowImage $script:app.MainWindowHandle 'InkEditedReopened'
        Close-Window
        if ((Get-FileHash -LiteralPath $ReviewedDocument).Hash -ne $before) { throw 'Opening the reviewed handwriting changed its saved evidence' }
        Record-Result 'reviewed handwriting retained' $before
    }
}
foreach($case in @('Waves','Distributions','Exact','Motion','Geometry')) {
    Check-Window $case {
        Open-Window ('--example '+$case)
        Save-WindowImage $script:app.MainWindowHandle $case
        $reading=(Find-Element 'MathReadout').Current.Name
        Record-Result ('reading '+$case) $reading
        if(!$reading -or ($case -eq 'Exact' -and $reading -ne '1/2')) {throw 'Missing or incorrect calculation result'}
        Close-Window
    }
}
$log.passed=$log.issues.Count -eq 0
Record-Result 'complete' $log.passed
if(!$log.passed){throw 'Windows UI Automation found errors. See UI.json'}
