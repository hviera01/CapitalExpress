$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$huella = '6feaf066f8ac90b745f381e2050f5c7cf8ba43de1ec4eab4e609c754897c002b'
$repo = 'hviera01/CapitalExpress'

function Test-Salida($mensaje) {
    if ($LASTEXITCODE -ne 0) { throw $mensaje }
}

$jdk = @("$env:ProgramFiles\Android\Android Studio\jbr", $env:JAVA_HOME) |
    Where-Object { $_ -and (Test-Path "$_\bin\keytool.exe") } | Select-Object -First 1
if (-not $jdk) { throw 'No se encontro Java. Instala Android Studio o define JAVA_HOME.' }
$env:JAVA_HOME = $jdk

$llave = "$env:USERPROFILE\.android\debug.keystore"
if (-not (Test-Path $llave)) { throw 'Esta PC no tiene la llave de Sieg. Instalala desde el repo privado hviera01/llaves-apk.' }
$linea = & "$jdk\bin\keytool.exe" '-J-Duser.language=en' -list -v -keystore $llave -storepass android | Select-String 'SHA256:' | Select-Object -First 1
$actual = ("$linea" -replace '.*SHA256:', '' -replace '[:\s]', '').ToLower()
if ($actual -ne $huella) { throw 'Esta PC no tiene la llave de Sieg. No se compilo ni se publico nada. Instalala desde el repo privado hviera01/llaves-apk.' }
Write-Host 'Llave correcta.'

if (git status --porcelain --untracked-files=no) { throw 'Hay cambios sin guardar en esta carpeta. Guardalos antes de publicar.' }
git checkout main
Test-Salida 'No se pudo cambiar a main.'
git pull --ff-only origin main
Test-Salida 'No se pudo traer la ultima version de GitHub.'

$version = [regex]::Match((Get-Content lib\core\version_app.dart -Raw), 'versionApp = (\d+)').Groups[1].Value
if (-not $version) { throw 'No se pudo leer la version.' }
$publicadas = gh release list -R $repo --limit 100 --json tagName --jq '.[].tagName'
Test-Salida 'GitHub no respondio. Inicia sesion con: gh auth login'
if ($publicadas -contains "v$version") { throw "La version $version ya esta publicada." }

flutter build apk --release
Test-Salida 'Fallo la compilacion.'
$apk = 'build\app\outputs\flutter-apk\app-release.apk'

$sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { "$env:LOCALAPPDATA\Android\Sdk" }
$herramientas = Get-ChildItem "$sdk\build-tools" -Directory | Where-Object { $_.Name -match '^[\d.]+$' } |
    Sort-Object { [version]$_.Name } | Select-Object -Last 1
$firma = & "$jdk\bin\java.exe" -jar "$($herramientas.FullName)\lib\apksigner.jar" verify --print-certs $apk
Test-Salida 'El APK no tiene una firma valida.'
if (-not ("$firma" -match $huella)) { throw 'El APK salio con otra firma. No se publico.' }

$commit = git rev-parse HEAD
gh release create "v$version" $apk -R $repo --target $commit --title "v$version" --notes 'Correccion de moras y saldos.'
Test-Salida 'No se pudo publicar la version.'
Write-Host "Listo: version $version publicada. Los telefonos ya pueden actualizar."
