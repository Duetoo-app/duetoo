# Build, test, and publish Duetoo for Windows (Spec 032).
# Usage:
#   pwsh -File windows/scripts/build-windows.ps1
#   pwsh -File windows/scripts/build-windows.ps1 -Configuration Release -PublishSingleFile

param(
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Release",
    [string]$Runtime = "win-x64",
    [switch]$PublishSingleFile,
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WindowsRoot = Resolve-Path (Join-Path $ScriptDir "..")
$SolutionPath = Join-Path $WindowsRoot "Duetoo.Windows.sln"
$AppProject = Join-Path $WindowsRoot "src\Duetoo.Windows.App\Duetoo.Windows.App.csproj"
$PublishDir = Join-Path $WindowsRoot "artifacts\publish\$Runtime"

Write-Host "==> Restoring $SolutionPath"
dotnet restore $SolutionPath
if ($LASTEXITCODE -ne 0) {
    throw "dotnet restore failed with exit code $LASTEXITCODE"
}

Write-Host "==> Building ($Configuration)"
dotnet build $SolutionPath -c $Configuration --no-restore
if ($LASTEXITCODE -ne 0) {
    throw "dotnet build failed with exit code $LASTEXITCODE"
}

if (-not $SkipTests) {
    Write-Host "==> Running Duetoo.Core.Tests with coverage"
    dotnet test (Join-Path $WindowsRoot "tests\Duetoo.Core.Tests\Duetoo.Core.Tests.csproj") `
        -c $Configuration `
        --no-build `
        --collect:"XPlat Code Coverage" `
        --results-directory (Join-Path $WindowsRoot "artifacts\test-results")
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet test failed with exit code $LASTEXITCODE"
    }
}

Write-Host "==> Publishing Duetoo.exe -> $PublishDir"
if (Test-Path $PublishDir) {
    Remove-Item -Recurse -Force $PublishDir
}

$PublishArgs = @(
    "publish", $AppProject,
    "-c", $Configuration,
    "-r", $Runtime,
    "--self-contained", "true",
    "-o", $PublishDir
)

if ($PublishSingleFile) {
    $PublishArgs += "-p:PublishSingleFile=true"
    $PublishArgs += "-p:IncludeNativeLibrariesForSelfExtract=true"
}

& dotnet @PublishArgs
if ($LASTEXITCODE -ne 0) {
    throw "dotnet publish failed with exit code $LASTEXITCODE"
}

$ExePath = Join-Path $PublishDir "Duetoo.exe"
if (-not (Test-Path $ExePath)) {
    throw "Expected executable not found: $ExePath"
}

Write-Host "==> Running smoke test: $ExePath --smoke-test"
& $ExePath --smoke-test
if ($LASTEXITCODE -ne 0) {
    throw "Smoke test failed with exit code $LASTEXITCODE"
}

Write-Host "==> Done: $ExePath"
