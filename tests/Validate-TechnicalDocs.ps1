param(
    [string]$DocsRoot = (Join-Path $PSScriptRoot '..\docs\技术设计')
)

$ErrorActionPreference = 'Stop'
$strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)
$script:technicalChecks = 0
$DocsRoot = (Resolve-Path -LiteralPath $DocsRoot).Path
$requirementsPath = Join-Path $PSScriptRoot '..\docs\软件需求说明书.md'
$requirementsText = [System.IO.File]::ReadAllText($requirementsPath, $strictUtf8)

function Assert-Technical {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "FAIL: $Message" }
    $script:technicalChecks++
    Write-Output "PASS: $Message"
}

function Get-SectionRows {
    param([string]$Text, [string]$Title, [string]$IdPattern)
    $section = [regex]::Match($Text, '(?ms)^' + [regex]::Escape($Title) + '\r?\n(.*?)(?=^#{1,3} |\z)')
    if (-not $section.Success) { throw "Missing section: $Title" }
    $pattern = '(?m)^\|\s*(' + $IdPattern + ')\s*\|([^\r\n]*)\|\s*$'
    foreach ($match in [regex]::Matches($section.Groups[1].Value, $pattern)) {
        [PSCustomObject]@{
            Id = $match.Groups[1].Value
            Cells = @($match.Groups[2].Value.Split('|') | ForEach-Object { $_.Trim() })
        }
    }
}

function Get-ReferencedIds {
    param([string]$Text, [string]$Prefix)
    @([regex]::Matches($Text, '\b' + $Prefix + '-\d{3}\b') |
        ForEach-Object { $_.Value } | Sort-Object -Unique)
}

$known = @{
    FR = @(Get-SectionRows $requirementsText '### 4.1 功能需求总表' 'FR-\d{3}' | ForEach-Object { $_.Id })
    IF = @(Get-SectionRows $requirementsText '### 6.2 对外接口' 'IF-\d{3}' | ForEach-Object { $_.Id })
    TC = @(Get-SectionRows $requirementsText '### 10.2 自动化业务测试用例' 'TC-\d{3}' | ForEach-Object { $_.Id })
}
$indexPath = Join-Path $DocsRoot 'README.md'
$indexText = [System.IO.File]::ReadAllText($indexPath, $strictUtf8)
$modules = @(Get-SectionRows $indexText '## 1. 阅读顺序与模块目录' 'M-\d{2}')
Assert-Technical ($modules.Count -eq 7) '七个技术模块均已登记'
$duplicates = @($modules | Group-Object Id | Where-Object Count -gt 1)
Assert-Technical ($duplicates.Count -eq 0) '模块编号唯一'

$allDocuments = @(Get-ChildItem -LiteralPath $DocsRoot -File -Filter '*.md')
Assert-Technical ($allDocuments.Count -eq $modules.Count + 1) '索引与模块文档数量一致'
$moduleTexts = @{}
$requiredHeadings = @(
    '## 1. 职责与边界', '## 2. 文件与依赖', '## 3. 数据与接口',
    '## 4. 实现流程', '## 5. 异常与边界', '## 6. 测试与完成标准'
)

foreach ($document in $allDocuments) {
    $text = [System.IO.File]::ReadAllText($document.FullName, $strictUtf8)
    Assert-Technical (-not $text.Contains([char]0xFFFD)) "$($document.Name)：UTF-8 内容有效"
    Assert-Technical ($text.EndsWith("`n") -and -not [regex]::IsMatch($text, '(?m)[\t ]+\r?$')) "$($document.Name)：换行与空白有效"
    $fences = [regex]::Matches($text, '(?m)^```[^\r\n]*\r?$')
    Assert-Technical ($fences.Count % 2 -eq 0) "$($document.Name)：代码围栏成对"
    foreach ($link in [regex]::Matches($text, '\[[^\]\r\n]+\]\(([^)]+)\)')) {
        $target = $link.Groups[1].Value
        if ($target -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*:' -and -not $target.StartsWith('#')) {
            $targetPath = Join-Path $document.DirectoryName ($target.Split('#')[0])
            Assert-Technical (Test-Path -LiteralPath $targetPath -PathType Leaf) "$($document.Name)：链接 $target 有效"
        }
    }
    foreach ($prefix in @('FR', 'IF', 'TC')) {
        $unknown = @(Get-ReferencedIds $text $prefix | Where-Object { $_ -notin $known[$prefix] })
        Assert-Technical ($unknown.Count -eq 0) "$($document.Name)：$prefix 引用均来自需求基线"
    }
}

foreach ($module in $modules) {
    Assert-Technical ($module.Cells.Count -eq 5) "$($module.Id)：索引字段完整"
    $link = [regex]::Match($module.Cells[0], '^\[[^\]]+\]\(([^)]+\.md)\)$')
    Assert-Technical ($link.Success) "$($module.Id)：有唯一模块文档链接"
    $path = Join-Path $DocsRoot $link.Groups[1].Value
    $text = [System.IO.File]::ReadAllText($path, $strictUtf8)
    $moduleTexts[$module.Id] = $text
    Assert-Technical ($text.StartsWith('# ' + $module.Id + ' ')) "$($module.Id)：文档编号匹配"
    foreach ($heading in $requiredHeadings) {
        Assert-Technical ($text.Contains($heading)) "$($module.Id)：包含$heading"
    }
    Assert-Technical ($text.Contains('________')) "$($module.Id)：保留成员信息填写位置"
    for ($column = 1; $column -le 3; $column++) {
        $prefix = @('FR', 'IF', 'TC')[$column - 1]
        $references = @(Get-ReferencedIds $module.Cells[$column] $prefix)
        Assert-Technical ($references.Count -gt 0) "$($module.Id)：登记 $prefix 追踪关系"
    }
}

