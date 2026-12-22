[CmdletBinding()]
param(
    [string]$EnemyCount = '2',
    [string]$EnemyType = 'GUSTAV00',
    [string]$Map = 'PACIFIC',
    [string]$EnemyCount2 = '0',
    [string]$EnemyType2 = 'NONE',
    [ValidateSet('EASY','NORMAL','HARD','SUPER_HARD')][string]$Difficulty='NORMAL',
    [ValidateSet('INVINCIBLE','NORMAL')][string]$TestMode='INVINCIBLE',
    [switch]$Penelope,
    [switch]$Arizeus,
    [switch]$GustavPlayer,
    [switch]$Record,
    [switch]$NonInteractive,
    [ValidateSet('PAIR','SOLO','OFF')][string]$EnemyPedal='PAIR',
    [ValidateSet('ON','OFF')][string]$PlayerPedal='ON',
    [ValidateSet('ON','OFF')][string]$GustavTeam='ON',
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
if (($GustavPlayer -and $Penelope) -or ($Arizeus -and ($GustavPlayer -or $Penelope))) { throw '不能同时指定两种玩家机体。' }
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
$EnemyCount2 = $EnemyCount2.Trim()
$EnemyType2 = $EnemyType2.Trim().ToUpperInvariant()
if (-not (Valid-Count $EnemyCount) -or -not (Valid-Count $EnemyCount2) -or $EnemyType -notin $catalog.suits.code -or ($EnemyType2 -ne 'NONE' -and $EnemyType2 -notin $catalog.suits.code) -or $Map -notin $catalog.maps.code) {
    Write-Host '启动参数无效。数量为0–8；机体和地图须使用支持的代码。'
    exit 2
}
if (-not $NonInteractive) {
    Write-Host '自定义战斗测试：同一工程、同一版本、同一 xi_testbed 场景。'
    if ($GustavPlayer) { Write-Host '古斯塔夫玩家驾驶：正常受伤、有限弹药；N 操作飞行平台。' }
    else { Write-Host '使用地图自带昼夜/天气；可选无敌模式或正常模式。' }
    $EnemyType=Read-Selection '第一种敌机机体' $catalog.suits $EnemyType
    while ($true) {
        $answer=Read-Host "第一种敌机数量 0–$($catalog.max_enemies) [$EnemyCount]（Q 取消）"
        if ($null -eq $answer -or $answer.Trim() -ieq 'Q') { exit 0 }
        if ($answer.Trim() -eq '') { break }
        if (Valid-Count $answer.Trim()) { $EnemyCount=$answer.Trim(); break }
        Write-Host '输入无效，请输入范围内的整数。'
    }
    $EnemyType2=Read-Selection '第二种敌机机体（NONE 为不加）' (@(@{name='不加第二种';code='NONE'}) + @($catalog.suits)) $EnemyType2
    if ($EnemyType2 -ne 'NONE') {
        if ($EnemyCount2 -eq '0') { $EnemyCount2='1' }
        while ($true) {
            $answer=Read-Host "第二种敌机数量 0–$($catalog.max_enemies) [$EnemyCount2]（Q 取消）"
            if ($null -eq $answer -or $answer.Trim() -ieq 'Q') { exit 0 }
            if ($answer.Trim() -eq '') { break }
            if (Valid-Count $answer.Trim()) { $EnemyCount2=$answer.Trim(); break }
            Write-Host '输入无效，请输入范围内的整数。'
        }
    }
    if (-not $GustavPlayer) { $TestMode=Read-Selection '测试模式' @(@{name='无敌（无限弹药）';code='INVINCIBLE'},@{name='正常（柯西 10000 血、弹药按机设有限，波次结束回满）';code='NORMAL'}) $TestMode }
    $Difficulty=Read-Selection '难度（影响敌机瞄准）' @(@{name='简单';code='EASY'},@{name='中等';code='NORMAL'},@{name='困难';code='HARD'},@{name='超级困难';code='SUPER_HARD'}) $Difficulty
    Write-Host $catalog.unsupported
    $Map=Read-Selection '地图（使用现有地图预设）' $catalog.maps $Map
    $GustavCount = $(if ($EnemyType -eq 'GUSTAV00') { [int]$EnemyCount } else { 0 }) + $(if ($EnemyType2 -eq 'GUSTAV00') { [int]$EnemyCount2 } else { 0 })
    if ($GustavCount -gt 0) {
        if ($GustavCount -ge 2) {
            $GustavTeam=Read-Selection '古斯塔夫小队协作' @(@{name='开启';code='ON'},@{name='关闭对比';code='OFF'}) $GustavTeam
        }
        $EnemyPedal=Read-Selection '古斯塔夫敌机踏板' @(@{name='双机共板，余机单板';code='PAIR'},@{name='每台单板';code='SOLO'},@{name='关闭';code='OFF'}) $EnemyPedal
    }
    if ($GustavPlayer) {
        $PlayerPedal=Read-Selection '玩家踏板（仅大气环境）' @(@{name='开启';code='ON'},@{name='关闭';code='OFF'}) $PlayerPedal
    }
    Write-Host '游戏中按 O 开始或停止录制，每段独立保存。'
}
if ($EnemyType2 -eq 'NONE') { $EnemyCount2='0' }
if ([int]$EnemyCount + [int]$EnemyCount2 -gt $catalog.max_enemies) { Write-Host "两种敌机合计不能超过 $($catalog.max_enemies) 台。"; exit 2 }
if ([int]$EnemyCount + [int]$EnemyCount2 -gt 4) { Write-Host '提示：多于4台会增加模型、AI和特效开销，8台为本入口上限。' }
$launchArgs=@('--','--simulation','--enemies','--enemy-count',$EnemyCount,'--enemy-type',$EnemyType,'--map',$Map,'--difficulty',$Difficulty,'--test-mode',$TestMode)
if ($EnemyType2 -ne 'NONE' -and [int]$EnemyCount2 -gt 0) { $launchArgs+=@('--enemy-count2',$EnemyCount2,'--enemy-type2',$EnemyType2) }
if ($EnemyType -eq 'GUSTAV00' -or $EnemyType2 -eq 'GUSTAV00') { $launchArgs+=@('--enemy-pedal',$EnemyPedal,'--gustav-team',$GustavTeam) }
if ($GustavPlayer) { $launchArgs+=@('--player-gustav','--player-pedal',$PlayerPedal) }
if ($Penelope) { $launchArgs+='--penelope' } # 12-11: Penelope as the player suit
if ($Arizeus) { $launchArgs+='--player-arizeus' }
if ($Record) { $launchArgs+='--record' } # 12-11: record for replay (xi_replay.cmd)
Write-Host "启动：$(if ($GustavPlayer) {'古斯塔夫00'} elseif ($Penelope) {'佩涅罗佩'} elseif ($Arizeus) {'阿利宙斯'} else {'柯西'}) vs $EnemyCount 台 $EnemyType$(if ($EnemyType2 -ne 'NONE' -and [int]$EnemyCount2 -gt 0) {" + $EnemyCount2 台 $EnemyType2"}) / $Map / 难度 $Difficulty / 模式 $TestMode"
if ($DryRun) { @{entry=(Join-Path $projectRoot 'launch_test\xi_test.cmd');arguments=$launchArgs;project=$projectRoot} | ConvertTo-Json -Compress; exit 0 }
& (Join-Path $projectRoot 'launch_test\xi_test.cmd') @launchArgs
exit $LASTEXITCODE
