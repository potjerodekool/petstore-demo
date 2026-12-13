# Generates src/generated/java from src/main/openapi/openapi.json with the
# open-api-maven-plugin. The generator only runs under JDK 21.
$ErrorActionPreference = 'Stop'
# Set JAVA_HOME_21 to a JDK 21; without it the current JAVA_HOME is used and must be a JDK 21.
if ($env:JAVA_HOME_21) { $env:JAVA_HOME = $env:JAVA_HOME_21 }
$mvn = 'mvn'
Remove-Item -Recurse -Force "$PSScriptRoot\src\generated\java\*" -ErrorAction SilentlyContinue
& $mvn -f "$PSScriptRoot\pom.xml" -q -Pgenerate generate-sources
