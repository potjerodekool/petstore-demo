# Collects reflection/resource metadata with the GraalVM tracing agent by running the app on the JVM and calling all
# endpoints. Output: target\agent-config (copy to src\main\resources\META-INF\native-image\agent).
# -GraalHome defaults to GRAALVM_HOME.
param([string]$GraalHome = $env:GRAALVM_HOME)
if (-not $GraalHome) { throw 'Set GRAALVM_HOME to a GraalVM with native-image, or pass -GraalHome.' }

Set-Location $PSScriptRoot
$out = Join-Path $PSScriptRoot 'target\agent-config'
Remove-Item -Recurse -Force $out -ErrorAction SilentlyContinue
$cp = 'target\classes;' + (Get-Content target\cp-runtime.txt -Raw).Trim()
Set-Content -Path target\agent-args.txt -Encoding ascii -Value @(
    "-agentlib:native-image-agent=config-output-dir=$($out -replace '\\','/'),config-write-initial-delay-secs=5,config-write-period-secs=5",
    '-cp', ('"' + ($cp -replace '\\', '/') + '"'), 'petstore.Main')
$p = Start-Process -FilePath "$GraalHome\bin\java.exe" -ArgumentList '@target/agent-args.txt' `
        -RedirectStandardOutput target\agent.log -RedirectStandardError target\agent.err -PassThru -WindowStyle Hidden
try {
    Start-Sleep 25
    $json = 'application/json'
    $calls = @(
        @('GET', 'pet/1'), @('GET', 'pet/999'), @('GET', 'pet/abc'),
        @('GET', 'pet/findByStatus?status=available&status=sold'), @('GET', 'pet/findByTags?tags=friendly'),
        @('POST', 'pet', '{"id":501,"name":"Agent","status":"available","photoUrls":["u"],"category":{"id":9,"name":"c"},"tags":[{"id":9,"name":"t"}]}'),
        @('PUT', 'pet', '{"id":501,"name":"Agent2","status":"sold","photoUrls":["u"]}'),
        @('POST', 'pet/501', 'name=Agent3&status=pending', 'application/x-www-form-urlencoded'),
        @('DELETE', 'pet/501'),
        @('GET', 'store/inventory'),
        @('POST', 'store/order', '{"id":601,"petId":1,"quantity":1,"status":"placed","complete":false,"shipDate":"2026-01-01T10:00:00.000+0000"}'),
        @('GET', 'store/order/601'), @('DELETE', 'store/order/601'),
        @('POST', 'user', '{"id":701,"username":"agent","password":"pw","email":"a@b.c"}'),
        @('POST', 'user/createWithList', '[{"id":702,"username":"agent2","password":"pw"}]'),
        @('POST', 'user/createWithArray', '[{"id":703,"username":"agent3","password":"pw"}]'),
        @('GET', 'user/agent'), @('GET', 'user/login?username=agent&password=pw'), @('GET', 'user/login?username=agent&password=x'),
        @('PUT', 'user/agent', '{"id":701,"username":"agent","password":"pw2","email":"x@y.z"}'),
        @('GET', 'user/logout'), @('DELETE', 'user/agent'),
        # springdoc: the OpenAPI document (JSON and YAML), its configuration, and the Swagger UI with the files of its
        # webjar (the resources the native image must contain).
        @('GET', 'v3/api-docs'), @('GET', 'v3/api-docs.yaml'), @('GET', 'v3/api-docs/swagger-config'),
        @('GET', 'swagger-ui.html'), @('GET', 'swagger-ui/index.html'), @('GET', 'swagger-ui/swagger-ui.css'),
        @('GET', 'swagger-ui/index.css'), @('GET', 'swagger-ui/swagger-ui-bundle.js'),
        @('GET', 'swagger-ui/swagger-ui-standalone-preset.js'), @('GET', 'swagger-ui/swagger-initializer.js'),
        @('GET', 'swagger-ui/favicon-32x32.png'), @('GET', 'swagger-ui/favicon-16x16.png')
    )
    foreach ($c in $calls) {
        $type = if ($c.Count -gt 3) { $c[3] } else { $json }
        try {
            $args2 = @{ UseBasicParsing = $true; Uri = "http://localhost:8080/$($c[1])"; Method = $c[0]; TimeoutSec = 10 }
            if ($c.Count -gt 2) { $args2.Body = $c[2]; $args2.ContentType = $type }
            $r = Invoke-WebRequest @args2
            "{0} {1} -> {2}" -f $c[0], $c[1], $r.StatusCode
        } catch {
            $code = if ($_.Exception.Response) { [int]$_.Exception.Response.StatusCode } else { 'no connection' }
            "{0} {1} -> {2}" -f $c[0], $c[1], $code
        }
    }
    # Multipart upload
    try {
        $r = & curl.exe -s -X POST -F 'additionalMetadata=m' -F 'file=@pom.xml' 'http://localhost:8080/pet/1/uploadImage'
        'POST pet/1/uploadImage -> ' + $r
    } catch { 'POST pet/1/uploadImage -> ' + $_.Exception.Message }
} finally {
    # The agent writes its configuration every 5 s; wait for that and then end the process.
    Start-Sleep 12
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
}
Get-ChildItem $out -ErrorAction SilentlyContinue | Select-Object Name, Length
