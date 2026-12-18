<#
.SYNOPSIS
  Build the Chanak FastAPI images and push them to AWS ECR.
    toy-api   (app:app,  port 8000) -> chanak-backend
    voice-api (main:app, port 8081) -> chanak-voice

.EXAMPLE
  .\deploy-ecr.ps1                 # build and push both
  .\deploy-ecr.ps1 -Api voice      # only voice-api
  .\deploy-ecr.ps1 -Tag v1.0.0
#>
param(
    [ValidateSet("all", "toy", "voice")]
    [string]$Api     = "all",
    [string]$Region  = $(if ($env:AWS_REGION) { $env:AWS_REGION } else { "ap-southeast-2" }),
    [string]$Tag     = "",
    [string]$Profile = $env:AWS_PROFILE
)

# "Continue", not "Stop": in Windows PowerShell 5.1, "Stop" turns any stderr output from
# native tools (aws, docker, git) into a fatal error. Failures are caught via $LASTEXITCODE.
$ErrorActionPreference = "Continue"
Set-Location $PSScriptRoot

$Apis = @(
    @{ Name = "toy";   Repository = "chanak-backend"; Module = "app:app";  Port = 80 },
    @{ Name = "voice"; Repository = "chanak-voice";   Module = "main:app"; Port = 80 }
) | Where-Object { $Api -eq "all" -or $_.Name -eq $Api }

function Invoke-Checked {
    param([scriptblock]$Cmd, [string]$What)
    & $Cmd
    if ($LASTEXITCODE -ne 0) { throw "$What failed (exit $LASTEXITCODE)" }
}

# Optional named AWS profile
$profileArgs = @()
if ($Profile) { $profileArgs = @("--profile", $Profile) }

# Tag: explicit, else git short SHA, else timestamp
if (-not $Tag) {
    $sha = git rev-parse --short HEAD 2>$null
    $Tag = if ($LASTEXITCODE -eq 0 -and $sha) { $sha.Trim() } else { Get-Date -Format "yyyyMMdd-HHmmss" }
}

Write-Host "==> Resolving AWS account..." -ForegroundColor Cyan
$AccountId = (aws sts get-caller-identity --query Account --output text @profileArgs).Trim()
if ($LASTEXITCODE -ne 0 -or -not $AccountId) { throw "AWS CLI not configured. Run 'aws configure' first." }
$Registry = "$AccountId.dkr.ecr.$Region.amazonaws.com"

# Repositories are created by the AWS admin (SCP denies ecr:CreateRepository); just verify.
foreach ($a in $Apis) {
    aws ecr describe-repositories --repository-names $a.Repository --region $Region @profileArgs *> $null
    if ($LASTEXITCODE -ne 0) {
        throw "ECR repository '$($a.Repository)' not found in $Region (or no access). Check the name/region."
    }
}

Write-Host "==> Logging Docker in to $Registry..." -ForegroundColor Cyan
$password = aws ecr get-login-password --region $Region @profileArgs
if ($LASTEXITCODE -ne 0) { throw "get-login-password failed" }
$password | docker login --username AWS --password-stdin $Registry
if ($LASTEXITCODE -ne 0) { throw "docker login failed" }

$pushed = @()
foreach ($a in $Apis) {
    $imageUri   = "$Registry/$($a.Repository)"
    $versionTag = "${imageUri}:$Tag"
    $latestTag  = "${imageUri}:latest"

    Write-Host "==> Building $($a.Name)-api -> $versionTag ..." -ForegroundColor Cyan
    Invoke-Checked {
        docker build --platform linux/amd64 `
            --build-arg "APP_MODULE=$($a.Module)" `
            --build-arg "APP_PORT=$($a.Port)" `
            -t $versionTag -t $latestTag .
    } "docker build ($($a.Name))"

    Write-Host "==> Pushing $($a.Name)-api..." -ForegroundColor Cyan
    Invoke-Checked { docker push $versionTag } "docker push ($versionTag)"
    Invoke-Checked { docker push $latestTag }  "docker push ($latestTag)"
    $pushed += "  $($a.Name)-api (port $($a.Port)): $latestTag"
}

Write-Host ""
Write-Host "Done. Pushed:" -ForegroundColor Green
$pushed | ForEach-Object { Write-Host $_ }
