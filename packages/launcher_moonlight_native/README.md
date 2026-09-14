# launcher-moonlight-helper

Processus GPLv3 isolé exposant `libgamestream` via un contrat JSON versionné.
Il cible exclusivement Moonlight Embedded **v2.7.1**.

## Construction

Installer/compiler Moonlight Embedded v2.7.1 (Debian: OpenSSL, libcurl,
libexpat, Avahi et leurs paquets `-dev`), puis :

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build
```

Le build Linux racine effectue cette étape et installe le helper dans
`bundle/libexec`, avec `libgamestream` et `libmoonlight-common` dans
`bundle/lib`.

## Mise à jour

1. compiler le nouveau tag Moonlight Embedded dans un préfixe propre ;
2. comparer `libgamestream/client.h`, `xml.h` et les symboles exportés avec
   `include/gamestream_abi.h` ;
3. mettre à jour la version dans `version`, les SONAME CMake et les fixtures ;
4. exécuter les tests Dart, natifs et un test d'association sur Sunshine ;
5. conserver les notices et publier les sources GPL correspondantes avec le
   bundle distribué.

`stdout` est réservé au JSON. Les diagnostics sont écrits sur `stderr`.
