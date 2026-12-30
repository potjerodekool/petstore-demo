# Builds the petstore with nabu-native-image and measures the build (time and memory of each step) and the executable
# (requests per second). Prerequisites: those of nabu-native.ps1, and Python 3.
#
#   .\measure-native.ps1
#   .\measure-native.ps1 -JvmArgs '-Dnabu.inlineInfo=false','-Dnabu.llvm.chunkOptimized=true'
param(
    [string]$NabuImage,
    [string]$Opt = '',
    [string[]]$JvmArgs = @('-Dnabu.inlineInfo=false')
)

Set-Location $PSScriptRoot
$build = @{ Timings = $true; Opt = $Opt; JvmArgs = $JvmArgs }
if ($NabuImage) { $build.NabuImage = $NabuImage }
.\nabu-native.ps1 @build
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Get-Content target\nabu-native\build.log
$exe = 'target\nabu-native\petstore.exe'
'executable: {0:N0} MB' -f ((Get-Item $exe).Length / 1MB)
python load.py $exe
exit $LASTEXITCODE
