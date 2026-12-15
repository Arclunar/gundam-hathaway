[CmdletBinding()]
param(
    [string]$EnemyCount = '2',
    [string]$EnemyType = 'GUSTAV00',
    [string]$Map = 'PACIFIC',
    [switch]$Penelope,
    [switch]$GustavPlayer,
    [switch]$Record,
    [switch]$NonInteractive,
    [ValidateSet('PAIR','SOLO','OFF')][string]$EnemyPedal='PAIR',
    [ValidateSet('ON','OFF')][string]$PlayerPedal='ON',
    [ValidateSet('ON','OFF')][string]$GustavTeam='ON',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
if ($GustavPlayer -and $Penelope) { throw '不能同时指定两种玩家机体。' }
if ($GustavPlayer) {
    if (-not $PSBoundParameters.ContainsKey('EnemyCount')) { $EnemyCount='1' }
    if (-not $PSBoundParameters.ContainsKey('EnemyType')) { $EnemyType='MESSER_M01' }
    if (-not $PSBoundParameters.ContainsKey('Map')) { $Map='DAVAO' }
}
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$projectRoot = Split-Path -Parent $PSScriptRoot
$catalog = Get-Content -LiteralPath (Join-Path $projectRoot 'scripts\testbed\combat_launch_options.json') -Raw -Encoding UTF8 | ConvertFrom-Json
function Read-Selection($title, $entries, $defaultCode) {
    Write-Host "`n$title（回车默认，Q 取消）"
    for ($i=0; $i -lt $entries.Count; $i++) { Write-Host ('  {0}. {1} [{2}]' -f ($i+1),$entries[$i].name,$entries[$i].code) }
    while ($true) {
        $answer = Read-Host "选择 [$defaultCode]"
        if ($null -eq $answer -or $answer.Trim() -ieq 'Q') { exit 0 }
        $answer=$answer.Trim()
        if ($answer -eq '') { return $defaultCode }
        $number=0
        if ([int]::TryParse($answer,[ref]$number) -and $number -ge 1 -and $number -le $entries.Count) { return $entries[$number-1].code }
        foreach ($entry in $entries) { if ($entry.code -ieq $answer) { return $entry.code } }
        Write-Host '输入无效，请输入列表编号或代码。'
    }
}
function Valid-Count($value) {
    $number=0
    return ($value -match '^\d+$' -and [int]::TryParse($value,[ref]$number) -and $number -ge 0 -and $number -le $catalog.max_enemies)
}
$EnemyCount = $EnemyCount.Trim()
$EnemyType = $EnemyType.Trim().ToUpperInvariant()
$Map = $Map.Trim().ToUpperInvariant()
if (-not (Valid-Count $EnemyCount) -or $EnemyType -notin $catalog.suits.code -or $Map -notin $catalog.maps.code) {
    Write-Host '启动参数无效。数量为0–8；机体和地图须使用支持的代码。'
    exit 2
}
if (-not $NonInteractive) {
    Write-Host '自定义战斗测试：同一工程、同一版本、同一 xi_testbed 场景。'
    if ($GustavPlayer) { Write-Host '古斯塔夫玩家驾驶：正常受伤、有限弹药；N 操作飞行平台。' }
    else { Write-Host '使用地图自带昼夜/天气；战斗测试中柯西仍无敌。' }
    while ($true) {
        $answer=Read-Host "敌机数量 0–$($catalog.max_enemies) [$EnemyCount]（Q 取消）"
        if ($null -eq $answer -or $answer.Trim() -ieq 'Q') { exit 0 }
        if ($answer.Trim() -eq '') { break }
        if (Valid-Count $answer.Trim()) { $EnemyCount=$answer.Trim(); break }
        Write-Host '输入无效，请输入范围内的整数。'
    }
    $EnemyType=Read-Selection '敌机机体（同场统一类型）' $catalog.suits $EnemyType
    Write-Host $catalog.unsupported
    $Map=Read-Selection '地图（使用现有地图预设）' $catalog.maps $Map
    if ($EnemyType -eq 'GUSTAV00' -and [int]$EnemyCount -gt 0) {
        if ([int]$EnemyCount -ge 2) {
            $GustavTeam=Read-Selection '古斯塔夫小队协作' @(@{name='开启';code='ON'},@{name='关闭对比';code='OFF'}) $GustavTeam
        }
        $EnemyPedal=Read-Selection '古斯塔夫敌机踏板' @(@{name='双机共板，余机单板';code='PAIR'},@{name='每台单板';code='SOLO'},@{name='关闭';code='OFF'}) $EnemyPedal
    }
    if ($GustavPlayer) {
        $PlayerPedal=Read-Selection '玩家踏板（仅大气环境）' @(@{name='开启';code='ON'},@{name='关闭';code='OFF'}) $PlayerPedal
    }
    Write-Host '游戏中按 O 开始或停止录制，每段独立保存。'
}
if ([int]$EnemyCount -gt 4) { Write-Host '提示：多于4台会增加模型、AI和特效开销，8台为本入口上限。' }
$launchArgs=@('--','--simulation','--enemies','--enemy-count',$EnemyCount,'--enemy-type',$EnemyType,'--map',$Map)
if ($EnemyType -eq 'GUSTAV00') { $launchArgs+=@('--enemy-pedal',$EnemyPedal,'--gustav-team',$GustavTeam) }
if ($GustavPlayer) { $launchArgs+=@('--player-gustav','--player-pedal',$PlayerPedal) }
if ($Penelope) { $launchArgs+='--penelope' } # 12-11: Penelope as the player suit
if ($Record) { $launchArgs+='--record' } # 12-11: record for replay (xi_replay.cmd)
Write-Host "启动：$(if ($GustavPlayer) {'古斯塔夫00'} elseif ($Penelope) {'佩涅罗佩'} else {'柯西'}) vs $EnemyCount 台 $EnemyType / $Map"
if ($DryRun) { @{entry=(Join-Path $projectRoot 'xi_test.cmd');arguments=$launchArgs;project=$projectRoot} | ConvertTo-Json -Compress; exit 0 }
& (Join-Path $projectRoot 'xi_test.cmd') @launchArgs
exit $LASTEXITCODE
