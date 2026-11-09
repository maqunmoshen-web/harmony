# Validates the front-end design document, its local links and the code it describes.
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$docPath = Join-Path $repoRoot 'docs\前端设计\README.md'
$tokensPath = Join-Path $repoRoot 'entry\src\main\ets\theme\Tokens.ets'
$indexPath = Join-Path $repoRoot 'entry\src\main\ets\pages\Index.ets'
$previewPath = Join-Path $repoRoot 'design\preview.png'

$failures = [System.Collections.Generic.List[string]]::new()
$checks = 0

function Assert-True([bool]$condition, [string]$message) {
  $script:checks += 1
  if (-not $condition) {
    $script:failures.Add($message)
    Write-Host "FAIL  $message" -ForegroundColor Red
  } else {
    Write-Host "ok    $message"
  }
}

Assert-True (Test-Path $docPath) 'front-end design document exists'

$doc = if (Test-Path $docPath) { Get-Content $docPath -Raw } else { '' }
$requiredSections = @(
  '## 1. 设计概念：纸张与尺规',
  '## 2. 视觉系统',
  '## 3. 页面流程与布局',
  '## 4. 组件清单',
  '## 5. 动效规范',
  '## 6. Canvas 渲染规范',
  '## 7. 状态、手势与持久化',
  '## 8. 适配与可访问性',
  '## 9. 前端目录',
  '## 10. 需求映射',
  '## 11. 验证与已知限制'
)
foreach ($section in $requiredSections) {
  Assert-True ($doc.Contains($section)) "design document contains section: $section"
}

foreach ($fr in 1..12) {
  $id = 'FR-{0:D3}' -f $fr
  Assert-True ($doc.Contains($id)) "design document maps $id"
}

$tokens = if (Test-Path $tokensPath) { Get-Content $tokensPath -Raw } else { '' }
foreach ($colour in @('#F4F2EC', '#FBFAF6', '#24261F', '#5C7F65', '#3F5D48', '#B06A3F', '#A94F42')) {
  Assert-True ($tokens.Contains($colour)) "tokens.ets defines $colour"
}
foreach ($token in @('AppText', 'AppSpace', 'AppRadius', 'AppMotion', 'SceneColors')) {
  Assert-True ($tokens.Contains($token)) "tokens.ets defines $token"
}

$requiredFiles = @(
  'entry/src/main/ets/pages/Index.ets',
  'entry/src/main/ets/pages/HomeScreen.ets',
  'entry/src/main/ets/pages/TemplateScreen.ets',
  'entry/src/main/ets/pages/EditorScreen.ets',
  'entry/src/main/ets/components/LayoutCanvas.ets',
  'entry/src/main/ets/components/PlanCard.ets',
  'entry/src/main/ets/components/TemplateCard.ets',
  'entry/src/main/ets/components/ItemPalette.ets',
  'entry/src/main/ets/components/EditorToolbar.ets',
  'entry/src/main/ets/components/SavePlanDialog.ets',
  'entry/src/main/ets/components/UnsavedDialog.ets',
  'entry/src/main/ets/render/SceneRenderer.ets',
  'entry/src/main/ets/domain/EditorEngine.ets',
  'entry/src/main/ets/domain/LayoutValidator.ets',
  'entry/src/main/ets/domain/HistoryManager.ets',
  'entry/src/main/ets/repository/PlanRepository.ets',
  'entry/src/main/ets/platform/FileStore.ets'
)
foreach ($relative in $requiredFiles) {
  Assert-True (Test-Path (Join-Path $repoRoot $relative)) "implemented file exists: $relative"
}

$index = if (Test-Path $indexPath) { Get-Content $indexPath -Raw } else { '' }
foreach ($screen in @('HomeScreen', 'TemplateScreen', 'EditorScreen')) {
  Assert-True ($index.Contains("import { $screen }")) "Index.ets imports $screen"
}
foreach ($duration in @('130', 'AppMotion.base')) {
  Assert-True ($index.Contains($duration)) "Index.ets uses motion value $duration"
}

$canvas = Get-Content (Join-Path $repoRoot 'entry/src/main/ets/components/LayoutCanvas.ets') -Raw
Assert-True ($canvas.Contains('PanGesture')) 'LayoutCanvas uses PanGesture for object dragging'
Assert-True ($canvas.Contains('rippleScale')) 'LayoutCanvas keeps a non-business ripple animation'

$validator = Get-Content (Join-Path $repoRoot 'entry/src/main/ets/domain/LayoutValidator.ets') -Raw
Assert-True ($validator.Contains('OVERLAP_THRESHOLD')) 'validator uses the overlap threshold constant'
Assert-True ($validator.Contains('BOUND_TOLERANCE')) 'validator uses the bounds tolerance constant'

Assert-True (Test-Path $previewPath) 'static design preview image exists'
if (Test-Path $previewPath) {
  $image = Get-Item $previewPath
  Assert-True ($image.Length -gt 20000) 'static design preview is a rendered image (>20 KB)'
  $bytes = [System.IO.File]::ReadAllBytes($previewPath)
  Assert-True ($bytes.Length -gt 8 -and $bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50) 'preview.png has a PNG signature'
}

# Local markdown links must resolve.
$linkMatches = [regex]::Matches($doc, '\]\(([^)]+)\)')
foreach ($match in $linkMatches) {
  $target = $match.Groups[1].Value
  if ($target -match '^(https?:|#|mailto:)') { continue }
  $clean = $target.Split('#')[0]
  if ([string]::IsNullOrWhiteSpace($clean)) { continue }
  $resolved = Join-Path (Split-Path -Parent $docPath) $clean
  Assert-True (Test-Path $resolved) "design document link resolves: $target"
}

Write-Host ''
if ($failures.Count -gt 0) {
  Write-Host "Design validation failed: $($failures.Count) of $checks checks failed." -ForegroundColor Red
  exit 1
}
Write-Host "Design validation passed: $checks checks." -ForegroundColor Green
