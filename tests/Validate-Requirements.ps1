param(
    [string]$DocumentPath = (Join-Path $PSScriptRoot '..\docs\软件需求说明书.md')
)

$ErrorActionPreference = 'Stop'
$strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)
$documentText = [System.IO.File]::ReadAllText(
    (Resolve-Path -LiteralPath $DocumentPath).Path,
    $strictUtf8
)
$script:passedChecks = 0

function Assert-Document {
    param([bool]$Condition, [string]$Message)

    if (-not $Condition) {
        throw "FAIL: $Message"
    }
    $script:passedChecks++
    Write-Output "PASS: $Message"
}

function Get-TableRows {
    param([string]$SectionTitle, [string]$IdPattern)

    $sectionPattern = '(?ms)^' + [regex]::Escape($SectionTitle) + '\r?\n(.*?)(?=^#{1,3} |\z)'
    $sectionMatch = [regex]::Match($documentText, $sectionPattern)
    if (-not $sectionMatch.Success) {
        throw "Missing section: $SectionTitle"
    }

    $rowPattern = '(?m)^\|\s*(' + $IdPattern + ')\s*\|([^\r\n]*)\|\s*$'
    foreach ($rowMatch in [regex]::Matches($sectionMatch.Groups[1].Value, $rowPattern)) {
        $cells = @($rowMatch.Groups[2].Value.Split('|') | ForEach-Object { $_.Trim() })
        [PSCustomObject]@{
            Id = $rowMatch.Groups[1].Value
            Cells = $cells
        }
    }
}

$requiredSections = @(
    '## 1. 编写目的与需求来源',
    '## 2. 产品目标与范围',
    '## 3. 用户角色与业务流程',
    '## 4. 功能需求',
    '## 5. 页面与交互要求',
    '## 6. 模块划分与接口契约',
    '## 7. 数据模型与持久化',
    '## 8. 非功能需求',
    '## 9. 团队分工与 GitHub 协作',
    '## 10. 测试计划',
    '## 11. 需求追踪与验收',
    '## 12. 交付物、里程碑与待填写项'
)
$missingSections = @($requiredSections | Where-Object { -not $documentText.Contains($_) })
Assert-Document ($missingSections.Count -eq 0) '需求说明书必需章节完整'
Assert-Document (-not $documentText.Contains([char]0xFFFD)) 'UTF-8 解码有效且不包含替换字符'
Assert-Document (-not [regex]::IsMatch($documentText, '(?m)[\t ]+\r?$')) '无行尾空白'
Assert-Document ($documentText.EndsWith("`n")) '文件以换行结束'

$documentDirectory = Split-Path -Parent (Resolve-Path -LiteralPath $DocumentPath).Path
$localLinks = @([regex]::Matches($documentText, '\[[^\]\r\n]+\]\(([^)]+)\)'))
foreach ($link in $localLinks) {
    $target = $link.Groups[1].Value
    if ($target -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*:' -and -not $target.StartsWith('#')) {
        $targetPath = Join-Path $documentDirectory ($target.Split('#')[0])
        Assert-Document (Test-Path -LiteralPath $targetPath -PathType Leaf) "本地文档链接有效：$target"
    }
}

$requirements = @(Get-TableRows '### 4.1 功能需求总表' 'FR-\d{3}')
$testCases = @(Get-TableRows '### 10.2 自动化业务测试用例' 'TC-\d{3}')
$traceRows = @(Get-TableRows '### 11.1 需求追踪矩阵' 'FR-\d{3}')
$acceptanceRows = @(Get-TableRows '### 11.2 验收清单' 'AC-\d{3}')
$interfaceRows = @(Get-TableRows '### 6.2 对外接口' 'IF-\d{3}')

foreach ($group in @(
    @{ Name = '功能需求'; Rows = $requirements },
    @{ Name = '业务测试'; Rows = $testCases },
    @{ Name = '追踪矩阵'; Rows = $traceRows },
    @{ Name = '验收项目'; Rows = $acceptanceRows },
    @{ Name = '模块接口'; Rows = $interfaceRows }
)) {
    $duplicates = @($group.Rows | Group-Object Id | Where-Object Count -gt 1)
    Assert-Document ($group.Rows.Count -gt 0 -and $duplicates.Count -eq 0) "$($group.Name) ID 存在且无重复"
}

Assert-Document ($requirements.Count -eq 12) '十二项核心功能均有正式需求记录'
Assert-Document ($testCases.Count -ge 9) '至少三人团队的业务测试计划不少于九条'
Assert-Document ($interfaceRows.Count -ge 10) '编辑、检测、仓储与预览接口契约完整'

