<#
.SYNOPSIS
    给「李跳跳 2.6」添加或更新一条弹窗规则。

.DESCRIPTION
    规则键是 String.valueOf(包名.hashCode())，值是该 App 的规则 JSON。
    脚本先从手机导出当前全部规则，找到目标 App 的条目，合并新规则后只写回这一条键，
    其它 App 的规则不受影响。

.EXAMPLE
    .\Add-LttRule.ps1 -Package com.taou.maimai -Id adshow_close -Action adshow_close

.EXAMPLE
    .\Add-LttRule.ps1 -Package com.xxx -Id "=广告" -Action "关闭" -Times 5
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Package,
    [Parameter(Mandatory = $true)][string]$Id,
    [string]$Action = '',
    [int]$Times = 0,
    [string]$Adb = "$env:USERPROFILE\tools\platform-tools\adb.exe",
    [string]$Backup = '',
    [switch]$NoVerify
)

$ErrorActionPreference = 'Stop'
if (-not $Action) { $Action = $Id }

function Resolve-AdbPath {
    if ($Adb -and (Test-Path $Adb)) { return (Resolve-Path $Adb).Path }
    $found = Get-Command adb -ErrorAction SilentlyContinue
    if ($found) { return $found.Source }
    throw '找不到 adb，请用 -Adb 指定 platform-tools/adb.exe'
}

$script:AdbExe = Resolve-AdbPath

if (-not $Backup) {
    $Backup = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'litiaotiao_rules.json'
}

function Invoke-Adb([string[]]$Arguments) {
    & $script:AdbExe @Arguments
}

function Invoke-AdbQuiet([string[]]$Arguments) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $script:AdbExe @Arguments 2>&1 | Out-Null
    $ErrorActionPreference = $previous
}

function Get-JavaHash([string]$Text) {
    [long]$hash = 0
    foreach ($ch in $Text.ToCharArray()) {
        $hash = (($hash * 31) + [int]$ch) % 4294967296
    }
    if ($hash -ge 2147483648) { $hash -= 4294967296 }
    return [string]$hash
}

function Get-UiTree {
    Invoke-AdbQuiet @('shell', 'uiautomator dump /sdcard/_ltt_ui.xml')
    $local = Join-Path $env:TEMP '_ltt_ui.xml'
    Invoke-AdbQuiet @('pull', '/sdcard/_ltt_ui.xml', $local)
    Invoke-AdbQuiet @('shell', 'rm -f /sdcard/_ltt_ui.xml')
    return [xml]([System.IO.File]::ReadAllText($local, [System.Text.Encoding]::UTF8))
}

function Find-UiNode([xml]$Tree, [string]$Text, [string]$ClassLike) {
    foreach ($node in $Tree.SelectNodes('//node')) {
        if ($Text -ne '' -and $node.text -ne $Text -and $node.'content-desc' -ne $Text) { continue }
        if ($ClassLike -and $node.class -notlike $ClassLike) { continue }
        return $node
    }
    return $null
}

