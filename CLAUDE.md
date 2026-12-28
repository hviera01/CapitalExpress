# SIEG (CapitalExpress)

## Publicar la actualización de Android

1. Subir `versionApp` en `lib/core/version_app.dart`, commit y push a `main`.
2. Si la PC no tiene la llave de firma, instalarla desde el repositorio privado `hviera01/llaves-apk` (el README trae los pasos; hace falta `gh` con la sesión de `hviera01`).
3. Actualizar el texto de `--notes` en `publicar-apk.ps1` y ejecutarlo. Comprueba la llave, compila, verifica la firma y publica.

Nunca publicar un APK con otra firma: los celulares no lo pueden instalar encima. La huella correcta está en `publicar-apk.ps1`.

Este repositorio es público: no subir aquí la llave.
