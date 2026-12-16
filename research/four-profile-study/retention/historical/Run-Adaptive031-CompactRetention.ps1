#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Preflight','Apply','DiscardIncomplete')][string]$Action='Preflight',
    [ValidateSet('all','search/a','search/b','search/c','search/d','final/a','final/b','final/c','final/d')][string]$Run='all',
    [string]$SimulationRoot='C:\Research\Software\Tools\Active\Simulation',
    [string]$PaperZip=(Join-Path $HOME 'Downloads\Adaptive031_Compact_Paper_Evidence.zip'),
    [string]$Python=(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe')
)
$ErrorActionPreference='Stop'
$Here=Split-Path -Parent $MyInvocation.MyCommand.Path
foreach($r in @(Import-Csv -LiteralPath (Join-Path $Here 'PACKAGE_SHA256.csv'))){
    if((Get-FileHash -LiteralPath (Join-Path $Here $r.path) -Algorithm SHA256).Hash -ne $r.sha256){throw "Package hash mismatch: $($r.path)"}
}
if(!(Test-Path -LiteralPath $Python -PathType Leaf)){throw "Python 3.12 not found: $Python. Supply -Python with the full executable path."}
& $Python -c 'import sys; assert sys.version_info >= (3,12), sys.version'
if($LASTEXITCODE -ne 0){throw 'Python prerequisite failed.'}
& $Python (Join-Path $Here 'test_retirement.py')
if($LASTEXITCODE -ne 0){throw 'Compact-retention self-test failed; no production files changed.'}
$script=Join-Path $Here 'retire_adaptive031.py'
$arguments=@($script,'--root',$SimulationRoot,'--paper',$PaperZip,'--run',$Run)
if($Action -eq 'Apply'){
    $arguments+=@('--apply','--authorization','RETIRE_RAW_ADAPTIVE031_CHECKPOINTS')
}elseif($Action -eq 'DiscardIncomplete'){
    if($Run -eq 'all'){throw 'Specify a single failed run with -Run.'}
    $arguments+=@('--discard-incomplete',$Run,'--authorization','RETIRE_RAW_ADAPTIVE031_CHECKPOINTS')
}
& $Python @arguments
if($LASTEXITCODE -ne 0){throw 'Compact-retention operation stopped. Preserve the evidence directory and console message; rerun Apply after resolving the blocker.'}
