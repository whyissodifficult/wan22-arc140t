# Download and verify the three model files this repo needs.
#
#   .\scripts\fetch-models.ps1
#   .\scripts\fetch-models.ps1 -ModelsDir "E:\ComfyUI\models" -Mirror
#
# Sizes are the ones measured on the author's machine; they are checked after
# download so a truncated or HTML-error response is caught immediately.
param(
    [string]$ModelsDir = "D:\ComfyUI\ComfyUI_Windows_portable\ComfyUI\models",
    [switch]$Mirror,          # use hf-mirror.com instead of huggingface.co
    [switch]$Force            # re-download even if size matches
)

$ErrorActionPreference = "Stop"
$host_ = if ($Mirror) { "https://hf-mirror.com" } else { "https://huggingface.co" }

$files = @(
    @{ repo = "QuantStack/Wan2.2-TI2V-5B-GGUF"; file = "Wan2.2-TI2V-5B-Q8_0.gguf";
       dest = "diffusion_models\Wan2.2-TI2V-5B-Q8_0.gguf"; size = 5400179040 },
    @{ repo = "Comfy-Org/Wan_2.1_ComfyUI_repackaged"; file = "split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors";
       dest = "text_encoders\umt5_xxl_fp8_e4m3fn_scaled.safetensors"; size = 6735906897 },
    @{ repo = "Comfy-Org/Wan_2.2_ComfyUI_Repackaged"; file = "split_files/vae/wan2.2_vae.safetensors";
       dest = "vae\wan2.2_vae.safetensors"; size = 1409400960 }
)

foreach ($f in $files) {
    $target = Join-Path $ModelsDir $f.dest
    $dir = Split-Path $target -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    if ((Test-Path $target) -and -not $Force) {
        $len = (Get-Item $target).Length
        if ($len -eq $f.size) {
            Write-Host ("[ok]      {0}  ({1:N0} bytes)" -f $f.dest, $len) -ForegroundColor Green
            continue
        }
        Write-Host ("[partial] {0}  {1:N0} / {2:N0} bytes, resuming" -f $f.dest, $len, $f.size) -ForegroundColor Yellow
    }

    $url = "$host_/$($f.repo)/resolve/main/$($f.file)?download=true"
    Write-Host ("[fetch]   {0}" -f $url) -ForegroundColor Cyan
    try {
        # curl.exe ships with Windows 10 1803+ and handles resume + redirects better
        & curl.exe -L --fail --retry 5 --retry-delay 3 -C - -o $target $url
        if ($LASTEXITCODE -ne 0) { throw "curl exited $LASTEXITCODE" }
    } catch {
        Write-Host ("[error]   {0}: {1}" -f $f.dest, $_.Exception.Message) -ForegroundColor Red
        Write-Host "          try again with -Mirror, or download manually from $url" -ForegroundColor Red
        continue
    }

    $len = (Get-Item $target).Length
    if ($len -ne $f.size) {
        Write-Host ("[MISMATCH] {0} is {1:N0} bytes, expected {2:N0}" -f $f.dest, $len, $f.size) -ForegroundColor Red
    } else {
        Write-Host ("[ok]      {0}  ({1:N0} bytes)" -f $f.dest, $len) -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "Model files are expected at:" -ForegroundColor White
Write-Host "  \$ModelsDir\diffusion_models\Wan2.2-TI2V-5B-Q8_0.gguf"
Write-Host "  \$ModelsDir\text_encoders\umt5_xxl_fp8_e4m3fn_scaled.safetensors"
Write-Host "  \$ModelsDir\vae\wan2.2_vae.safetensors"
