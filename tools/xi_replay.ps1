[CmdletBinding()]
param([string]$File = '', [switch]$DryRun)
# 12-11: replay a recorded test run (recorded with O, or any entry + --record).
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$projectRoot = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $projectRoot 'work\replays'
$list = @(Get-ChildItem -LiteralPath $dir -Filter '*.rpl' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
if ($list.Count -eq 0) { Write-Host '没有录像。模拟操控中按 O 开始、再按 O 保存，或给测试入口加 --record。'; if (-not $DryRun) { pause }; exit 1 }
if ($File -eq '') {
    Write-Host '录像（最新在前）：'
    for ($i = 0; $i -lt [Math]::Min($list.Count, 15); $i++) { Write-Host ("  {0}. {1}" -f ($i + 1), $list[$i].BaseName) }
    $pick = '1'
    if (-not $DryRun) { $answer = Read-Host '选择 [1]（Q 取消）'; if ($answer -and $answer.Trim() -ieq 'Q') { exit 0 }; if ($answer -and $answer.Trim() -ne '') { $pick = $answer.Trim() } }
    $File = $list[[int]$pick - 1].FullName
}
$argsFile = [IO.Path]::ChangeExtension($File, '.args')
$recorded = @(Get-Content -LiteralPath $argsFile -Encoding UTF8 | Where-Object { $_ -ne '' -and $_ -ne '--record' })
$launchArgs = @('--') + $recorded + @('--replay', $File)
Write-Host "回放：$([IO.Path]::GetFileNameWithoutExtension($File))  · 自动循环 · F7 从头播放 · F1 驾驶舱/机外 · C 电影跟拍/返回跟随 · V 自由相机/返回跟随 · P 暂停 · [ ] 速度 · F10 退出"
if ($DryRun) { @{arguments=$launchArgs} | ConvertTo-Json -Compress; exit 0 }
& (Join-Path $projectRoot 'launch_test\xi_test.cmd') @launchArgs
exit $LASTEXITCODE
