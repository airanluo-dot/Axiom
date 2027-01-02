# Complete only the specifically observed, optional first-sign-in privacy page
# on a disposable hosted Arm runner. Never edit registry policy or security services.
param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference='Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Desktop initialization is limited to disposable GitHub-hosted runners'
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class AxiomDesktopSetup {
    [DllImport("kernel32.dll")] public static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] public static extern bool IsWow64Process2(IntPtr process,out ushort processMachine,out ushort nativeMachine);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window,out uint pid);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr window,uint flags);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string className,string title);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
}
'@
[System.UInt16]$processMachine=0; [System.UInt16]$nativeMachine=0
if (![AxiomDesktopSetup]::IsWow64Process2([AxiomDesktopSetup]::GetCurrentProcess(),[ref]$processMachine,[ref]$nativeMachine) -or $nativeMachine -ne 0xaa64) {
    throw 'This initialization is authorized only for an ARM64 Windows host'
}
[void][AxiomDesktopSetup]::SetThreadDpiAwarenessContext([IntPtr](-4))
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
$state=[ordered]@{schemaVersion=1; startedAt=[DateTime]::UtcNow.ToString('o'); nativeMachine=$nativeMachine;
    processMachine=$processMachine; recognizedHeading='Choose privacy settings for your device'; events=@(); passed=$false}
