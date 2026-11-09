# Rookproef tegen een draaiende petstore (JVM of native). Zonder -Url wordt target\native\petstore.exe gestart.
# Controleert statuscodes en een aantal body-inhouden; exit 1 als iets afwijkt.
param([string]$Url = '', [string]$Exe = "$PSScriptRoot\target\native\petstore.exe")

$ErrorActionPreference = 'Stop'
$proc = $null
if (-not $Url) {
    # Alleen luisterende sockets: een eerdere run laat TIME_WAIT-verbindingen (PID 0) achter.
    $busy = Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue
    if ($busy) { throw "Poort 8080 is al in gebruik door PID $($busy.OwningProcess); stop dat proces eerst (oude instantie)." }
    $proc = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe) -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput "$PSScriptRoot\target\native\smoke.log" -RedirectStandardError "$PSScriptRoot\target\native\smoke.err"
    Start-Sleep 6
    $owner = @(Get-NetTCPConnection -LocalPort 8080 -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess)[0]
    if ($owner -ne $proc.Id) { throw "Poort 8080 hoort niet bij het gestarte proces (PID $($proc.Id), eigenaar $owner)" }
    $Url = 'http://localhost:8080'
}

$fail = 0
function Call($method, $path, $expected, $body = $null, $type = 'application/json', $contains = $null) {
    $status = 0; $content = ''
    try {
        $a = @{ UseBasicParsing = $true; Uri = "$Url/$path"; Method = $method; TimeoutSec = 10 }
        if ($null -ne $body) { $a.Body = $body; $a.ContentType = $type }
        $r = Invoke-WebRequest @a; $status = [int]$r.StatusCode; $content = $r.Content
        # Bij sommige content-types (bijv. application/vnd.oai.openapi) geeft PowerShell de body als bytes.
        if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
    } catch {
        if ($_.Exception.Response) {
            $status = [int]$_.Exception.Response.StatusCode
            $content = (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd()
        } else { $status = -1; $content = $_.Exception.Message }
    }
    $ok = ($status -eq $expected) -and ((-not $contains) -or ($content -like "*$contains*"))
    if (-not $ok) { $script:fail++ }
    "{0,-4} {1,-45} {2} (verwacht {3}{4})" -f $(if ($ok) { 'OK' } else { 'FOUT' }), "$method $path", $status, $expected,
        $(if ($contains) { ", bevat '$contains'" } else { '' })
    if (-not $ok) { "     " + $content.Substring(0, [Math]::Min(200, $content.Length)) }
}

try {
    # Seed-data
    Call GET 'pet/1' 200 -contains '"name":"Rex"'
    Call GET 'store/order/1' 200 -contains '"petId":3'
    Call GET 'user/user1' 200 -contains 'user1@example.com'
    # OpenAPI documentation (springdoc) and the Swagger UI
    Call GET 'v3/api-docs' 200 -contains '"title":"Swagger Petstore"'
    Call GET 'v3/api-docs' 200 -contains '"/pet/{petId}"'
    Call GET 'v3/api-docs' 200 -contains '"UpdatePetWithFormForm"'
    Call GET 'v3/api-docs.yaml' 200 -contains 'openapi: 3.1.0'
    Call GET 'v3/api-docs/swagger-config' 200 -contains '/v3/api-docs'
    Call GET 'swagger-ui/index.html' 200 -contains 'Swagger UI'
    Call GET 'swagger-ui.html' 200 -contains 'Swagger UI'
    # Pet
    Call POST 'pet' 200 '{"id":801,"name":"Smoke","status":"available","photoUrls":["u"],"category":{"id":81,"name":"c"},"tags":[{"id":81,"name":"smoketag"}]}'
    Call GET 'pet/801' 200 -contains '"category":{"id":81'
    Call GET 'pet/findByStatus?status=available' 200 -contains 'Smoke'
    Call GET 'pet/findByTags?tags=smoketag' 200 -contains 'Smoke'
    Call POST 'pet/801' 200 'name=Smoky&status=pending' 'application/x-www-form-urlencoded'
    Call GET 'pet/801' 200 -contains '"status":"pending"'
    Call PUT 'pet' 200 '{"id":801,"name":"Smoke2","photoUrls":[]}'
    Call DELETE 'pet/801' 200
    Call GET 'pet/801' 404 -contains '"type":"error"'
    Call GET 'pet/abc' 400 -contains '"code":400'
    Call POST 'pet' 400 '{not json'
    # Store
    Call GET 'store/inventory' 200 -contains 'available'
    Call POST 'store/order' 200 '{"id":802,"petId":1,"quantity":2,"status":"placed","complete":false}'
    Call GET 'store/order/802' 200 -contains '"quantity":2'
    Call DELETE 'store/order/802' 200
    Call GET 'store/order/802' 404 -contains 'Order not found'
    # User
    Call POST 'user' 200 '{"id":803,"username":"smoke","password":"pw","email":"s@x.nl"}'
    Call GET 'user/login?username=smoke&password=pw' 200
    Call GET 'user/login?username=smoke&password=bad' 400 -contains 'Invalid username/password'
    Call POST 'user/createWithList' 200 '[{"id":804,"username":"smoke2","password":"pw"}]'
    Call DELETE 'user/smoke' 200
    Call GET 'user/smoke' 404 -contains 'User not found'
    # Multipart
    $r = & curl.exe -s -X POST -F 'additionalMetadata=m' -F 'file=@pom.xml' "$Url/pet/1/uploadImage"
    $ok = $r -like '*additionalMetadata: m*File uploaded to ./pom.xml*'
    if (-not $ok) { $fail++ }
    "{0,-4} POST pet/1/uploadImage -> {1}" -f $(if ($ok) { 'OK' } else { 'FOUT' }), $r
} finally {
    if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
}
if ($fail) { "$fail afwijking(en)"; exit 1 } else { 'alle controles geslaagd' }
