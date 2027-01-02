# Observe the real Windows PowerShell 5.1 reader; never infer its sharing flags.
# Only these isolated temporary fixtures are replaced. The report is retained.
param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference='Stop'
$Destination=[IO.Path]::GetFullPath($Destination)
[void][IO.Directory]::CreateDirectory($Destination)
$temporary=Join-Path ([IO.Path]::GetTempPath()) ('Axiom ReadSharing '+[guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temporary)
$encoding=[Text.UTF8Encoding]::new($false)
$old=$encoding.GetBytes("old first line`r`nold second line`r`nold last line`r`n")
$new=$encoding.GetBytes("new replacement first line`r`nnew replacement last line`r`n")
function Bytes([byte[]]$Value) {[Convert]::ToBase64String($Value)}
function Require([bool]$Passed,[string]$Message) {if(!$Passed){throw $Message}}
$log=[ordered]@{
    powershell=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition
    os=[Environment]::OSVersion.VersionString;architecture=$env:PROCESSOR_ARCHITECTURE
    oldBytes=Bytes $old;newBytes=Bytes $new;getContent=$null;shareDelete=$null;passed=$false
}
$failure=$null
try {
    Require ($PSVersionTable.PSVersion.Major-eq 5 -and $PSVersionTable.PSVersion.Minor-eq 1 -and
        $PSVersionTable.PSEdition-eq 'Desktop' -and [Environment]::OSVersion.Platform-eq 'Win32NT') 'This observation requires actual Windows PowerShell 5.1.'
    Add-Type @'
using System.Runtime.InteropServices;
public static class AxiomReadSharing {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true, EntryPoint="MoveFileExW")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool Move(string source, string destination, uint flags);
    public static bool Rename(string source, string destination, out int error) {
        bool moved=Move(source,destination,0x1u|0x8u);
        error=moved?0:Marshal.GetLastWin32Error();
        return moved;
    }
}
'@
    $target=Join-Path $temporary 'GetContent.axiom'
    $candidate=Join-Path $temporary 'GetContent.tmp'
    [IO.File]::WriteAllBytes($target,$old);[IO.File]::WriteAllBytes($candidate,$new)
    $lines=[Collections.Generic.List[string]]::new()
    $observation=@{attempted=$false;moved=$false;code=$null;callbackTargetBytes=$null;callbackSourceBytes=$null}
    Get-Content -LiteralPath $target -Encoding UTF8 -ReadCount 1 | ForEach-Object {
        $lines.Add([string]$_)
        if(!$observation.attempted) {
            $observation.attempted=$true
            $code=0
            $observation.moved=[AxiomReadSharing]::Rename($candidate,$target,[ref]$code)
            $observation.code=$code
            $observation.callbackTargetBytes=Bytes ([IO.File]::ReadAllBytes($target))
            if([IO.File]::Exists($candidate)){$observation.callbackSourceBytes=Bytes ([IO.File]::ReadAllBytes($candidate))}
        }
    }
    $log.getContent=[ordered]@{
        command='Get-Content -Encoding UTF8 -ReadCount 1 | ForEach-Object (rename in the first callback)'
        attempt=$observation;observedLines=@($lines.ToArray());finalTargetBytes=Bytes ([IO.File]::ReadAllBytes($target))
        afterReaderCompleted=$null
        judgement=if($observation.moved){'This reader did not block replacement in this measured run.'}else{'Replacement was refused while the first Get-Content callback was active; the recorded code is the observed diagnostic.'}
    }
    Require $observation.attempted 'Get-Content never reached its first line callback.'
    if($observation.moved) {
        Require ($observation.code-eq 0 -and $observation.callbackTargetBytes-ceq (Bytes $new) -and
            $log.getContent.finalTargetBytes-ceq (Bytes $new) -and ![IO.File]::Exists($candidate)) 'Successful Get-Content replacement did not leave the complete new file.'
    } else {
        Require ($observation.code-ne 0 -and $observation.callbackTargetBytes-ceq (Bytes $old) -and
            $log.getContent.finalTargetBytes-ceq (Bytes $old) -and $observation.callbackSourceBytes-ceq (Bytes $new)) 'Refused Get-Content replacement altered old or candidate bytes.'
        $retryCode=0;$retried=[AxiomReadSharing]::Rename($candidate,$target,[ref]$retryCode)
        $retryBytes=Bytes ([IO.File]::ReadAllBytes($target))
        $log.getContent.afterReaderCompleted=[ordered]@{moved=$retried;code=$retryCode;pathBytes=$retryBytes}
        Require ($retried -and $retryCode-eq 0 -and $retryBytes-ceq (Bytes $new) -and ![IO.File]::Exists($candidate)) 'The identical rename still failed after Get-Content completed; this control cannot attribute it to the observer.'
        $log.getContent.judgement='The active Get-Content callback refused this rename; the identical rename succeeded after the reader completed. This demonstrates observer interference in this control, without asserting the cause of an earlier UI failure.'
    }

    $target=Join-Path $temporary 'ShareDelete.axiom'
    $candidate=Join-Path $temporary 'ShareDelete.tmp'
    [IO.File]::WriteAllBytes($target,$old);[IO.File]::WriteAllBytes($candidate,$new)
    $reader=[IO.FileStream]::new($target,[IO.FileMode]::Open,[IO.FileAccess]::Read,([IO.FileShare]::ReadWrite-bor [IO.FileShare]::Delete))
    $copy=[IO.MemoryStream]::new()
    try {
        $first=$reader.ReadByte()
        Require ($first-ge 0) 'The shared reader did not read an old-file byte.'
        $copy.WriteByte([byte]$first)
        $code=0;$moved=[AxiomReadSharing]::Rename($candidate,$target,[ref]$code)
        $reader.CopyTo($copy)
        $held=$copy.ToArray();$current=[IO.File]::ReadAllBytes($target)
        $sourceRemains=[IO.File]::Exists($candidate)
        $sourceBytes=if($sourceRemains){Bytes ([IO.File]::ReadAllBytes($candidate))}else{$null}
        $log.shareDelete=[ordered]@{share='ReadWrite | Delete';moved=$moved;code=$code
            heldReaderBytes=Bytes $held;pathBytes=Bytes $current;sourceRemains=$sourceRemains
            sourceBytes=$sourceBytes;afterReaderClosed=$null}
        # DELETE sharing is not the separate POSIX replace-open-target contract.
        # The measured ordinary MoveFileExW refuses this open target with access
        # denied. Require that exact refusal and all three unchanged byte streams.
        Require (!$moved -and $code-eq 5) 'Ordinary MoveFileExW did not report the observed ERROR_ACCESS_DENIED for the open target.'
        Require ((Bytes $held)-ceq (Bytes $old)) 'The held reader lost original bytes after the refused replacement.'
        Require ((Bytes $current)-ceq (Bytes $old)) 'The refused replacement changed the original path bytes.'
        Require ($sourceRemains -and $sourceBytes-ceq (Bytes $new)) 'The refused replacement altered or removed the complete candidate.'
    } finally {$copy.Dispose();$reader.Dispose()}
    $retryCode=0;$retried=[AxiomReadSharing]::Rename($candidate,$target,[ref]$retryCode)
    $retryBytes=Bytes ([IO.File]::ReadAllBytes($target))
    $log.shareDelete.afterReaderClosed=[ordered]@{moved=$retried;code=$retryCode;pathBytes=$retryBytes
        sourceRemains=[IO.File]::Exists($candidate)}
    Require ($retried -and $retryCode-eq 0) 'The identical ordinary rename failed after the shared reader closed.'
    Require ($retryBytes-ceq (Bytes $new) -and ![IO.File]::Exists($candidate)) 'The successful retry did not expose the complete new file and consume the candidate.'
    $log.shareDelete.judgement='The active reader blocked ordinary replacement even with Delete sharing; all old and candidate bytes survived, and the identical rename succeeded only after that reader closed.'
    $log.passed=$true
} catch {
    $failure=$_;$log.error=$_.Exception.Message;$log.where=$_.ScriptStackTrace
} finally {
    [IO.File]::WriteAllText((Join-Path $Destination 'ReadSharing.json'),($log|ConvertTo-Json -Depth 8)+[Environment]::NewLine,$encoding)
    Remove-Item -LiteralPath $temporary -Recurse -Force
}
if($failure){throw $failure}
$log|ConvertTo-Json -Depth 8
