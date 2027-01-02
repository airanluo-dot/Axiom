# Shared disposable-desktop UI test driver. Dot-source from the scenario scripts.
$ErrorActionPreference='Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Run only in the disposable GitHub-hosted Windows desktop.'
}
New-Item -ItemType Directory -Force $Destination | Out-Null
$env:AXIOM_DESKTOP_LOG=Join-Path $Destination 'window.log'
. "$PSScriptRoot\WindowCapture.ps1"
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -ReferencedAssemblies System.Drawing @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
public static class InkInput {
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags,uint dx,uint dy,uint data,UIntPtr extra);
    [StructLayout(LayoutKind.Sequential)] struct MouseInput {
        public int x,y;
        public uint data,flags,time;
        public UIntPtr extra;
    }
    [StructLayout(LayoutKind.Sequential)] struct Input {
        public uint type;
        public MouseInput mouse;
    }
    [StructLayout(LayoutKind.Sequential)] struct Point {public int x,y;}
    [DllImport("user32.dll",SetLastError=true)] static extern uint SendInput(uint count,Input[] inputs,int size);
    [DllImport("user32.dll",SetLastError=true)] static extern bool GetCursorPos(out Point point);
    [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
    static void SendMouse(MouseInput mouse) {
        var inputs=new[]{new Input{type=0,mouse=mouse}};
        if(SendInput(1,inputs,Marshal.SizeOf(typeof(Input)))!=1)
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(),"SendInput did not insert the mouse event");
    }
    public static void MovePointer(int x,int y) {
        int left=GetSystemMetrics(76),top=GetSystemMetrics(77);
        int width=GetSystemMetrics(78),height=GetSystemMetrics(79);
        if(width<2 || height<2 || x<left || y<top || x>=left+width || y>=top+height)
            throw new ArgumentOutOfRangeException("Mouse point lies outside the virtual desktop");
        // MOVE | MOVE_NOCOALESCE | VIRTUALDESK | ABSOLUTE. SetCursorPos alone
        // produced only press/release endpoints in the first real WinUI run.
        SendMouse(new MouseInput{x=(int)Math.Round((x-left)*65535.0/(width-1)),
            y=(int)Math.Round((y-top)*65535.0/(height-1)),flags=0xE001});
    }
    public static void PointerButton(bool right,bool down) {
        SendMouse(new MouseInput{flags=right?(down?8u:16u):(down?2u:4u)});
    }
    public static void LeftButton(bool down) {PointerButton(false,down);}
    public static int[] PointerPosition() {
        Point point;
        if(!GetCursorPos(out point)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        return new[]{point.x,point.y};
    }
    public static bool HasInkAt(int x,int y) {
        using(var image=new Bitmap(5,5)) {
            using(var graphics=Graphics.FromImage(image))
                graphics.CopyFromScreen(x-2,y-2,0,0,image.Size);
            for(int yy=0;yy<5;yy++) for(int xx=0;xx<5;xx++) {
                var pixel=image.GetPixel(xx,yy);
                if(pixel.R+pixel.G+pixel.B<525) return true;
            }
            return false;
        }
    }
    public static void SaveFixtureReference(string path,int width,int height,double[] xy,int[] counts) {
        using(var image=new Bitmap(width,height)) using(var graphics=Graphics.FromImage(image))
        using(var pen=new Pen(Color.Black,2.5f)) {
            graphics.Clear(Color.White);
            graphics.SmoothingMode=System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
            int offset=0;
            foreach(int count in counts) {
                var points=new PointF[count];
                for(int i=0;i<count;i++) {points[i]=new PointF((float)xy[offset],(float)xy[offset+1]);offset+=2;}
                graphics.DrawLines(pen,points);
                foreach(var point in points) graphics.FillEllipse(Brushes.Black,point.X-1.25f,point.Y-1.25f,2.5f,2.5f);
            }
            if(offset!=xy.Length) throw new ArgumentException("Fixture stroke coordinate count differs");
            image.Save(path,System.Drawing.Imaging.ImageFormat.Png);
        }
    }
    [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr OpenThread(uint access,bool inherit,uint id);
    [DllImport("kernel32.dll",SetLastError=true)] static extern uint SuspendThread(IntPtr handle);
    [DllImport("kernel32.dll",SetLastError=true)] static extern uint ResumeThread(IntPtr handle);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    public static List<IntPtr> Pause(int pid) {
        var handles=new List<IntPtr>();
        try {
            using (var process=Process.GetProcessById(pid)) {
                foreach (ProcessThread thread in process.Threads) {
                    var handle=OpenThread(2,false,(uint)thread.Id);
                    if (handle==IntPtr.Zero) throw new System.ComponentModel.Win32Exception();
                    if (SuspendThread(handle)==UInt32.MaxValue) {CloseHandle(handle);throw new System.ComponentModel.Win32Exception();}
                    handles.Add(handle);
                }
            }
            return handles;
        } catch {Resume(handles);throw;}
    }
    public static void Resume(List<IntPtr> handles) {
        if (handles==null) return;
        foreach (var handle in handles) {ResumeThread(handle);CloseHandle(handle);}
        handles.Clear();
    }
    static bool[,] Mask(Bitmap image) {
        int left=image.Width,top=image.Height,right=-1,bottom=-1;
        for(int y=1;y<image.Height-1;y++) for(int x=1;x<image.Width-1;x++) {
            var pixel=image.GetPixel(x,y);
            if(pixel.R+pixel.G+pixel.B<525) {left=Math.Min(left,x);right=Math.Max(right,x);top=Math.Min(top,y);bottom=Math.Max(bottom,y);}
        }
        if(right-left<4 || bottom-top<4) throw new Exception("No handwriting pixels in screenshot");
        var result=new bool[64,96];
        for(int y=top;y<=bottom;y++) for(int x=left;x<=right;x++) {
            var pixel=image.GetPixel(x,y);
            if(pixel.R+pixel.G+pixel.B<525)
                result[Math.Min(63,(x-left)*64/(right-left+1)),Math.Min(95,(y-top)*96/(bottom-top+1))]=true;
        }
        return result;
    }
    static double Coverage(bool[,] source,bool[,] target) {
        int total=0,covered=0;
        for(int x=0;x<64;x++) for(int y=0;y<96;y++) if(source[x,y]) {
            total++;bool found=false;
            for(int dx=-2;dx<=2;dx++) for(int dy=-2;dy<=2;dy++) {
                int xx=x+dx,yy=y+dy;
                if(xx>=0 && xx<64 && yy>=0 && yy<96 && target[xx,yy]) found=true;
            }
            if(found) covered++;
        }
        return total==0?0:(double)covered/total;
    }
    public static double[] Compare(string before,string after) {
        using(var first=new Bitmap(before)) using(var second=new Bitmap(after)) {
            var expected=Mask(first);var observed=Mask(second);
            return new double[]{Coverage(expected,observed),Coverage(observed,expected)};
        }
    }
}
'@
$report=[ordered]@{baseline=[bool]$Baseline;system=(Get-CimInstance Win32_OperatingSystem).Caption;
    architecture=$env:PROCESSOR_ARCHITECTURE;binary=(Get-FileHash "$Folder\Axiom.exe").Hash;checks=@();issues=@();notApplicable=@();passed=$false}
$script:clickDiagnostics=@{}
function Record([string]$Name,[bool]$Pass,$Details) {
    $report.checks+=@([ordered]@{name=$Name;passed=$Pass;details=$Details})
    $report|ConvertTo-Json -Depth 16|Set-Content (Join-Path $Destination $ResultFile) -Encoding UTF8
    Write-Output "$Name : $Pass"
    if (!$Pass -and !$Baseline) {throw $Name}
}
function Wait-For([scriptblock]$Predicate,[string]$Message,[int]$Seconds=30) {
    $end=(Get-Date).AddSeconds($Seconds)
    do {if (& $Predicate) {return};Start-Sleep -Milliseconds 125} while((Get-Date)-lt $end)
    throw $Message
}
function Trace-UI([string]$Action,$Details) {
    [ordered]@{time=[DateTime]::UtcNow.ToString('o');action=$Action;details=$Details}|ConvertTo-Json -Compress -Depth 7|
        Add-Content (Join-Path $Destination 'ui-actions.jsonl') -Encoding UTF8
}
function Find-Control([string]$Value,[switch]$Name,[switch]$Optional,[System.Windows.Automation.AutomationElement]$Within=$null) {
    $property=if($Name){[System.Windows.Automation.AutomationElement]::NameProperty}else{[System.Windows.Automation.AutomationElement]::AutomationIdProperty}
    $identity=[System.Windows.Automation.PropertyCondition]::new($property,$Value)
    # Common file dialogs expose overwrite confirmation through CCPushButton
    # peers named CommandButton_6/7, while MessageBox uses the literal 6/7.
    # Match only the exact documented/test-observed IDs, retaining role/scope.
    if(!$Name -and $Value-in @('6','7')) {
        $identity=[System.Windows.Automation.OrCondition]::new($identity,
            [System.Windows.Automation.PropertyCondition]::new($property,('CommandButton_'+$Value)))
    }
    $match=[System.Windows.Automation.AndCondition]::new(
        $identity,
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$script:app.Id))
    # Native dialogs reuse IDs: the Save button and a shell file-list item both
    # have ID 1; the filename edit and address toolbar both have ID 1001.
    # Open also reuses ID 1148 for its filename ComboBox and child Edit.
    # Resolve the actual role before choosing a visible control.
    if(!$Name -and $Value-in @('1','2','6','7','1001','1148')) {
        $type=if($Value-in @('1001','1148')){[System.Windows.Automation.ControlType]::Edit}else{[System.Windows.Automation.ControlType]::Button}
        $match=[System.Windows.Automation.AndCondition]::new($match,
            [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ControlTypeProperty,$type))
    }
    $root=if($Within){$Within}else{[System.Windows.Automation.AutomationElement]::RootElement}
    foreach($element in $root.FindAll([System.Windows.Automation.TreeScope]::Descendants,$match)) {
        try {if(!$element.Current.IsOffscreen -and !$element.Current.BoundingRectangle.IsEmpty){return $element}}catch{}
    }
    if (!$Optional) {throw "Visible control not found: $Value"}
}
function Click($Element,[switch]$Right) {
    $initial=$Element.Current
    if (!$initial.IsEnabled -or $initial.IsOffscreen) {throw "Unavailable control: $($initial.Name)"}
    $diagnosticKey=$initial.ClassName+'/'+$initial.ControlType.ProgrammaticName
    if(!$script:clickDiagnostics.ContainsKey($diagnosticKey)) {
        $script:clickDiagnostics[$diagnosticKey]=$true
        # The previous CI swallowed this API's actual exception and rejected
        # every button, menu and row. Preserve one diagnostic per control class,
        # but never use this unverified API as a prerequisite for pointer input.
        try {
            $point=$Element.GetClickablePoint()
            Trace-UI 'clickable-point-diagnostic' @{name=$initial.Name;class=$diagnosticKey;x=$point.X;y=$point.Y}
        }catch {
            Trace-UI 'clickable-point-exception' @{name=$initial.Name;class=$diagnosticKey;
                error=($_|Out-String);exception=$_.Exception.ToString();id=$_.FullyQualifiedErrorId}
        }
    }
    $position=@{key='';stable=0;x=0;y=0;current=$null;lastError='';lastState=''}
    try {
        Wait-For {
            try {
                $current=$Element.Current
                if($null-eq $current){throw 'Control provider returned no current UI information'}
                $rectangle=$current.BoundingRectangle
                if($null-eq $rectangle){throw 'Control provider returned no bounding rectangle'}
                $position.lastState=$rectangle.ToString()
                if(!$current.IsEnabled -or $current.IsOffscreen -or $rectangle.IsEmpty -or
                   $rectangle.Width-lt 2 -or $rectangle.Height-lt 2) {$position.stable=0;return $false}
                $values=@($rectangle.Left,$rectangle.Top,$rectangle.Width,$rectangle.Height)
                if(@($values|Where-Object {[double]::IsNaN($_) -or [double]::IsInfinity($_)}).Count) {
                    throw 'Control bounds contain non-finite coordinates'
                }
                $key=($values|ForEach-Object {[int][Math]::Round($_)})-join ','
                if($key-eq $position.key){$position.stable++}else{$position.key=$key;$position.stable=0}
                $position.x=[int][Math]::Floor($rectangle.Left+$rectangle.Width/2)
                $position.y=[int][Math]::Floor($rectangle.Top+$rectangle.Height/2)
                $position.current=$current
                return $position.stable-ge 2
            }catch {
                $details=($_|Out-String)
                if($details-cne $position.lastError) {
                    Trace-UI 'click-bounds-exception' @{name=$initial.Name;error=$details;exception=$_.Exception.ToString();id=$_.FullyQualifiedErrorId}
                }
                $position.lastError=$details;$position.stable=0
                return $false
            }
        } "Control did not settle at visible bounds: $($initial.Name)" 5
    }catch {
        Trace-UI 'click-bounds-timeout' @{name=$initial.Name;bounds=$position.lastState;lastError=$position.lastError}
        throw
    }
    $current=$position.current
    Trace-UI $(if($Right){'right click'}else{'click'}) @{name=$current.Name;id=$current.AutomationId;class=$current.ClassName;
        type=$current.ControlType.ProgrammaticName;bounds=$current.BoundingRectangle.ToString();point=@($position.x,$position.y);method='visible bounds center'}
    # The third real run showed correct menu-item bounds and hover, but no
    # activation on repeated visits. Use the same actual MOVE stream that drew
    # every handwritten curve point successfully, rather than SetCursorPos.
    [InkInput]::MovePointer($position.x,$position.y)
    $cursor=@{point=$null}
    Wait-For {
        $cursor.point=[InkInput]::PointerPosition()
        [Math]::Abs($cursor.point[0]-$position.x)-le 1 -and [Math]::Abs($cursor.point[1]-$position.y)-le 1
    } 'The injected pointer did not reach the observed control' 3
    Trace-UI 'pointer reached control' @{name=$current.Name;point=$cursor.point;input='SendInput MOVE | MOVE_NOCOALESCE | ABSOLUTE | VIRTUALDESK'}
    Start-Sleep -Milliseconds 60
    [InkInput]::PointerButton([bool]$Right,$true)
    try {Start-Sleep -Milliseconds 60} finally {[InkInput]::PointerButton([bool]$Right,$false)}
    Start-Sleep -Milliseconds 200
}
function Keys([string]$Keys) {
    [void][AxiomScreen]::SetForegroundWindow($script:app.MainWindowHandle)
    [System.Windows.Forms.SendKeys]::SendWait($Keys)
    Start-Sleep -Milliseconds 200
}
function Menu([string]$Top,[string]$Item) {
    Click (Find-Control $Top -Name)
    Wait-For {Find-Control $Item -Name -Optional} "Menu item not found: $Item"
    Click (Find-Control $Item -Name)
}
function Text-Value([string]$Id) {
    (Find-Control $Id).GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value
}
function Normalize-Text([string]$Text) { $Text.Replace("`r`n","`n").Replace("`r","`n") }
function Edit-Value([string]$Id,[string]$Text) {
    $element=Find-Control $Id
    $element.SetFocus()
    $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Text)
    Wait-For {(Normalize-Text (Text-Value $Id))-ceq (Normalize-Text $Text)} "Editor rejected text for $Id"
}
function Find-NamedMatch([string]$Pattern,[switch]$Edit,[switch]$Optional) {
    $condition=[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$script:app.Id)
    $elements=[System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
    foreach($element in $elements) {
        $current=$element.Current
        if(!$current.IsOffscreen -and $current.Name -match $Pattern -and
           (!$Edit -or $current.ControlType-eq [System.Windows.Automation.ControlType]::Edit)){return $element}
    }
    if(!$Optional){throw "No visible control name matches: $Pattern"}
}
function Submenu([string]$Top,[string]$Section,[string]$Item) {
    Menu $Top $Section
    Wait-For {Find-Control $Item -Name -Optional} "Submenu item not found: $Item"
    Click (Find-Control $Item -Name)
}
function Operation-Count([string]$Name,[switch]$Errors) {
    if(!(Test-Path $env:AXIOM_DESKTOP_LOG)){return 0}
    $outcome=if($Errors){' error '}else{' OK '}
    @(Select-String $env:AXIOM_DESKTOP_LOG -Pattern (" $($script:app.Id) "+[regex]::Escape($Name)+$outcome)).Count
}
function Wait-SaveReceipt([int]$Before,[int]$ErrorsBefore,[int]$Seconds=30) {
    # An active reader can interfere with ordinary atomic replacement, even
    # when it permits DELETE sharing. Poll the real save receipt before
    # opening the destination, then let the caller read the file once.
    Wait-For {
        if((Operation-Count 'save' -Errors)-gt $ErrorsBefore) {
            $status=Find-Control 'Status' -Optional
            $message=if($status){$status.Current.Name}else{'Status unavailable'}
            $entry=Select-String $env:AXIOM_DESKTOP_LOG -Pattern " $($script:app.Id) save error "|Select-Object -Last 1
            Trace-UI 'save receipt failed' @{status=$message;entry=$entry.Line}
            throw "The real save operation failed: $message"
        }
        (Operation-Count 'save')-gt $Before
    } 'The real save operation did not return a successful receipt' $Seconds
}
function Pause-Studio {
    $processes=@(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($script:app.Id)"|Where-Object {$_.Name -ieq 'axiom.exe'})
    if($processes.Count-ne 1){throw 'Cannot identify the real studio process for controlled delay'}
    $script:suspended=[InkInput]::Pause([int]$processes[0].ProcessId)
}
function Open-App([string]$Arguments) {
    $script:app=Start-AxiomWindow "$Folder\Axiom.exe" $Arguments
    Wait-For {
        $script:app.Refresh()
        if($script:app.HasExited){throw "Early window exit $($script:app.ExitCode)"}
        $script:app.MainWindowHandle -and (Test-Path $env:AXIOM_DESKTOP_LOG) -and
            (Select-String $env:AXIOM_DESKTOP_LOG -Pattern "$($script:app.Id) Workspace ready" -Quiet)
    } 'The real app did not become ready' 65
    Keys '^+l'
}
function Close-App {
    [void]$script:app.CloseMainWindow()
    if(!$script:app.WaitForExit(12000) -or $script:app.ExitCode){throw 'Window did not close cleanly'}
}
function Find-NativePrompt([string]$Text='') {
    $condition=[System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$script:app.Id),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ClassNameProperty,'#32770'),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty,'Axiom'))
    foreach($window in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)) {
        if(!$window.Current.IsOffscreen -and $window.Current.IsEnabled -and
           (!$Text -or (Find-Control $Text -Name -Within $window -Optional))){return $window}
    }
}
function Find-NativeButton([System.Windows.Automation.AutomationElement]$Within,[string]$Name) {
    if(!$Within -or $Within.Current.ClassName-cne '#32770' -or $Within.Current.Name-cne 'Axiom' -or
       $Within.Current.ProcessId-ne $script:app.Id){throw 'A native message action requires the matching Axiom dialog'}
    $condition=[System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::NameProperty,$Name),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::Button),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ClassNameProperty,'Button'))
    foreach($button in $Within.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)) {
        if(!$button.Current.IsOffscreen -and $button.Current.IsEnabled -and !$button.Current.BoundingRectangle.IsEmpty){return $button}
    }
    throw "Visible native message action not found: $Name"
}
function Find-NativeNotice([string]$Text='') {
    $dialog=Find-NativePrompt $Text
    if(!$dialog){return}
    $message=Find-Control '65535' -Within $dialog -Optional
    if(!$message -or $message.Current.ControlType-ne [System.Windows.Automation.ControlType]::Text){return}
    $condition=[System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ControlTypeProperty,[System.Windows.Automation.ControlType]::Button),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ClassNameProperty,'Button'))
    $buttons=@($dialog.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)|Where-Object {
        !$_.Current.IsOffscreen -and $_.Current.IsEnabled -and !$_.Current.BoundingRectangle.IsEmpty})
    # The observed one-button MessageBox exposes OK as ID 2; that same ID
    # means Cancel in file and multi-choice dialogs. Require the actual OK
    # name, Button role and sole native action instead of globally aliasing it.
    if($buttons.Count-eq 1 -and $buttons[0].Current.Name-ceq 'OK' -and $buttons[0].Current.AutomationId-in @('1','2')) {
        return @{dialog=$dialog;button=$buttons[0];message=$message.Current.Name}
    }
}
function Find-FileNameEdit([System.Windows.Automation.AutomationElement]$Within) {
    foreach($id in @('1001','1148')) {
        $edit=Find-Control $id -Within $Within -Optional
        if($edit -and $edit.Current.IsEnabled){return $edit}
    }
}
function Find-FileDialog([string]$Title='') {
    $condition=[System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$script:app.Id),
        [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ClassNameProperty,'#32770'))
    foreach($window in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)) {
        if(!$window.Current.IsOffscreen -and $window.Current.IsEnabled -and
           (!$Title -or $window.Current.Name-ceq $Title) -and (Find-FileNameEdit $window)){return $window}
    }
}
function Submit-FileDialog([string]$Path,[string]$Operation,[string]$Title='') {
    Wait-For {Find-FileDialog $Title} "The native $Operation dialog did not become ready"
    $dialog=Find-FileDialog $Title
    $filename=Find-FileNameEdit $dialog
    if(!$filename){throw "The native $Operation dialog has no visible filename Edit"}
    Click $filename
    $filename.SetFocus()
    # Real keyboard paste sends the filename edit notifications to the shell.
    # Read back the full path before leaving the edit and again before the
    # actual Open/Save button. Both native dialogs reuse IDs for other roles.
    [System.Windows.Forms.Clipboard]::SetText($Path)
    [System.Windows.Forms.SendKeys]::SendWait('^a')
    [System.Windows.Forms.SendKeys]::SendWait('^v')
    $value=$filename.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
    Wait-For {$value.Current.Value-ceq $Path} "The $Operation dialog rejected the requested full filename"
    [System.Windows.Forms.SendKeys]::SendWait('{TAB}')
    Wait-For {$value.Current.Value-ceq $Path} "The $Operation dialog changed the filename when leaving the field"
    Trace-UI "confirmed $Operation filename" @{requested=$Path;observed=$value.Current.Value;dialog=$dialog.Current.Name;
        filenameId=$filename.Current.AutomationId;filenameRole=$filename.Current.ControlType.ProgrammaticName}
    Click (Find-Control '1' -Within $dialog)
}
function Save-Dialog([string]$Path) {Submit-FileDialog $Path 'save'}
function Open-Dialog([string]$Path,[string]$Title='') {Submit-FileDialog $Path 'open' $Title}
function Capture-Element($Element,[string]$Path) {
    [void][AxiomScreen]::DwmFlush()
    Start-Sleep -Milliseconds 200
    $r=$Element.Current.BoundingRectangle
    if($r.Width-lt 4 -or $r.Height-lt 4){throw 'Empty image accessibility bounds'}
    $bitmap=[System.Drawing.Bitmap]::new([int]$r.Width,[int]$r.Height)
    try {
        $graphics=[System.Drawing.Graphics]::FromImage($bitmap)
        try {$graphics.CopyFromScreen([int]$r.Left,[int]$r.Top,0,0,$bitmap.Size)}finally{$graphics.Dispose()}
        $bitmap.Save($Path,[System.Drawing.Imaging.ImageFormat]::Png)
    }finally{$bitmap.Dispose()}
}
function Scenario([string]$Name,[scriptblock]$Body) {
    $script:app=$null;$script:suspended=$null
    try {& $Body}
    catch {
        $report.issues+=@([ordered]@{scenario=$Name;message=($_|Out-String);where=$_.ScriptStackTrace})
        if($script:app -and !$script:app.HasExited){
            try{Save-WindowImage $script:app.MainWindowHandle ("Failure-"+$Name)}catch{}
            try {
                $condition=[System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,[int]$script:app.Id)
                $nodes=[System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
                $state=@($nodes|ForEach-Object {$c=$_.Current;[ordered]@{name=$c.Name;id=$c.AutomationId;class=$c.ClassName;
                    type=$c.ControlType.ProgrammaticName;offscreen=$c.IsOffscreen;enabled=$c.IsEnabled;bounds=$c.BoundingRectangle.ToString()}})
                $state|ConvertTo-Json -Depth 8|Set-Content "$Destination\Failure-$Name-UI.json" -Encoding UTF8
            }catch{}
        }
    } finally {
        [InkInput]::Resume($script:suspended)
        if($script:app -and !$script:app.HasExited){$script:app.Kill()}
        $report|ConvertTo-Json -Depth 16|Set-Content (Join-Path $Destination $ResultFile) -Encoding UTF8
    }
}
