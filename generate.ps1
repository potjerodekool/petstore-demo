# Genereert src/generated/java uit src/main/openapi/openapi.json met de
# open-api-maven-plugin. De generator draait alleen onder JDK 21.
$ErrorActionPreference = 'Stop'
$env:JAVA_HOME = 'C:\Program Files\Eclipse Adoptium\jdk-21.0.7.6-hotspot'
$mvn = 'C:\programs\maven-mvnd-2.0.0-beta-1-windows-amd64\mvn\bin\mvn.cmd'
Remove-Item -Recurse -Force "$PSScriptRoot\src\generated\java\*" -ErrorAction SilentlyContinue
& $mvn -f "$PSScriptRoot\pom.xml" -q -Pgenerate generate-sources