function Tap-UiNode($Node) {
    $match = [regex]::Match($Node.bounds, '\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
    if (-not $match.Success) { throw "无效的 bounds: $($Node.bounds)" }
    $x = [int](([int]$match.Groups[1].Value + [int]$match.Groups[3].Value) / 2)
    $y = [int](([int]$match.Groups[2].Value + [int]$match.Groups[4].Value) / 2)
    Invoke-Adb @('shell', "input tap $x $y") | Out-Null
}

function Hide-Ime {
    $state = (Invoke-Adb @('shell', 'dumpsys input_method')) -join ' '
    if ($state -match 'mInputShown=true') {
        Invoke-Adb @('shell', 'input keyevent 4') | Out-Null
        Start-Sleep -Milliseconds 600
    }
}

function Tap-DialogButton([string]$Text) {
    for ($i = 0; $i -lt 3; $i++) {
        Hide-Ime
        $tree = Get-UiTree
        $button = Find-UiNode $tree $Text ''
        if (-not $button) { return }
        Tap-UiNode $button
        Start-Sleep -Milliseconds 800
        $check = Get-UiTree
        if (-not (Find-UiNode $check $Text '')) { return }
    }
    throw "点击「$Text」失败"
}

function Wait-UiNode([string]$Text, [string]$ClassLike, [int]$TimeoutSec) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    do {
        $tree = Get-UiTree
        $node = Find-UiNode $tree $Text $ClassLike
        if ($node) { return @{ Tree = $tree; Node = $node } }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw "界面上找不到目标控件: $Text $ClassLike"
}

function Open-MorePage {
    Invoke-AdbQuiet @('shell', 'monkey -p hello.litiaotiao.app -c android.intent.category.LAUNCHER 1')
    Start-Sleep -Milliseconds 1500
    for ($i = 0; $i -lt 4; $i++) {
        $tree = Get-UiTree
        if (Find-UiNode $tree '更多选项' '') { return }
        $more = Find-UiNode $tree '更多' 'android.widget.TextView'
        if ($more) {
            Tap-UiNode $more
            Start-Sleep -Milliseconds 1200
            continue
        }
        Invoke-Adb @('shell', 'input keyevent 4') | Out-Null
        Start-Sleep -Milliseconds 800
    }
    throw '没能进入李跳跳的「更多」页面'
}

function Invoke-MenuItem([string]$ItemText) {
    $entry = Wait-UiNode '更多选项' '' 5
    Tap-UiNode $entry.Node
    Start-Sleep -Milliseconds 1000
    $item = Wait-UiNode $ItemText '' 5
    Tap-UiNode $item.Node
    Start-Sleep -Milliseconds 1500
}

function Read-RulesFromPhone {
    Invoke-MenuItem '导入规则'
    $box = Wait-UiNode '' 'android.widget.EditText' 5
    Tap-UiNode $box.Node
    Start-Sleep -Milliseconds 400
    Invoke-Adb @('shell', 'input keyevent 279') | Out-Null
    Start-Sleep -Milliseconds 1200
    Hide-Ime
    $tree = Get-UiTree
    $edit = $tree.SelectNodes("//node[contains(@class,'EditText')]")[0]
    $text = if ($edit) { $edit.GetAttribute('text') } else { '' }
    Tap-DialogButton '算了'
    return $text
}

function Send-RulesToPhone([string]$Payload) {
    Invoke-MenuItem '导入规则'
    $box = Wait-UiNode '' 'android.widget.EditText' 5
    Tap-UiNode $box.Node
    Start-Sleep -Milliseconds 400
    Invoke-Adb @('shell', "input text '$Payload'") | Out-Null
    Start-Sleep -Milliseconds 1200
    Hide-Ime
    $tree = Get-UiTree
    if (-not (Find-UiNode $tree '保存' '')) { throw '找不到「保存」按钮' }
    Tap-DialogButton '保存'
    Start-Sleep -Milliseconds 1200
}

Write-Host "包名: $Package"
$key = Get-JavaHash $Package
Write-Host "规则键: $key"

Open-MorePage

$raw = Read-RulesFromPhone
if (-not $raw -or -not $raw.TrimStart().StartsWith('[')) {
    Write-Warning '没能从手机读到规则，尝试使用本地备份'
    if (Test-Path $Backup) { $raw = [System.IO.File]::ReadAllText($Backup, [System.Text.Encoding]::UTF8) }
}
if (-not $raw) { throw '既读不到手机规则，也没有本地备份' }

$entries = $raw | ConvertFrom-Json
$current = $null
foreach ($entry in $entries) {
    $prop = $entry.PSObject.Properties | Where-Object { $_.Name -eq $key }
    if ($prop) { $current = [string]$prop.Value; break }
}
if (-not $current) { $current = '{}' }

$settings = $current | ConvertFrom-Json
if (-not $settings.PSObject.Properties['popup_rules']) {
    $settings | Add-Member -NotePropertyName popup_rules -NotePropertyValue @()
}

$kept = @($settings.popup_rules) | Where-Object { $_ -and $_.id -ne $Id }
$rule = [pscustomobject]@{ id = $Id; action = $Action }
if ($Times -gt 0) { $rule | Add-Member -NotePropertyName times -NotePropertyValue $Times }
$settings.popup_rules = @($kept) + $rule

$value = $settings | ConvertTo-Json -Compress -Depth 12
$payload = '[{"' + $key + '":' + ($value | ConvertTo-Json -Compress) + '}]'

Write-Host '写入规则:'
Write-Host $value
Send-RulesToPhone $payload
Write-Host '已保存'

if (-not $NoVerify) {
    Start-Sleep -Milliseconds 800
    $after = Read-RulesFromPhone
    if ($after -and $after.Contains($key) -and $after.Contains($Id)) {
        Write-Host '校验通过: 规则已写入手机'
        if ($after.TrimStart().StartsWith('[')) {
            [System.IO.File]::WriteAllText($Backup, $after, (New-Object System.Text.UTF8Encoding($false)))
            Write-Host "备份已更新: $Backup"
        }
    } else {
        Write-Warning '校验未通过，请手动打开导入框确认'
    }
}
