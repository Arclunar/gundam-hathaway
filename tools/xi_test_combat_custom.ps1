[CmdletBinding()]
param(
    [string]$EnemyCount = '2',
    [string]$EnemyType = 'GUSTAV00',
    [string]$Map = 'PACIFIC',
    [switch]$Penelope,
    [switch]$Record,
    [switch]$NonInteractive,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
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
    Write-Host '使用地图自带昼夜/天气；战斗测试中柯西仍无敌。'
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
    if (-not $Record) { $Record = ((Read-Host '录制本局以便回放？(y/N)').Trim() -ieq 'y') }
}
if ([int]$EnemyCount -gt 4) { Write-Host '提示：多于4台会增加模型、AI和特效开销，8台为本入口上限。' }
$launchArgs=@('--','--simulation','--enemies','--enemy-count',$EnemyCount,'--enemy-type',$EnemyType,'--map',$Map)
if ($Penelope) { $launchArgs+='--penelope' } # 12-11: Penelope as the player suit
if ($Record) { $launchArgs+='--record' } # 12-11: record for replay (xi_replay.cmd)
Write-Host "启动：$(if ($Penelope) {'佩涅罗佩'} else {'柯西'}) vs $EnemyCount 台 $EnemyType / $Map"
if ($DryRun) { @{entry=(Join-Path $projectRoot 'xi_test.cmd');arguments=$launchArgs;project=$projectRoot} | ConvertTo-Json -Compress; exit 0 }
& (Join-Path $projectRoot 'xi_test.cmd') @launchArgs
exit $LASTEXITCODE