function Save-State { $state | ConvertTo-Json -Depth 10 | Set-Content "$Destination\DesktopSetup.json" -Encoding UTF8 }
function Record([string]$Action,$Value) {
    $state.events+=@([ordered]@{at=[DateTime]::UtcNow.ToString('o'); action=$Action; value=$Value})
    Save-State
}
function Normalize([string]$Text) { return ($Text -replace '\s+',' ').Trim() }
function Describe($Element) {
    $c=$Element.Current
    return [ordered]@{name=$c.Name; id=$c.AutomationId; class=$c.ClassName; type=$c.ControlType.ProgrammaticName;
        processId=$c.ProcessId; enabled=$c.IsEnabled; offscreen=$c.IsOffscreen; rect=$c.BoundingRectangle.ToString()}
}
$knownPrivacy=@('Location','Find my device','Diagnostic data','Inking & typing','Tailored experiences','Advertising ID')
function Assert-PrivacyForeground($Window) {
    $handle=[IntPtr]$Window.Current.NativeWindowHandle
    $foreground=[AxiomDesktopSetup]::GetForegroundWindow()
    [uint32]$owner=0
    [void][AxiomDesktopSetup]::GetWindowThreadProcessId($foreground,[ref]$owner)
    $process=Get-Process -Id $owner -ErrorAction Stop
    $path=[IO.Path]::GetFullPath($process.Path)
    $signature=Get-AuthenticodeSignature -FilePath $path
    $system=[IO.Path]::GetFullPath($env:SystemRoot).TrimEnd('\')+'\'
    $verified=$handle -ne [IntPtr]::Zero -and
        [AxiomDesktopSetup]::GetAncestor($foreground,2) -eq [AxiomDesktopSetup]::GetAncestor($handle,2) -and
        $owner -eq $Window.Current.ProcessId -and $path.StartsWith($system,[StringComparison]::OrdinalIgnoreCase) -and
        $signature.Status.ToString() -eq 'Valid' -and $signature.SignerCertificate.Subject -match 'O=Microsoft Corporation(?:,|$)'
    Record 'privacy foreground identity' @{hwnd=$handle.ToInt64(); foreground=$foreground.ToInt64(); processId=$owner
        path=$path; signature=$signature.Status.ToString(); signer=$signature.SignerCertificate.Subject; verified=$verified}
    if (!$verified) { throw 'The recognized privacy page is not the foreground Microsoft-signed Windows system window; no action taken' }
}
function Get-PrivacySetting($Element,$Window) {
    # Resolve actual accessibility labels; never infer a setting from its screen
    # coordinates or blindly apply Toggle to every control on the page.
    $names=@((Normalize $Element.Current.Name))
    if ($Element.Current.LabeledBy) { $names+=@(Normalize $Element.Current.LabeledBy.Current.Name) }
    $labels=@($knownPrivacy | Where-Object { $setting=$_; @($names | Where-Object { $_ -ceq $setting -or $_.StartsWith($setting+' ',[StringComparison]::Ordinal) }).Count })
    if ($labels.Count -eq 1) { return $labels[0] }
    if ($labels.Count -gt 1) { throw 'A privacy control has ambiguous accessibility labels' }
    $walker=[System.Windows.Automation.TreeWalker]::ControlViewWalker
    $parent=$walker.GetParent($Element)
    for ($depth=0;$parent -and $depth -lt 6;$depth++) {
        if ($parent.Equals($Window)) { break }
        $children=$parent.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        $names=@(Normalize $parent.Current.Name)+@($children | Where-Object { !$_.Current.IsOffscreen } | ForEach-Object { Normalize $_.Current.Name })
        $labels=@($knownPrivacy | Where-Object { $_ -cin $names })
        if ($labels.Count -eq 1) { return $labels[0] }
        if ($labels.Count -gt 1) { break }
        $parent=$walker.GetParent($parent)
    }
    throw 'A privacy toggle cannot be mapped uniquely to an observed known setting; no action taken'
}
function Get-PrivacyWindow {
    $top=[System.Windows.Automation.AutomationElement]::RootElement.FindAll(
        [System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)
    $matches=@()
    foreach ($window in $top) {
        if ($window.Current.IsOffscreen) { continue }
        $texts=$window.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        foreach ($element in $texts) {
            if (!$element.Current.IsOffscreen -and (Normalize $element.Current.Name) -ceq $state.recognizedHeading) {
                $matches+=@($window); break
            }
        }
    }
    if ($matches.Count -gt 1) { throw 'Ambiguous privacy setup windows; no action taken' }
    if ($matches.Count -eq 1) { return $matches[0] }
    return $null
}
function Save-DesktopSnapshot([string]$Name,$Window) {
    $nodes=@()
    $root=[System.Windows.Automation.AutomationElement]::RootElement
    foreach ($node in $root.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)) {
        try { $nodes+=@([ordered]@{scope='top level'; node=(Describe $node)}) } catch {}
    }
    if (!$Window) {
        $hwnd=[AxiomDesktopSetup]::GetForegroundWindow()
        if ($hwnd -ne [IntPtr]::Zero) { $Window=[System.Windows.Automation.AutomationElement]::FromHandle($hwnd) }
    }
    if ($Window) {
        $elements=$Window.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        if ($elements.Count -gt 1500) { throw 'Unexpectedly large setup UI tree; no action taken' }
        foreach ($node in $elements) {
            try {
                $record=Describe $node
                $pattern=$null
                if ($node.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern,[ref]$pattern)) {
                    $record.toggle=$pattern.Current.ToggleState.ToString()
                }
                $nodes+=@([ordered]@{scope='foreground or recognized setup'; node=$record})
            } catch {}
        }
    }
    ConvertTo-Json -InputObject @($nodes) -Depth 8 | Set-Content "$Destination\$Name.json" -Encoding UTF8
    $screen=[System.Windows.Forms.SystemInformation]::VirtualScreen
    $bitmap=[System.Drawing.Bitmap]::new($screen.Width,$screen.Height)
    try {
        $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
        try { $graphics.CopyFromScreen($screen.Left,$screen.Top,0,0,$bitmap.Size) } finally { $graphics.Dispose() }
        $bitmap.Save("$Destination\$Name.png",[System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $bitmap.Dispose() }
    Record 'snapshot' @{name=$Name; sha256=(Get-FileHash "$Destination\$Name.png").Hash.ToLowerInvariant()}
}
function Assert-NormalDesktop {
    $tray=[AxiomDesktopSetup]::FindWindow('Shell_TrayWnd',$null)
    $foreground=[AxiomDesktopSetup]::GetForegroundWindow()
    [uint32]$owner=0
    [void][AxiomDesktopSetup]::GetWindowThreadProcessId($foreground,[ref]$owner)
    $process=Get-Process -Id $owner -ErrorAction Stop
    $allowed=@('explorer','powershell','pwsh','conhost','OpenConsole','WindowsTerminal')
    Record 'desktop foreground' @{hwnd=$foreground.ToInt64(); processId=$owner; process=$process.ProcessName; path=$process.Path; taskbarVisible=([AxiomDesktopSetup]::IsWindowVisible($tray))}
    if ($tray -eq [IntPtr]::Zero -or ![AxiomDesktopSetup]::IsWindowVisible($tray) -or $process.ProcessName -notin $allowed) {
        throw 'An unknown setup, login, terms or other window owns the desktop; no further action is permitted'
    }
}
try {
    Save-State
    $finished=$false
    for ($page=0;$page -lt 8;$page++) {
        $window=Get-PrivacyWindow
        Save-DesktopSnapshot ('{0:D2}-before' -f $page) $window
        if (!$window) {
            Assert-NormalDesktop
            $finished=$true
            break
        }
        Assert-PrivacyForeground $window
        $elements=$window.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        $names=@($elements | ForEach-Object { Normalize $_.Current.Name })
        if (!@($names | Where-Object { $_ -cin $knownPrivacy }).Count) { throw 'Recognized heading has unfamiliar contents; no action taken' }
        if (@($names | Where-Object { $_ -match '(?i)^(sign in|license terms|terms of use|accept.*terms|Microsoft account)$' }).Count) {
            throw 'Login or terms content is not authorized for automatic handling'
        }
        $switches=0
        $controls=@()
        foreach ($element in $elements) {
            if ($element.Current.IsOffscreen) { continue }
            $pattern=$null
            if (!$element.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern,[ref]$pattern)) { continue }
            $setting=Get-PrivacySetting $element $window
            if (@($controls | Where-Object { $_.setting -ceq $setting }).Count) { throw 'Multiple controls resolve to the same privacy setting; no action taken' }
            $controls+=@(@{element=$element; pattern=$pattern; setting=$setting})
        }
        # Validate the complete visible control mapping before changing any item.
        foreach ($control in $controls) {
            $element=$control.element; $pattern=$control.pattern; $setting=$control.setting
            $before=$pattern.Current.ToggleState.ToString()
            if (!$element.Current.IsEnabled) {
                Record 'disabled privacy control retained' @{setting=$setting; control=(Describe $element); state=$before}
                continue
            }
            if ($before -eq 'Indeterminate') { throw 'Unexpected privacy toggle state; no action taken' }
            Assert-PrivacyForeground $window
            if ($before -eq 'On') { $pattern.Toggle() }
            $stop=[DateTime]::UtcNow.AddSeconds(3)
            while ($pattern.Current.ToggleState.ToString() -ne 'Off' -and [DateTime]::UtcNow -lt $stop) { Start-Sleep -Milliseconds 100 }
            if ($pattern.Current.ToggleState.ToString() -ne 'Off') { throw 'The optional privacy toggle did not switch Off' }
            $switches++
            Record 'optional privacy Off' @{setting=$setting; control=(Describe $element); before=$before; after='Off'}
        }
        $buttons=@($elements | Where-Object { !$_.Current.IsOffscreen -and $_.Current.IsEnabled -and
            $_.Current.ControlType -eq [System.Windows.Automation.ControlType]::Button -and (Normalize $_.Current.Name) -in @('Next','Accept') })
        if ($buttons.Count -ne 1) { throw 'Expected one visible Next or Accept button on the recognized privacy page' }
        $button=$buttons[0]; $action=Normalize $button.Current.Name
        if ($action -eq 'Accept' -and !@($state.events | Where-Object { $_.action -eq 'optional privacy Off' }).Count) {
            throw 'No optional settings could be inspected; privacy setup was not accepted'
        }
        Record 'advance recognized privacy page' @{page=$page; action=$action; inspectedSwitches=$switches; control=(Describe $button)}
        Assert-PrivacyForeground $window
        $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 1200
        Save-DesktopSnapshot ('{0:D2}-after' -f $page) (Get-PrivacyWindow)
    }
    if (!$finished) { throw 'Privacy initialization did not reach a recognized normal desktop within eight pages' }
    $state.passed=$true
} catch {
    $state.error=$_ | Out-String
    try { Save-DesktopSnapshot 'failure' (Get-PrivacyWindow) } catch {}
    throw
} finally {
    $state.finishedAt=[DateTime]::UtcNow.ToString('o')
    Save-State
}