foreach ($category in @('正常', '边界', '异常')) {
    $matchingTests = @($testCases | Where-Object { $_.Cells[0] -eq $category })
    Assert-Document ($matchingTests.Count -gt 0) "业务测试覆盖$category`场景"
}

$knownRequirements = @($requirements | ForEach-Object { $_.Id })
$knownTests = @($testCases | ForEach-Object { $_.Id })
$knownAcceptance = @($acceptanceRows | ForEach-Object { $_.Id })
$traceIds = @($traceRows | ForEach-Object { $_.Id })
$missingTrace = @($knownRequirements | Where-Object { $_ -notin $traceIds })
$extraTrace = @($traceIds | Where-Object { $_ -notin $knownRequirements })
Assert-Document ($missingTrace.Count -eq 0 -and $extraTrace.Count -eq 0) '追踪矩阵与功能需求一一对应'

foreach ($testCase in $testCases) {
    Assert-Document ($testCase.Cells.Count -eq 6) "$($testCase.Id) 测试字段完整"
    $references = @([regex]::Matches($testCase.Cells[4], 'FR-\d{3}') | ForEach-Object { $_.Value })
    $unknown = @($references | Where-Object { $_ -notin $knownRequirements })
    Assert-Document ($references.Count -gt 0 -and $unknown.Count -eq 0) "$($testCase.Id) 只关联已定义功能需求"
    foreach ($reference in $references) {
        $traceRow = $traceRows | Where-Object Id -eq $reference
        $forwardReferences = @([regex]::Matches($traceRow.Cells[1], 'TC-\d{3}') | ForEach-Object { $_.Value })
        Assert-Document ($testCase.Id -in $forwardReferences) "$($testCase.Id) 与 $reference 双向追踪一致"
    }
}

foreach ($traceRow in $traceRows) {
    Assert-Document ($traceRow.Cells.Count -eq 2) "$($traceRow.Id) 追踪字段完整"
    $acceptanceId = $traceRow.Cells[0]
    Assert-Document ($acceptanceId -in $knownAcceptance) "$($traceRow.Id) 关联有效验收项"
    $testIds = @([regex]::Matches($traceRow.Cells[1], 'TC-\d{3}') | ForEach-Object { $_.Value })
    $unknownTests = @($testIds | Where-Object { $_ -notin $knownTests })
    Assert-Document ($testIds.Count -gt 0 -and $unknownTests.Count -eq 0) "$($traceRow.Id) 关联有效自动化测试"
    foreach ($testId in $testIds) {
        $testCase = $testCases | Where-Object Id -eq $testId
        $backReferences = @([regex]::Matches($testCase.Cells[4], 'FR-\d{3}') | ForEach-Object { $_.Value })
        Assert-Document ($traceRow.Id -in $backReferences) "$($traceRow.Id) 与 $testId 双向追踪一致"
    }
}

foreach ($owner in @('成员 A', '成员 B', '成员 C')) {
    $ownedTests = @($testCases | Where-Object { $_.Cells[5] -eq $owner })
    Assert-Document ($ownedTests.Count -ge 3) "$owner 至少负责三条自动化业务测试"
}

$jsonExample = [regex]::Match($documentText, '(?s)```json\r?\n(.*?)\r?\n```')
Assert-Document ($jsonExample.Success) '包含可解析的方案 JSON 示例'
$plan = ConvertFrom-Json -InputObject $jsonExample.Groups[1].Value
Assert-Document ($plan.schemaVersion -eq 1 -and $plan.templateId -in @('dorm', 'booth')) '示例版本与模板 ID 有效'
Assert-Document (-not [string]::IsNullOrWhiteSpace($plan.id) -and -not [string]::IsNullOrWhiteSpace($plan.name)) '示例方案具备 ID 与名称'
Assert-Document (@($plan.items).Count -gt 0) '示例包含可编辑物件'
foreach ($item in $plan.items) {
    $validItem = $item.typeId -in @('bed', 'desk', 'chair', 'cabinet', 'display', 'plant') -and
        $item.baseWidth -gt 0 -and $item.baseHeight -gt 0 -and
        $item.scale -ge 0.5 -and $item.scale -le 2.0 -and
        $item.rotation -in @(0, 90, 180, 270)
    Assert-Document $validItem '示例物件符合目录、尺寸和变换约定'
}

Write-Output "文档校验全部通过，共 $script:passedChecks 项。业务应用测试尚待工程实现后执行。"