foreach ($prefix in @('FR', 'IF', 'TC')) {
    $column = @{ FR = 1; IF = 2; TC = 3 }[$prefix]
    $references = @($modules | Where-Object Id -ne 'M-07' | ForEach-Object {
        Get-ReferencedIds $_.Cells[$column] $prefix
    } | Sort-Object -Unique)
    $missing = @($known[$prefix] | Where-Object { $_ -notin $references })
    Assert-Technical ($missing.Count -eq 0) "实现模块完整覆盖需求中的 $prefix 编号"
}

$baselineTemplates = @(Get-SectionRows $requirementsText '### 4.2 空间模板与物件目录' 'dorm|booth')
$technicalTemplates = @(Get-SectionRows $moduleTexts['M-01'] '### 4.1 目录与默认值' 'dorm|booth')
Assert-Technical ($baselineTemplates.Count -eq 2 -and $technicalTemplates.Count -eq 2) '两种模板均有可对照参数'
foreach ($template in $baselineTemplates) {
    $size = [regex]::Match($template.Cells[1], '^(\d+) × (\d+)$')
    $technical = $technicalTemplates | Where-Object Id -eq $template.Id
    Assert-Technical ($size.Success -and $technical.Cells[1] -eq $size.Groups[1].Value -and
        $technical.Cells[2] -eq $size.Groups[2].Value) "$($template.Id)：尺寸与需求一致"
}
$itemIds = 'bed|desk|chair|cabinet|display|plant'
$baselineItems = @(Get-SectionRows $requirementsText '### 4.2 空间模板与物件目录' $itemIds)
$technicalItems = @(Get-SectionRows $moduleTexts['M-01'] '### 4.1 目录与默认值' $itemIds)
Assert-Technical ($baselineItems.Count -eq 6 -and $technicalItems.Count -eq 6) '六种物件均有可对照参数'
foreach ($item in $baselineItems) {
    $size = [regex]::Match($item.Cells[1], '^(\d+) × (\d+)$')
    $technical = $technicalItems | Where-Object Id -eq $item.Id
    Assert-Technical ($size.Success -and $technical.Cells[1] -eq $size.Groups[1].Value -and
        $technical.Cells[2] -eq $size.Groups[2].Value) "$($item.Id)：尺寸与需求一致"
}

$requiredErrorCodes = @([regex]::Matches($requirementsText, '\b[A-Z]+(?:_[A-Z]+)+\b') |
    ForEach-Object { $_.Value } | Where-Object { $_ -notin @('OUT_OF_BOUNDS') } | Sort-Object -Unique)
$technicalErrorRows = @(Get-SectionRows $moduleTexts['M-01'] '## 3. 数据与接口' '[A-Z]+(?:_[A-Z]+)+')
$technicalErrorCodes = @($technicalErrorRows | ForEach-Object { $_.Id })
$missingErrors = @($requiredErrorCodes | Where-Object { $_ -notin $technicalErrorCodes })
$extraErrors = @($technicalErrorCodes | Where-Object { $_ -notin $requiredErrorCodes })
Assert-Technical ($missingErrors.Count -eq 0 -and $extraErrors.Count -eq 0) '共享错误码与需求一致'

$exampleMatch = [regex]::Match($moduleTexts['M-04'], '(?s)```json\r?\n(.*?)\r?\n```')
Assert-Technical ($exampleMatch.Success) '几何模块提供可解析的计算示例'
$examples = ConvertFrom-Json -InputObject $exampleMatch.Groups[1].Value
Assert-Technical (@($examples.boundsCases).Count -ge 2 -and @($examples.overlapCases).Count -ge 3) '示例覆盖旋转、贴边与重叠阈值'
foreach ($case in $examples.boundsCases) {
    $width = $case.item.baseWidth * $case.item.scale
    $height = $case.item.baseHeight * $case.item.scale
    if ($case.item.rotation -in @(90, 270)) {
        $previousWidth = $width
        $width = $height
        $height = $previousWidth
    }
    $actual = @{
        left = $case.item.x - $width / 2
        right = $case.item.x + $width / 2
        top = $case.item.y - $height / 2
        bottom = $case.item.y + $height / 2
    }
    foreach ($edge in @('left', 'right', 'top', 'bottom')) {
        Assert-Technical ([math]::Abs($actual[$edge] - $case.expected.$edge) -lt 0.000000001) "$($case.name)：$edge 计算正确"
    }
}
foreach ($case in $examples.overlapCases) {
    $width = [math]::Max(0, [math]::Min($case.a.right, $case.b.right) - [math]::Max($case.a.left, $case.b.left))
    $height = [math]::Max(0, [math]::Min($case.a.bottom, $case.b.bottom) - [math]::Max($case.a.top, $case.b.top))
    $area = $width * $height
    Assert-Technical ([math]::Abs($area - $case.area) -lt 0.000000001) "$($case.name)：交叠面积正确"
    Assert-Technical (($area -gt 1) -eq $case.overlap) "$($case.name)：阈值判断正确"
}

Write-Output "技术文档校验全部通过，共 $script:technicalChecks 项。本脚本不执行应用构建和业务测试。"
